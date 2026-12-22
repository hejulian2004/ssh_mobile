//! Platform-only focus handoff for native file drags. Never emit these as wire frames.
use super::{FocusMode, InputFocus, Instant};

/// Return focus to the local desktop without tearing down the session.
const RETURN_LOCAL: i32 = 12;
/// Local-only platform control code that enters remote control during an active
/// drag-promise handoff while the physical mouse button is held down.
const ENTER_REMOTE: i32 = 13;

// This is a local report code, independent of the transport's address frame.
const DRAG_HOLD: i32 = 14;

impl InputFocus {
    /// Return the local report result, or None for ordinary desktop input.
    pub(super) fn handoff(&mut self, now: Instant, kind: i32, expected: i32) -> Option<bool> {
        match kind {
            RETURN_LOCAL => {
                if matches!(self.mode, FocusMode::Remote | FocusMode::Receiving) {
                    self.leave(now, true);
                    self.physical.buttons.fill(false);
                }
            }
            ENTER_REMOTE => {
                if matches!(self.mode, FocusMode::Local | FocusMode::Standby) {
                    self.physical.buttons.fill(false);
                    self.enter(now, u16::MAX / 2);
                } else if self.mode == FocusMode::Receiving {
                    self.handoff_to_remote(now, u16::MAX / 2);
                }
                self.entering_drag = self.mode == FocusMode::Entering;
            }
            // The network worker can process LEAVE while the platform positions
            // its window. Never switch the owner of a release under the caller.
            DRAG_HOLD => {
                return Some(
                    (expected == 0 || expected == self.mode as i32) && self.hold_for_drag(),
                )
            }
            _ => return None,
        }
        Some(false)
    }

    /// Pin focus until the matching forwarded or physical release. The platform
    /// confirms that it suppressed a real press before requesting a local hold.
    fn hold_for_drag(&mut self) -> bool {
        match self.mode {
            FocusMode::Receiving if !self.remote_left_released => self.injected.buttons[1] = true,
            FocusMode::Local | FocusMode::Standby => self.physical.buttons[1] = true,
            _ => return false,
        }
        true
    }
}
