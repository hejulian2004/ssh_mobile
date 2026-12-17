use std::time::{Duration, Instant};

use super::focus_hotkey::{HotkeyAction, LocalHotkeys};
pub use super::focus_queue::FocusMode;
use super::focus_queue::{Event, FocusQueues, Point};
use super::keymap::{DesktopOs, ShortcutMap, ShortcutMode};
use super::{frame::*, Edge, Layout};

pub(crate) const QUEUE_AGE: Duration = Duration::from_millis(120);
const CROSS_TIMEOUT: Duration = Duration::from_millis(150);
const RECROSS_DELAY: Duration = Duration::from_millis(180);
/// Local-only platform control code that returns active remote control back to
/// the local desktop (for example during a cross-screen drag-promise handoff)
/// without tearing down the session.
const RETURN_LOCAL: i32 = 12;
/// Local-only platform control code that enters remote control during an active
/// drag-promise handoff while the physical mouse button is held down.
const ENTER_REMOTE: i32 = 13;

pub struct InputFocus {
    layout: Layout,
    initiator: bool,
    mode: FocusMode,
    generation: i32,
    edge: Edge,
    cursor: Point,
    returning: Point,
    keys: [bool; 232],
    buttons: [bool; 6],
    hotkeys: LocalHotkeys,
    toggle_pending: bool,
    deadline: Option<Instant>,
    inhibit: Option<Instant>,
    queues: FocusQueues,
    shortcuts: ShortcutMap,
}

impl InputFocus {
    pub fn new(layout: Layout) -> Self {
        let cursor = layout.center();
        let edge = layout.edge;
        Self {
            layout,
            initiator: false,
            mode: FocusMode::Idle,
            generation: 0,
            edge,
            cursor,
            returning: cursor,
            keys: [false; 232],
            buttons: [false; 6],
            hotkeys: LocalHotkeys::default(),
            toggle_pending: false,
            deadline: None,
            inhibit: None,
            queues: FocusQueues::default(),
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
        self.initiator = controller;
        self.generation = 0;
        self.edge = self.layout.edge;
        self.mode = self.home_mode();
        // Clear any physical key/button state observed while Idle (before the
        // session started) so a stale down event cannot permanently block
        // edge crossing or hotkey switching via `self.held()`.
        self.keys.fill(false);
        self.buttons.fill(false);
        self.hotkeys.reset();
        self.toggle_pending = false;
        self.deadline = None;
        self.inhibit = None;
        self.queues.clear_outbox();
    }

    fn home_mode(&self) -> FocusMode {
        if self.initiator {
            FocusMode::Local
        } else {
            FocusMode::Standby
        }
    }

    pub fn reset(&mut self) {
        if self.mode == FocusMode::Remote {
            self.queues.set_restore(self.returning);
        }
        if self.mode == FocusMode::Receiving {
            self.keys.fill(false);
            self.buttons.fill(false);
        }
        self.edge = self.layout.edge;
        self.hotkeys.clear_receiver_mods();
        self.mode = FocusMode::Idle;
        self.deadline = None;
        self.toggle_pending = false;
        self.queues.set_release();
        self.queues.clear_all();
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
            if matches!(self.mode, FocusMode::Local | FocusMode::Standby) {
                self.buttons.fill(false);
                self.enter(now, u16::MAX / 2);
            } else if self.mode == FocusMode::Receiving {
                self.handoff_to_remote(now, u16::MAX / 2);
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
            return self.local_while_receiving(now, kind, a, b, c, d);
        }
        self.track_physical(kind, a, b);
        if kind == KEY && self.hotkey(now, a, b) {
            return true;
        }

        match self.mode {
            FocusMode::Local | FocusMode::Standby => {
                if !self.held() && self.toggle_pending {
                    self.toggle_pending = false;
                    self.enter(now, u16::MAX / 2);
                } else if kind == MOVE && !self.held() {
                    if let Some(position) = self.layout.crossing(self.edge, (a, b), (c, d)) {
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
                    return false;
                }
                if kind == MOVE {
                    self.queues.buffer_entering_motion(c, d);
                    return true;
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

    fn local_while_receiving(
        &mut self,
        now: Instant,
        kind: i32,
        a: i32,
        b: i32,
        c: i32,
        d: i32,
    ) -> bool {
        if kind == KEY {
            return match self.hotkeys.check_receiving(a, b) {
                HotkeyAction::None => false,
                HotkeyAction::Suppress => true,
                HotkeyAction::Fail => {
                    self.fail();
                    true
                }
                HotkeyAction::Leave => {
                    self.leave(now, true);
                    true
                }
                HotkeyAction::Toggle => false,
            };
        }
        if kind == MOVE {
            // Keep the receiver cursor aligned with local trackpad motion so
            // subsequent remote moves continue smoothly without jumping.
            self.cursor = (a, b);
            if !self.held() && self.inhibit.is_none_or(|until| now >= until) {
                if let Some(position) = self.layout.crossing(self.edge, (a, b), (c, d)) {
                    if c.unsigned_abs().max(d.unsigned_abs()) >= 2 {
                        self.handoff_to_remote(now, position);
                    }
                }
            }
        }
        false
    }

    fn handoff_to_remote(&mut self, now: Instant, fraction: u16) {
        self.leave(now, true);
        self.inhibit = None;
        self.enter(now, fraction);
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
        match self
            .hotkeys
            .check_active(&self.keys, self.mode, usage, down)
        {
            HotkeyAction::None => false,
            HotkeyAction::Suppress => true,
            HotkeyAction::Fail => {
                self.fail();
                true
            }
            HotkeyAction::Toggle => {
                self.toggle_pending = true;
                true
            }
            HotkeyAction::Leave => {
                self.leave(now, true);
                true
            }
        }
    }

    fn enter(&mut self, now: Instant, fraction: u16) {
        if self.inhibit.is_some_and(|until| now < until) {
            return;
        }
        let returning = self.layout.entry_or_fallback(self.edge, fraction);
        let Some(generation) = self.generation.checked_add(1) else {
            self.fail();
            return;
        };
        tracing::info!(generation, edge = ?self.edge, fraction, "input_sharing sending ENTER");
        self.returning = returning;
        self.generation = generation;
        self.mode = FocusMode::Entering;
        self.queues.take_entering_motion();
        self.deadline = Some(now + CROSS_TIMEOUT);
        let frame = [
            ENTER,
            generation,
            self.edge.opposite() as i32,
            i32::from(fraction),
            0,
        ];
        self.send(now, frame);
    }

    fn leave(&mut self, now: Instant, notify: bool) {
        self.leave_with_position(now, notify, None);
    }

    fn leave_with_position(&mut self, now: Instant, notify: bool, position: Option<u16>) {
        self.deadline = None;
        self.queues.take_entering_motion();
        self.inhibit = Some(now + RECROSS_DELAY);
        self.queues.clear_actions();
        self.shortcuts.clear();
        self.hotkeys.clear_receiver_mods();
        let home = self.home_mode();
        match self.mode {
            FocusMode::Remote => {
                if let Some(fraction) = position {
                    self.returning = self.layout.entry_or_fallback(self.edge, fraction);
                }
                self.queues.set_restore(self.returning);
                self.mode = home;
            }
            FocusMode::Receiving => {
                self.keys.fill(false);
                self.buttons.fill(false);
                self.queues.set_release();
                self.mode = home;
            }
            FocusMode::Entering => self.mode = home,
            _ => return,
        }
        // Retain a pending ENTER so its generation is still consumed by the peer.
        self.queues.retain_control_frames();
        if notify {
            let encoded = position.map_or(0, |fraction| 1 + i32::from(fraction));
            self.send(now, [LEAVE, self.generation, encoded, 0, 0]);
        }
    }

    fn accept_enter(&mut self, now: Instant, generation: i32, edge: Edge, fraction: u16) {
        let cursor = self.layout.entry_or_fallback(edge, fraction);
        tracing::info!(
            generation,
            ?edge,
            x = cursor.0,
            y = cursor.1,
            "input_sharing accepted ENTER"
        );
        self.queues.clear_actions();
        self.queues.clear_restore();
        self.generation = generation;
        self.cursor = cursor;
        self.edge = edge;
        self.deadline = None;
        self.hotkeys.clear_receiver_mods();
        self.mode = FocusMode::Receiving;
        self.inhibit = Some(now + RECROSS_DELAY);
        self.queue_action(now, [MOVE, cursor.0, cursor.1, 0, 0]);
        self.send(now, [ENTERED, generation, 0, 0, 0]);
    }

    pub fn receive(&mut self, now: Instant, frame: Frame) -> bool {
        self.tick(now);
        let [kind, generation, a, b, _] = frame.words();
        match (self.mode, kind) {
            (FocusMode::Local | FocusMode::Standby, ENTER)
                if generation == self.generation.saturating_add(1) =>
            {
                let Ok(edge) = Edge::try_from(a) else {
                    return false;
                };
                self.accept_enter(now, generation, edge, b as u16);
                true
            }
            (FocusMode::Entering, ENTER) if generation == self.generation => {
                if self.initiator {
                    // Simultaneous edge-cross glare: initiator keeps priority.
                    return true;
                }
                let Ok(edge) = Edge::try_from(a) else {
                    return false;
                };
                self.accept_enter(now, generation, edge, b as u16);
                true
            }
            (FocusMode::Entering, ENTERED) if generation == self.generation && !self.held() => {
                tracing::info!(generation, "input_sharing controller received ENTERED");
                self.deadline = None;
                self.mode = FocusMode::Remote;
                let (dx, dy) = self.queues.take_entering_motion();
                if dx != 0 || dy != 0 {
                    self.send(now, [MOVE, self.generation, dx, dy, 0]);
                }
                true
            }
            (FocusMode::Entering | FocusMode::Remote | FocusMode::Receiving, LEAVE)
                if generation == self.generation =>
            {
                tracing::info!(mode = ?self.mode, generation, "input_sharing received LEAVE");
                let position = (a > 0).then_some((a - 1) as u16);
                self.leave_with_position(now, false, position);
                true
            }
            (FocusMode::Receiving, MOVE | BUTTON | KEY | SCROLL)
                if generation == self.generation =>
            {
                self.inject(now, kind, a, b);
                true
            }
            (
                FocusMode::Local | FocusMode::Standby,
                ENTERED | LEAVE | MOVE | BUTTON | KEY | SCROLL,
            ) if generation <= self.generation => true,
            (
                FocusMode::Entering | FocusMode::Remote | FocusMode::Receiving,
                ENTERED | LEAVE | MOVE | BUTTON | KEY | SCROLL,
            ) if generation < self.generation => true,
            _ => false,
        }
    }

    fn inject(&mut self, now: Instant, kind: i32, a: i32, b: i32) {
        if kind == MOVE {
            let held = self.held();
            if !held && self.inhibit.is_none_or(|until| now >= until) {
                if let Some(fraction) = self.layout.crossing(self.edge, self.cursor, (a, b)) {
                    // Always hand off on edge return regardless of who initiated,
                    // so the vacated desktop hides its cursor and routes its
                    // physical keyboard/mouse to whichever screen holds the cursor.
                    self.handoff_to_remote(now, fraction);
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
        if !self.queues.push_action(now, event) {
            self.fail();
        }
    }

    fn send(&mut self, now: Instant, words: Event) {
        if !self.queues.push_frame(now, words) {
            self.fail();
        }
    }

    pub fn outgoing(&mut self, now: Instant) -> Option<Frame> {
        match self.queues.pop_frame(now) {
            Ok(frame) => frame,
            Err(()) => {
                self.fail();
                None
            }
        }
    }

    pub fn action(&mut self, now: Instant) -> Option<Event> {
        match self.queues.pop_action(now) {
            Ok(event) => event,
            Err(()) => {
                self.fail();
                None
            }
        }
    }
}
