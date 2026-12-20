//! Desktop input sharing over a consent-bound, non-resuming native stream.

mod focus;
mod focus_hotkey;
mod focus_queue;
mod frame;
mod keymap;
mod layout;
mod scope;

pub use frame::{Frame, InvalidFrame};
pub use keymap::{DesktopOs, ShortcutMode};
pub use layout::{Edge, Layout, Rect};

pub use focus::{FocusMode, InputFocus};
pub use scope::{allows_input_address, allows_input_endpoint, AllowedPrefix, LocalNetwork};

mod bluetooth;
mod link;
mod owner;
mod upgrade;

pub(crate) use link::accept;
pub(crate) use owner::stop_runtime_owner;
pub use owner::{InputOwner, InputPeer, STATUS_CLOSED, STATUS_CONNECTING, STATUS_DISCONNECTED};
pub(crate) const SERVICE: &str = "desktop-input-v1";

#[cfg(test)]
#[path = "../tests/input_bluetooth.rs"]
mod bluetooth_tests;
