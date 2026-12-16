use std::collections::VecDeque;
use std::time::{Duration, Instant};

use super::keymap::{DesktopOs, ShortcutMap, ShortcutMode};
use super::{frame::*, Edge, Layout};

pub(crate) const QUEUE_AGE: Duration = Duration::from_millis(120);
const CROSS_TIMEOUT: Duration = Duration::from_millis(150);
const RECROSS_DELAY: Duration = Duration::from_millis(180);
const CAPACITY: usize = 64;
/// Local-only platform control code that returns active remote control back to
/// the local desktop (for example during a cross-screen drag-promise handoff)
/// without tearing down the session.
const RETURN_LOCAL: i32 = 12;
/// Local-only platform control code that enters remote control during an active
/// drag-promise handoff while the physical mouse button is held down.
const ENTER_REMOTE: i32 = 13;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(i32)]
pub enum FocusMode {
    Failed = -1,
    Idle = 1,
    Local = 3,
    Entering = 4,
    Remote = 5,
    Receiving = 6,
    Standby = 7,
}

type Event = [i32; 5];
type Point = (i32, i32);

pub struct InputFocus {
    layout: Layout,
    mode: FocusMode,
    generation: i32,
    edge: Edge,
    cursor: Point,
    returning: Point,
    keys: [bool; 232],
    buttons: [bool; 6],
    suppressed_hotkey: i32,
    toggle_pending: bool,
    deadline: Option<Instant>,
    inhibit: Option<Instant>,
    outbox: VecDeque<(Instant, Frame)>,
    actions: VecDeque<(Instant, Event)>,
    release: bool,
    restore: Option<Point>,
    shortcuts: ShortcutMap,
}

impl InputFocus {
    pub fn new(layout: Layout) -> Self {
        let cursor = layout.center();
        let edge = layout.edge;
        Self {
            layout,
            mode: FocusMode::Idle,
            generation: 0,
            edge,
            cursor,
            returning: cursor,
            keys: [false; 232],
            buttons: [false; 6],
            suppressed_hotkey: 0,
            toggle_pending: false,
            deadline: None,
            inhibit: None,
            outbox: VecDeque::new(),
            actions: VecDeque::new(),
            release: false,
            restore: None,
            shortcuts: ShortcutMap::new(DesktopOs::Mac, ShortcutMode::Physical),
        }
    }

    pub fn use_shortcuts(&mut self, local: DesktopOs, mode: ShortcutMode) {
        self.shortcuts = ShortcutMap::new(local, mode);
    }

    pub fn peer_platform(&mut self, remote: DesktopOs) {
        self.shortcuts.set_remote(remote);
    }

    pub fn local_platform(&self) -> DesktopOs {
        self.shortcuts.local()
    }

    pub fn mode(&self) -> FocusMode {
        self.mode
    }

    pub fn activate(&mut self, controller: bool) {
        self.generation = 0;
        self.mode = if controller {
            FocusMode::Local
        } else {
            FocusMode::Standby
        };
        // Clear any physical key/button state observed while Idle (before the
        // session started) so a stale down event cannot permanently block
        // edge crossing or hotkey switching via `self.held()`.
        self.keys.fill(false);
        self.buttons.fill(false);
        self.suppressed_hotkey = 0;
        self.toggle_pending = false;
        self.deadline = None;
        self.inhibit = None;
        self.outbox.clear();
    }

    pub fn reset(&mut self) {
        if self.mode == FocusMode::Remote {
            self.restore = Some(self.returning);
        }
        if self.mode == FocusMode::Receiving {
            self.keys.fill(false);
            self.buttons.fill(false);
        }
        self.mode = FocusMode::Idle;
        self.deadline = None;
        self.toggle_pending = false;
        self.release = true;
        self.outbox.clear();
        self.actions.clear();
        self.shortcuts.clear();
    }

    pub(crate) fn fail(&mut self) {
        self.reset();
        self.mode = FocusMode::Failed;
    }

    pub fn tick(&mut self, now: Instant) {
        if self.deadline.is_some_and(|deadline| now >= deadline) {
            self.leave(now, true);
        }
    }

    /// A platform calls this for physical input only. True means it must
    /// suppress local delivery of this event.
    pub fn local(&mut self, now: Instant, [kind, a, b, c, d]: Event) -> bool {
        if kind == RETURN_LOCAL {
            if matches!(self.mode, FocusMode::Remote | FocusMode::Receiving) {
                self.leave(now, true);
                self.buttons.fill(false);
            }
            return false;
        }
        if kind == ENTER_REMOTE {
            if self.mode == FocusMode::Local {
                self.buttons.fill(false);
                self.enter(now, u16::MAX / 2);
            }
            return false;
        }
        let is_input = match kind {
            MOVE => c != 0 || d != 0,
            KEY => (4..=0x73).contains(&a) || (0xe0..=0xe7).contains(&a),
            BUTTON => (1..=5).contains(&a),
            SCROLL => a != 0 || b != 0,
            _ => false,
        };
        if !is_input {
            return self.mode == FocusMode::Remote && kind == MOVE;
        }
        if self.mode == FocusMode::Receiving {
            // Return control locally to Standby and notify the controller with
            // LEAVE instead of tearing down the entire collaboration session.
            self.leave(now, true);
            return false;
        }
        self.track_physical(kind, a, b);
        if kind == KEY && self.hotkey(now, a, b) {
            return true;
        }

        match self.mode {
            FocusMode::Local => {
                if !self.held() && self.toggle_pending {
                    self.toggle_pending = false;
                    self.enter(now, u16::MAX / 2);
                } else if kind == MOVE && !self.held() {
                    if let Some(position) = self.layout.crossing(self.layout.edge, (a, b), (c, d)) {
                        if c.unsigned_abs().max(d.unsigned_abs()) >= 2 {
                            self.enter(now, position);
                        }
                    }
                }
                false
            }
            FocusMode::Entering => {
                if matches!(kind, KEY | BUTTON) && b == 1 {
                    self.leave(now, true);
                }
                false
            }
            FocusMode::Remote => {
                if kind == KEY {
                    for (usage, down) in self.shortcuts.translate(&self.keys, a, b).iter() {
                        self.send(now, [KEY, self.generation, usage, down, 0]);
                    }
                } else {
                    let (a, b) = if kind == MOVE { (c, d) } else { (a, b) };
                    let (a, b) = if matches!(kind, MOVE | SCROLL) {
                        (a.clamp(-4096, 4096), b.clamp(-4096, 4096))
                    } else {
                        (a, b)
                    };
                    self.send(now, [kind, self.generation, a, b, 0]);
                }
                self.mode == FocusMode::Remote
            }
            _ => false,
        }
    }

    fn track_physical(&mut self, kind: i32, code: i32, down: i32) {
        if self.mode == FocusMode::Idle {
            return;
        }
        if kind == KEY {
            self.keys[code as usize] = down == 1;
        } else if kind == BUTTON {
            self.buttons[code as usize] = down == 1;
        }
    }

    fn held(&self) -> bool {
        // Caps Lock (0x39) is a latching lock key on macOS, not a held drag/chord key.
        self.keys
            .iter()
            .enumerate()
            .any(|(usage, held)| *held && usage != 0x39)
            || self.buttons.iter().any(|held| *held)
    }

    fn hotkey(&mut self, now: Instant, usage: i32, down: i32) -> bool {
        if usage == self.suppressed_hotkey {
            if down == 0 {
                self.suppressed_hotkey = 0;
            }
            return true;
        }
        let ctrl = self.keys[0xe0] || self.keys[0xe4];
        let alt = self.keys[0xe2] || self.keys[0xe6];
        if down != 1 || !ctrl || !alt {
            return false;
        }
        match (usage, self.mode) {
            (
                0x29,
                FocusMode::Local | FocusMode::Remote | FocusMode::Entering | FocusMode::Standby,
            ) => {
                self.fail();
            }
            (0x2c, FocusMode::Local) => self.toggle_pending = true,
            (0x2c, FocusMode::Remote | FocusMode::Entering) => self.leave(now, true),
            _ => return false,
        }
        self.suppressed_hotkey = usage;
        true
    }

    fn enter(&mut self, now: Instant, fraction: u16) {
        if self.inhibit.is_some_and(|until| now < until) {
            return;
        }
        let returning = self.layout.entry_or_fallback(self.layout.edge, fraction);
        let Some(generation) = self.generation.checked_add(1) else {
            self.fail();
            return;
        };
        tracing::info!(
            generation,
            edge = ?self.layout.edge,
            fraction,
            "input_sharing controller sending ENTER"
        );
        self.returning = returning;
        self.generation = generation;
        self.mode = FocusMode::Entering;
        self.deadline = Some(now + CROSS_TIMEOUT);
        self.send(
            now,
            [
                ENTER,
                generation,
                self.layout.edge.opposite() as i32,
                i32::from(fraction),
                0,
            ],
        );
    }

    fn leave(&mut self, now: Instant, notify: bool) {
        self.deadline = None;
        self.inhibit = Some(now + RECROSS_DELAY);
        self.actions.clear();
        self.shortcuts.clear();
        match self.mode {
            FocusMode::Remote => {
                self.restore = Some(self.returning);
                self.mode = FocusMode::Local;
            }
            FocusMode::Receiving => {
                self.keys.fill(false);
                self.buttons.fill(false);
                self.release = true;
                self.mode = FocusMode::Standby;
            }
            FocusMode::Entering => self.mode = FocusMode::Local,
            _ => return,
        }
        // Retain a pending ENTER so its generation is still consumed by the peer.
        self.outbox
            .retain(|(_, frame)| !matches!(frame.words()[0], MOVE | SCROLL | KEY | BUTTON));
        if notify {
            self.send(now, [LEAVE, self.generation, 0, 0, 0]);
        }
    }

    pub fn receive(&mut self, now: Instant, frame: Frame) -> bool {
        self.tick(now);
        let [kind, generation, a, b, _] = frame.words();
        match (self.mode, kind) {
            (FocusMode::Standby, ENTER) if generation == self.generation.saturating_add(1) => {
                self.generation = generation;
                let Ok(edge) = Edge::try_from(a) else {
                    return false;
                };
                let cursor = self.layout.entry_or_fallback(edge, b as u16);
                tracing::info!(
                    generation,
                    edge = ?edge,
                    x = cursor.0,
                    y = cursor.1,
                    "input_sharing receiver accepted ENTER"
                );
                self.cursor = cursor;
                self.edge = edge;
                self.mode = FocusMode::Receiving;
                self.inhibit = Some(now + RECROSS_DELAY);
                self.queue_action(now, [MOVE, cursor.0, cursor.1, 0, 0]);
                self.send(now, [ENTERED, generation, 0, 0, 0]);
                true
            }
            (FocusMode::Entering, ENTERED) if generation == self.generation && !self.held() => {
                tracing::info!(generation, "input_sharing controller received ENTERED");
                self.deadline = None;
                self.mode = FocusMode::Remote;
                true
            }
            (FocusMode::Entering | FocusMode::Remote | FocusMode::Receiving, LEAVE)
                if generation == self.generation =>
            {
                tracing::info!(mode = ?self.mode, generation, "input_sharing received LEAVE");
                self.leave(now, false);
                true
            }
            (FocusMode::Receiving, MOVE | BUTTON | KEY | SCROLL)
                if generation == self.generation =>
            {
                self.inject(now, kind, a, b);
                true
            }
            (FocusMode::Local, ENTERED | LEAVE)
            | (FocusMode::Standby, LEAVE | MOVE | BUTTON | KEY | SCROLL)
                if generation <= self.generation =>
            {
                true
            }
            _ => false,
        }
    }

    fn inject(&mut self, now: Instant, kind: i32, a: i32, b: i32) {
        if kind == MOVE {
            let held = self.held();
            if !held && self.inhibit.is_none_or(|until| now >= until) {
                if let Some(fraction) = self.layout.crossing(self.edge, self.cursor, (a, b)) {
                    self.leave(now, true);
                    if let Some(point) = self.layout.entry(self.edge, fraction) {
                        self.restore = Some(point);
                    }
                    return;
                }
            }
            self.cursor = self.layout.move_pointer(self.cursor, (a, b));
            self.queue_action(now, [MOVE, self.cursor.0, self.cursor.1, 0, 0]);
        } else {
            self.track_physical(kind, a, b);
            self.queue_action(now, [kind, a, b, 0, 0]);
        }
    }

    fn queue_action(&mut self, now: Instant, event: Event) {
        if let Some((_, last)) = self.actions.back_mut() {
            if event[0] == MOVE && last[0] == MOVE {
                *last = event;
                return;
            }
        }
        if self.actions.len() == CAPACITY {
            self.fail();
        } else {
            self.actions.push_back((now, event));
        }
    }

    fn send(&mut self, now: Instant, words: Event) {
        if words[0] == MOVE {
            if let Some((_, last)) = self.outbox.back_mut() {
                let old = last.words();
                if old[0] == MOVE {
                    let mut combined = words;
                    combined[2] += old[2];
                    combined[3] += old[3];
                    if let Ok(frame) = Frame::try_from(combined) {
                        *last = frame;
                        return;
                    }
                }
            }
        }
        if self.outbox.len() == CAPACITY {
            self.fail();
        } else if let Ok(frame) = Frame::try_from(words) {
            self.outbox.push_back((now, frame));
        } else {
            self.fail();
        }
    }

    pub fn outgoing(&mut self, now: Instant) -> Option<Frame> {
        let (queued, frame) = self.outbox.pop_front()?;
        if now.saturating_duration_since(queued) > QUEUE_AGE {
            self.fail();
            return None;
        }
        Some(frame)
    }

    pub fn action(&mut self, now: Instant) -> Option<Event> {
        if std::mem::take(&mut self.release) {
            return Some([LEAVE, 0, 0, 0, 0]);
        }
        if let Some((x, y)) = self.restore.take() {
            return Some([MOVE, x, y, 0, 0]);
        }
        let (queued, event) = self.actions.pop_front()?;
        if now.saturating_duration_since(queued) > QUEUE_AGE {
            self.fail();
            return None;
        }
        Some(event)
    }
}
