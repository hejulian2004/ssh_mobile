//! Physical and injected input state and local focus shortcuts.
use super::focus::FocusMode;
use super::frame::{BUTTON, KEY};

/// Physical and injected holds have independent release events during a handoff.
pub(super) struct Pressed {
    pub(super) keys: [bool; 232],
    pub(super) buttons: [bool; 6],
}

impl Pressed {
    /// Start a new input stream without inheriting stale presses.
    pub(super) fn empty() -> Self {
        Self {
            keys: [false; 232],
            buttons: [false; 6],
        }
    }

    /// Apply a validated transition to just the originating input stream.
    pub(super) fn update(&mut self, kind: i32, code: i32, down: i32) {
        match kind {
            KEY => self.keys[code as usize] = down == 1,
            BUTTON => self.buttons[code as usize] = down == 1,
            _ => {}
        }
    }

    /// Caps Lock is latched and must not pin the cursor to this desktop.
    pub(super) fn held(&self) -> bool {
        self.keys
            .iter()
            .enumerate()
            .any(|(usage, down)| *down && usage != 0x39)
            || self.buttons.iter().any(|down| *down)
    }
}

/// Local physical hotkey detector for emergency stop (`Ctrl+Alt+Esc`) and
/// manual focus toggle (`Ctrl+Alt+Space`). Tracks receiver-side local
/// modifiers separately so injected remote keys cannot interfere.
#[derive(Default)]
pub(super) struct LocalHotkeys {
    receiver_mods: u8,
    suppressed: i32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum HotkeyAction {
    None,
    Suppress,
    Fail,
    Toggle,
    Leave,
}

impl LocalHotkeys {
    pub(super) fn reset(&mut self) {
        self.receiver_mods = 0;
        self.suppressed = 0;
    }

    pub(super) fn clear_receiver_mods(&mut self) {
        self.receiver_mods = 0;
    }

    pub(super) fn check_active(
        &mut self,
        keys: &[bool; 232],
        mode: FocusMode,
        usage: i32,
        down: i32,
    ) -> HotkeyAction {
        if usage == self.suppressed {
            if down == 0 {
                self.suppressed = 0;
            }
            return HotkeyAction::Suppress;
        }
        let ctrl = keys[0xe0] || keys[0xe4];
        let alt = keys[0xe2] || keys[0xe6];
        if down != 1 || !ctrl || !alt {
            return HotkeyAction::None;
        }
        let action = match (usage, mode) {
            (
                0x29,
                FocusMode::Local | FocusMode::Remote | FocusMode::Entering | FocusMode::Standby,
            ) => HotkeyAction::Fail,
            (0x2c, FocusMode::Local | FocusMode::Standby) => HotkeyAction::Toggle,
            (0x2c, FocusMode::Remote | FocusMode::Entering) => HotkeyAction::Leave,
            _ => return HotkeyAction::None,
        };
        self.suppressed = usage;
        action
    }

    pub(super) fn check_receiving(&mut self, usage: i32, down: i32) -> HotkeyAction {
        if let Some(bit) = Self::mod_bit(usage) {
            if down == 1 {
                self.receiver_mods |= bit;
            } else {
                self.receiver_mods &= !bit;
            }
        }
        if usage == self.suppressed {
            if down == 0 {
                self.suppressed = 0;
            }
            return HotkeyAction::Suppress;
        }
        let ctrl = (self.receiver_mods & 0b0011) != 0;
        let alt = (self.receiver_mods & 0b1100) != 0;
        if down != 1 || !ctrl || !alt {
            return HotkeyAction::None;
        }
        let action = match usage {
            0x29 => HotkeyAction::Fail,
            0x2c => HotkeyAction::Leave,
            _ => return HotkeyAction::None,
        };
        self.suppressed = usage;
        action
    }

    fn mod_bit(usage: i32) -> Option<u8> {
        match usage {
            0xe0 => Some(0b0001),
            0xe4 => Some(0b0010),
            0xe2 => Some(0b0100),
            0xe6 => Some(0b1000),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn active_hotkeys_cover_toggle_leave_fail_and_key_up_suppression() {
        let mut hotkeys = LocalHotkeys::default();
        let mut keys = [false; 232];
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Local, 0x2c, 1),
            HotkeyAction::None
        );
        keys[0xe4] = true;
        keys[0xe6] = true;
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Standby, 0x2c, 1),
            HotkeyAction::Toggle
        );
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Standby, 0x2c, 0),
            HotkeyAction::Suppress
        );
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Remote, 0x2c, 1),
            HotkeyAction::Leave
        );
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Remote, 0x2c, 0),
            HotkeyAction::Suppress
        );
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Local, 0x29, 1),
            HotkeyAction::Fail
        );
        assert_eq!(
            hotkeys.check_active(&keys, FocusMode::Local, 0x04, 1),
            HotkeyAction::None
        );
        hotkeys.reset();
    }

    #[test]
    fn receiving_hotkeys_track_all_modifiers_and_suppress_release() {
        let mut hotkeys = LocalHotkeys::default();
        for usage in [0xe0, 0xe4, 0xe2, 0xe6] {
            assert_eq!(hotkeys.check_receiving(usage, 1), HotkeyAction::None);
            assert_eq!(hotkeys.check_receiving(usage, 0), HotkeyAction::None);
        }
        assert_eq!(hotkeys.check_receiving(0xe0, 1), HotkeyAction::None);
        assert_eq!(hotkeys.check_receiving(0xe2, 1), HotkeyAction::None);
        assert_eq!(hotkeys.check_receiving(0x2c, 1), HotkeyAction::Leave);
        assert_eq!(hotkeys.check_receiving(0x2c, 0), HotkeyAction::Suppress);
        assert_eq!(hotkeys.check_receiving(0x29, 1), HotkeyAction::Fail);
        assert_eq!(hotkeys.check_receiving(0x29, 0), HotkeyAction::Suppress);
        assert_eq!(hotkeys.check_receiving(0x04, 1), HotkeyAction::None);
        hotkeys.clear_receiver_mods();
        assert_eq!(hotkeys.check_receiving(0x29, 1), HotkeyAction::None);
    }
}
