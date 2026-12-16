use std::net::IpAddr;
use std::sync::{Arc, Mutex, Weak};
use std::time::{Duration, Instant};

use network_protocol::E2eePolicy;

use crate::runtime::{NetworkRuntime, RuntimeState, RUNTIME_RUNNING};

use super::{
    allows_input_address, allows_input_endpoint, frame::Frame, link, AllowedPrefix, DesktopOs,
    FocusMode, InputFocus, Layout, LocalNetwork, ShortcutMode,
};

const DESKTOP_TIMEOUT: Duration = Duration::from_millis(500);
pub const STATUS_CONNECTING: i32 = 2;
pub const STATUS_CLOSED: i32 = -1;
pub const STATUS_DISCONNECTED: i32 = -2;

/// One App-approved pairing. Only the currently registered keys can use it.
pub struct InputPeer {
    pub id: String,
    pub identity_key: [u8; 32],
    pub encryption_key: [u8; 32],
}

#[derive(Default)]
struct State {
    closed: bool,
    focus: Option<InputFocus>,
    networks: Vec<LocalNetwork>,
    allowed: Vec<AllowedPrefix>,
    last_desktop_tick: Option<Instant>,
    next: u64,
    link: Option<u64>,
    disconnected: bool,
}

pub struct InputOwner {
    runtime: Weak<RuntimeState>,
    executor: tokio::runtime::Handle,
    pub(crate) peer: InputPeer,
    state: Mutex<State>,
}

pub(crate) struct Attempt {
    pub(super) owner: Arc<InputOwner>,
    serial: u64,
}

impl NetworkRuntime {
    pub fn create_input_owner(&self, peer: InputPeer) -> Option<Arc<InputOwner>> {
        if self.lifecycle.load(std::sync::atomic::Ordering::Acquire) != RUNTIME_RUNNING
            || !crate::stream::validate_peer(&peer.id)
        {
            return None;
        }
        let state = self.state.lock().ok()?.clone()?;
        let mut slot = state.input_owner.lock().ok()?;
        if self.lifecycle.load(std::sync::atomic::Ordering::Acquire) != RUNTIME_RUNNING {
            return None;
        }
        if slot
            .as_ref()
            .is_some_and(|owner| !owner.state.lock().expect("input owner").closed)
        {
            return None;
        }
        let owner = Arc::new(InputOwner {
            runtime: Arc::downgrade(&state),
            executor: self.handle().clone(),
            peer,
            state: Mutex::new(State::default()),
        });
        *slot = Some(Arc::clone(&owner));
        Some(owner)
    }
}

pub(crate) fn stop_runtime_owner(state: &RuntimeState) {
    if let Some(owner) = state.input_owner.lock().expect("input owner slot").take() {
        owner.close();
    }
}

impl InputOwner {
    /// Layout and local network prefixes come from the native desktop adapter.
    /// Stores adapter prefixes separately from the user allowlist.
    ///
    /// User prefixes take effect on the next attach. An adapter recheck compares
    /// only the stored adapter list.
    pub fn attach(
        &self,
        layout: Layout,
        networks: Vec<LocalNetwork>,
        allowed: Vec<AllowedPrefix>,
        platform: DesktopOs,
        shortcuts: ShortcutMode,
    ) -> bool {
        let mut state = self.state.lock().expect("input owner");
        if state.closed
            || state.focus.is_some()
            || networks.is_empty()
            || networks.len() > 32
            || allowed.len() > 8
        {
            return false;
        }
        let mut focus = InputFocus::new(layout);
        focus.use_shortcuts(platform, shortcuts);
        state.focus = Some(focus);
        state.networks = networks;
        state.allowed = allowed;
        state.last_desktop_tick = Some(Instant::now());
        true
    }

    pub fn start(self: &Arc<Self>) -> bool {
        let Some(runtime) = self.runtime.upgrade() else {
            return false;
        };
        let Some(attempt) = self.claim() else {
            return false;
        };
        let supervisor = Arc::clone(&runtime.task_supervisor);
        let _entered = self.executor.enter();
        supervisor
            .spawn_runtime("desktop-input-connect", link::start(runtime, attempt))
            .is_some()
    }

    pub fn close(&self) {
        let mut state = self.state.lock().expect("input owner");
        state.closed = true;
        state.link = None;
        if let Some(focus) = state.focus.as_mut() {
            focus.reset();
        }
    }

    pub fn end_session(&self) {
        let mut state = self.state.lock().expect("input owner");
        state.link = None;
        state.disconnected = false;
        if let Some(focus) = state.focus.as_mut() {
            focus.reset();
        }
    }

    pub fn status(&self) -> i32 {
        let state = self.state.lock().expect("input owner");
        if state.closed {
            return STATUS_CLOSED;
        }
        let Some(focus) = state.focus.as_ref() else {
            return 0;
        };
        match focus.mode() {
            FocusMode::Failed => STATUS_DISCONNECTED,
            FocusMode::Idle if state.link.is_some() => STATUS_CONNECTING,
            FocusMode::Idle if state.disconnected => STATUS_DISCONNECTED,
            other => other as i32,
        }
    }

    pub fn local(&self, event: [i32; 5]) -> bool {
        let mut state = self.state.lock().expect("input owner");
        let now = Instant::now();
        !state.closed
            && state.desktop_is_live(now)
            && state
                .focus
                .as_mut()
                .is_some_and(|focus| focus.local(now, event))
    }

    /// Also renews the local adapter heartbeat. An abandoned adapter cannot
    /// keep authorizing input while its socket remains open.
    pub fn next_action(&self) -> Option<[i32; 5]> {
        let mut state = self.state.lock().expect("input owner");
        let now = Instant::now();
        if let Some(last) = state.last_desktop_tick {
            if now.saturating_duration_since(last) > DESKTOP_TIMEOUT && state.link.is_some() {
                state.closed = true;
                state.link = None;
                if let Some(focus) = state.focus.as_mut() {
                    focus.reset();
                }
            }
        }
        if !state.closed {
            state.last_desktop_tick = Some(now);
        }
        state.focus.as_mut()?.action(now)
    }

    pub(crate) fn claim(self: &Arc<Self>) -> Option<Attempt> {
        let mut state = self.state.lock().ok()?;
        if state.closed || state.link.is_some() || !state.desktop_is_live(Instant::now()) {
            return None;
        }
        state.next = state.next.checked_add(1)?;
        let serial = state.next;
        state.link = Some(serial);
        state.disconnected = false;
        Some(Attempt {
            owner: Arc::clone(self),
            serial,
        })
    }

    /// Accepts on-link addresses and configured private prefixes when no pinned
    /// endpoint is stored locally (such as an inbound cross-subnet peer).
    pub(crate) fn allows(&self, addr: IpAddr) -> bool {
        let state = self.state.lock().expect("input owner");
        !state.closed && allows_input_address(&state.networks, &state.allowed, addr)
    }

    /// On-link addresses use [`allows`]. Configured prefixes and the exact pinned private endpoint are also accepted.
    pub(crate) fn allows_endpoint(&self, addr: IpAddr, pinned: IpAddr) -> bool {
        let state = self.state.lock().expect("input owner");
        !state.closed && allows_input_endpoint(&state.networks, &state.allowed, addr, pinned)
    }

    pub(crate) async fn approved(&self, state: &RuntimeState) -> bool {
        let peers = state.peers.read().await;
        peers.get(&self.peer.id).is_some_and(|peer| {
            peer.identity_public_key == self.peer.identity_key
                && peer.e2e_public_key == self.peer.encryption_key
                && peer.e2ee_policy == E2eePolicy::Required
        })
    }
}

impl State {
    fn desktop_is_live(&self, now: Instant) -> bool {
        self.last_desktop_tick
            .is_some_and(|last| now.saturating_duration_since(last) <= DESKTOP_TIMEOUT)
    }
}

impl Attempt {
    fn with_focus<T>(&self, action: impl FnOnce(&mut InputFocus, Instant) -> T) -> Option<T> {
        let mut state = self.owner.state.lock().ok()?;
        let now = Instant::now();
        if state.closed || state.link != Some(self.serial) || !state.desktop_is_live(now) {
            return None;
        }
        let focus = state.focus.as_mut()?;
        (focus.mode() != FocusMode::Failed).then(|| action(focus, now))
    }

    pub(super) fn healthy(&self) -> bool {
        self.with_focus(|_, _| ()).is_some()
    }

    pub(super) fn local_platform(&self) -> Option<DesktopOs> {
        self.with_focus(|focus, _| focus.local_platform())
    }

    pub(super) fn activate(&self, controller: bool, remote: DesktopOs) -> bool {
        self.with_focus(|focus, _| {
            focus.peer_platform(remote);
            focus.activate(controller);
        })
        .is_some()
    }

    pub(super) fn receive(&self, frame: Frame) -> bool {
        self.with_focus(|focus, now| focus.receive(now, frame))
            .unwrap_or(false)
    }

    pub(super) fn outgoing(&self) -> Option<Frame> {
        self.with_focus(|focus, now| {
            focus.tick(now);
            focus.outgoing(now)
        })
        .flatten()
    }
}

impl Drop for Attempt {
    fn drop(&mut self) {
        let mut state = self.owner.state.lock().expect("input owner");
        if state.link == Some(self.serial) {
            state.link = None;
            state.disconnected = true;
            if let Some(focus) = state.focus.as_mut() {
                focus.reset();
            }
        }
    }
}
