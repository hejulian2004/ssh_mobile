use std::net::IpAddr;
use std::sync::{Arc, Mutex, Weak};
use std::time::{Duration, Instant};

use network_protocol::E2eePolicy;

use crate::runtime::{NetworkRuntime, RuntimeState, RUNTIME_RUNNING};

use super::{
    allows_input_address, allows_input_endpoint, frame::Frame, link, AllowedPrefix, DesktopOs,
    FocusMode, InputFocus, Layout, LocalNetwork, ShortcutMode,
};

/// Queue notifications handle input. This fallback only checks for stalled owners.
pub(super) const HEALTH_CHECK: Duration = Duration::from_millis(25);
const DESKTOP_TIMEOUT: Duration = Duration::from_secs(2);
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
    stop_requested: Option<u64>,
    peer_stopped: bool,
    radio: Option<super::bluetooth::RadioPort>,
    stopping_radio: Option<(u64, super::bluetooth::RadioPort)>,
    control_port: u16,
}

pub struct InputOwner {
    runtime: Weak<RuntimeState>,
    executor: tokio::runtime::Handle,
    pub(super) input_ready: tokio::sync::Notify,
    pub(crate) peer: InputPeer,
    state: Mutex<State>,
}

pub(crate) struct Attempt {
    pub(super) owner: Arc<InputOwner>,
    pub(super) serial: u64,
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
            input_ready: tokio::sync::Notify::new(),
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
    /// An empty adapter list permits only Bluetooth. Both IP admission checks
    /// reject empty lists, even when a pinned endpoint is present.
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
        if state.closed || state.focus.is_some() || networks.len() > 32 || allowed.len() > 8 {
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
        if self.state.lock().expect("input owner").networks.is_empty() {
            return false;
        }
        let Some(attempt) = self.claim() else {
            return false;
        };
        let supervisor = Arc::clone(&runtime.task_supervisor);
        let _entered = self.executor.enter();
        supervisor
            .spawn_runtime("desktop-input-connect", link::start(runtime, attempt, None))
            .is_some()
    }

    /// Give a single physical channel the current input attempt. No IP endpoint is installed.
    pub fn bluetooth_open(self: &Arc<Self>, initiator: bool) -> Option<u64> {
        let runtime = self.runtime.upgrade()?;
        let attempt = self.claim()?;
        let serial = attempt.serial;
        let upgrade = super::upgrade::Upgrade::new(&attempt, initiator);
        let (port, pipe) = super::bluetooth::pair(Arc::clone(&upgrade));
        {
            let mut state = self.state.lock().ok()?;
            if state.link != Some(serial) {
                return None;
            }
            state.radio = Some(port);
        }
        let supervisor = Arc::clone(&runtime.task_supervisor);
        let _entered = self.executor.enter();
        supervisor.spawn_runtime(
            "desktop-input-bluetooth",
            super::bluetooth::run(runtime, attempt, pipe, initiator, upgrade),
        )?;
        Some(serial)
    }

    /// Return one session-scoped HTTPS candidate without blocking the desktop.
    pub fn lan_candidate(&self, control_port: u16) -> u64 {
        let Ok(mut state) = self.state.lock() else {
            return 0;
        };
        state.control_port = control_port;
        let upgrade = state.radio.as_ref().map(|r| r.upgrade.clone());
        drop(state);
        upgrade.map_or(0, |u| u.next_ticket())
    }

    /// A pinned HTTPS check has installed the direct endpoint for this ticket.
    pub fn lan_verified(&self, ticket: u64) -> bool {
        let Some(runtime) = self.runtime.upgrade() else {
            return false;
        };
        let Some((attempt, promotion)) = self.promotion(Some(ticket)) else {
            return false;
        };
        let supervisor = Arc::clone(&runtime.task_supervisor);
        let _entered = self.executor.enter();
        supervisor
            .spawn_runtime(
                "desktop-input-lan",
                link::start(runtime, attempt, Some(promotion)),
            )
            .is_some()
    }

    /// Borrow the current focus for a provisional stream, never a new grant.
    pub(super) fn promotion(
        &self,
        ticket: Option<u64>,
    ) -> Option<(Arc<Attempt>, super::upgrade::Promotion)> {
        let upgrade = self.state.lock().ok()?.radio.as_ref()?.upgrade.clone();
        upgrade.reserve(ticket)
    }

    /// Detach the matching carrier only after both ends drained radio input.
    pub(super) fn promoted(&self, serial: u64) -> bool {
        let mut state = self.state.lock().expect("input owner");
        state.link == Some(serial) && state.radio.take().is_some()
    }

    /// Advertise only current, explicitly eligible local unicast addresses.
    pub(super) fn advertisements(&self) -> (u16, Vec<std::net::Ipv4Addr>) {
        let state = self.state.lock().expect("input owner");
        let mut addresses = Vec::new();
        for ip in state
            .networks
            .iter()
            .filter_map(|network| network.candidate())
        {
            if state
                .allowed
                .iter()
                .any(|prefix| prefix.contains(ip.into()))
                && !addresses.contains(&ip)
            {
                addresses.push(ip);
            }
        }
        (state.control_port, addresses)
    }

    /// Ignore delayed OS callbacks belonging to a previous socket.
    fn radio<T>(
        &self,
        serial: u64,
        op: impl FnOnce(&mut super::bluetooth::RadioPort) -> Option<T>,
    ) -> Option<T> {
        let mut state = self.state.lock().ok()?;
        if state.link != Some(serial) {
            return None;
        }
        op(state.radio.as_mut()?)
    }

    /// Feed a bounded byte chunk. The caller must close on rejection.
    pub fn bluetooth_write(&self, serial: u64, bytes: &[u8]) -> bool {
        self.radio(serial, |port| port.push(bytes)).is_some()
    }

    /// Poll without blocking the desktop hook. None means the channel is stale.
    pub fn bluetooth_read(&self, serial: u64, buffer: &mut [u8]) -> Option<usize> {
        let mut state = self.state.lock().ok()?;
        if state.link == Some(serial) {
            return state.radio.as_mut()?.pop(buffer);
        }
        let (_, port) = state
            .stopping_radio
            .as_mut()
            .filter(|(id, _)| *id == serial)?;
        match (port.pop(buffer), port.is_closed()) {
            (Some(n), _) if n > 0 => Some(n),
            (Some(0), false) => Some(0),
            _ => {
                state.stopping_radio = None;
                None
            }
        }
    }

    /// Restore local control immediately on physical link loss.
    pub fn bluetooth_close(&self, serial: u64) {
        let mut state = self.state.lock().expect("input owner");
        if state.link == Some(serial)
            && state
                .radio
                .as_ref()
                .is_some_and(|r| !r.upgrade.committing())
        {
            let disconnected = !state.peer_stopped;
            state.reset_link(disconnected);
        }
    }

    pub fn close(&self) {
        let mut state = self.state.lock().expect("input owner");
        state.closed = true;
        state.stop_requested = None;
        state.stopping_radio = None;
        state.reset_link(false);
        drop(state);
        self.input_ready.notify_waiters();
    }

    pub fn end_session(&self) {
        let mut state = self.state.lock().expect("input owner");
        let serial = state.link;
        state.stop_requested = serial;
        let radio = state.radio.take();
        state.stopping_radio = serial.zip(radio);
        state.reset_link(false);
        drop(state);
        self.input_ready.notify_one();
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
        let consumed = !state.closed
            && state.desktop_is_live(now)
            && state
                .focus
                .as_mut()
                .is_some_and(|focus| focus.local(now, event));
        // A crossing can queue ENTER even when the local event was not consumed.
        if state.link.is_some() && state.focus.as_ref().is_some_and(InputFocus::needs_writer) {
            drop(state);
            self.input_ready.notify_one();
        }
        consumed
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
                state.radio = None;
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

    pub(crate) fn claim(self: &Arc<Self>) -> Option<Arc<Attempt>> {
        let mut state = self.state.lock().ok()?;
        if state.closed || state.link.is_some() || !state.desktop_is_live(Instant::now()) {
            return None;
        }
        state.next = state.next.checked_add(1)?;
        let serial = state.next;
        state.link = Some(serial);
        state.stop_requested = None;
        state.peer_stopped = false;
        state.stopping_radio = None;
        state.disconnected = false;
        Some(Arc::new(Attempt {
            owner: Arc::clone(self),
            serial,
        }))
    }

    /// Accepts on-link addresses and configured unicast prefixes when no pinned
    /// endpoint is stored locally (such as an inbound cross-subnet peer).
    pub(crate) fn allows(&self, addr: IpAddr) -> bool {
        let state = self.state.lock().expect("input owner");
        !state.closed && allows_input_address(&state.networks, &state.allowed, addr)
    }

    /// On-link addresses use [`allows`]. Configured prefixes and the exact pinned unicast endpoint are also accepted.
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

    /// Clears the active link and resets focus without dropping `stopping_radio`.
    fn reset_link(&mut self, disconnected: bool) {
        self.link = None;
        self.radio = None;
        self.peer_stopped = false;
        self.disconnected = disconnected;
        if let Some(focus) = self.focus.as_mut() {
            focus.reset();
        }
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

    /// Returns true only when this attempt ended via an explicit `end_session`.
    pub(super) fn stop_requested(&self) -> bool {
        self.owner
            .state
            .lock()
            .is_ok_and(|state| !state.closed && state.stop_requested == Some(self.serial))
    }

    /// Records that the peer explicitly stopped this session via a STOP frame.
    pub(super) fn mark_peer_stopped(&self) {
        if let Ok(mut state) = self.owner.state.lock() {
            if state.link == Some(self.serial) {
                state.peer_stopped = true;
            }
        }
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
        let (accepted, wake) = self
            .with_focus(|focus, now| (focus.receive(now, frame), focus.needs_writer()))
            .unwrap_or_default();
        // ENTERED may release buffered movement. Ordinary inbound movement
        // only needs the desktop queue unless it crosses a return edge.
        if wake {
            self.owner.input_ready.notify_one();
        }
        accepted
    }

    /// Keep a bounded health check even when idle. Incoming radio reads can
    /// cancel this wait, so the caller retains the absolute check deadline.
    pub(super) async fn wait_for_input(&self, check: Instant) {
        let deadline = self
            .with_focus(|focus, _| focus.deadline.unwrap_or(check).min(check))
            .unwrap_or_else(Instant::now);
        let _ = tokio::time::timeout_at(deadline.into(), self.owner.input_ready.notified()).await;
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
            let disconnected = !state.peer_stopped;
            state.reset_link(disconnected);
        }
    }
}
