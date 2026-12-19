//! Maps a physical shortcut to the other desktop's equivalent.
//! Physical mode preserves key positions across platforms. A standalone Windows
//! Shift tap requests the Mac input-source shortcut after Shift is released.
use super::frame::{KEY, MOVE};
use std::time::{Duration, Instant};

const TAB: i32 = 0x2b;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(i32)]
pub enum DesktopOs {
    Mac = 1,
    Windows = 2,
}

impl TryFrom<i32> for DesktopOs {
    type Error = ();

    fn try_from(value: i32) -> Result<Self, Self::Error> {
        match value {
            1 => Ok(Self::Mac),
            2 => Ok(Self::Windows),
            _ => Err(()),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(i32)]
pub enum ShortcutMode {
    Physical = 0,
    Semantic = 1,
}

impl TryFrom<i32> for ShortcutMode {
    type Error = ();

    fn try_from(value: i32) -> Result<Self, Self::Error> {
        match value {
            0 => Ok(Self::Physical),
            1 => Ok(Self::Semantic),
            _ => Err(()),
        }
    }
}

pub(crate) struct ShortcutMap {
    local: DesktopOs,
    remote: DesktopOs,
    mode: ShortcutMode,
    /// HID usage currently held on the wire for each physical modifier, or 0.
    wire: [i32; 8],
    shift_tap: Option<(i32, Instant)>,
}

pub(crate) struct KeyChord {
    events: [(i32, i32); 17],
    len: usize,
}

impl KeyChord {
    fn push(&mut self, usage: i32, down: i32) {
        if self.len == self.events.len() {
            return;
        }
        self.events[self.len] = (usage, down);
        self.len += 1;
    }

    pub(crate) fn iter(&self) -> impl Iterator<Item = (i32, i32)> + '_ {
        self.events[..self.len].iter().copied()
    }
}

impl ShortcutMap {
    pub(crate) fn new(local: DesktopOs, mode: ShortcutMode) -> Self {
        Self {
            local,
            remote: local,
            mode,
            wire: [0; 8],
            shift_tap: None,
        }
    }

    pub(crate) fn local(&self) -> DesktopOs {
        self.local
    }

    pub(crate) fn set_remote(&mut self, remote: DesktopOs) {
        self.remote = remote;
    }

    pub(crate) fn clear(&mut self) {
        self.wire = [0; 8];
        self.shift_tap = None;
    }

    /// Cancel on chords, clicks, drags and scrolling. A bare pointer move
    /// may be trackpad jitter and carries no modifier action on its own.
    pub(super) fn shift_tapped(&mut self, now: Instant, event: [i32; 5], held: bool) -> bool {
        let [kind, key, down, ..] = event;
        if self.local != DesktopOs::Windows || self.remote != DesktopOs::Mac || kind == MOVE {
            return false;
        }
        let pending = self.shift_tap.take();
        if kind != KEY || !matches!(key, 0xe1 | 0xe5) {
            return false;
        }
        if down == 1 && !held {
            self.shift_tap = Some((key, now));
        }
        down == 0
            && pending.is_some_and(|(usage, start)| {
                usage == key && now.saturating_duration_since(start) <= Duration::from_millis(500)
            })
    }

    /// `keys` already includes this physical transition.
    pub(crate) fn translate(&mut self, keys: &[bool; 232], usage: i32, down: i32) -> KeyChord {
        let mut chord = KeyChord {
            events: [(0, 0); 17],
            len: 0,
        };
        if self.mode == ShortcutMode::Physical || self.local == self.remote {
            let mapped = if self.local != self.remote {
                match usage {
                    0xe2 => 0xe3, // Left Alt (Win) <-> Left Command (Mac)
                    0xe3 => 0xe2, // Left Win (Win) <-> Left Option (Mac)
                    0xe6 => 0xe7, // Right Alt (Win) <-> Right Command (Mac)
                    0xe7 => 0xe6, // Right Win (Win) <-> Right Option (Mac)
                    _ => usage,
                }
            } else {
                usage
            };
            chord.push(mapped, down);
            return chord;
        }
        if usage == TAB && down == 0 {
            chord.push(TAB, 0);
            self.sync(keys, &mut chord);
            return chord;
        }
        self.sync(keys, &mut chord);
        if !(0xe0..=0xe7).contains(&usage) {
            chord.push(usage, down);
        }
        chord
    }

    fn sync(&mut self, keys: &[bool; 232], chord: &mut KeyChord) {
        let tab = keys[TAB as usize];
        for physical in 0xe0..=0xe7 {
            let slot = (physical - 0xe0) as usize;
            let held = keys[physical as usize];
            let mut desired = if held {
                self.wire_usage(physical, tab)
            } else {
                0
            };
            if desired != 0
                && self
                    .wire
                    .iter()
                    .enumerate()
                    .any(|(index, usage)| index != slot && *usage == desired)
            {
                desired = 0;
            }
            let current = self.wire[slot];
            if current == desired {
                continue;
            }
            if current != 0 {
                chord.push(current, 0);
            }
            if desired != 0 {
                chord.push(desired, 1);
            }
            self.wire[slot] = desired;
        }
    }

    fn wire_usage(&self, physical: i32, tab: bool) -> i32 {
        match (self.local, self.remote, physical, tab) {
            (DesktopOs::Mac, DesktopOs::Windows, 0xe3, false) => 0xe0,
            (DesktopOs::Mac, DesktopOs::Windows, 0xe7, false) => 0xe4,
            (DesktopOs::Mac, DesktopOs::Windows, 0xe3, true) => 0xe2,
            (DesktopOs::Mac, DesktopOs::Windows, 0xe7, true) => 0xe6,
            (DesktopOs::Windows, DesktopOs::Mac, 0xe0, false) => 0xe3,
            (DesktopOs::Windows, DesktopOs::Mac, 0xe4, false) => 0xe7,
            (DesktopOs::Windows, DesktopOs::Mac, 0xe2, true) => 0xe3,
            (DesktopOs::Windows, DesktopOs::Mac, 0xe6, true) => 0xe7,
            _ => physical,
        }
    }
}
