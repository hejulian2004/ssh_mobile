//! Bidirectional focus handoff and ordered desktop input delivery.
use std::time::{Duration, Instant};

use super::focus_hotkey::{HotkeyAction, LocalHotkeys, Pressed};
pub use super::focus_queue::FocusMode;
use super::focus_queue::{Event, FocusQueues, Point};
use super::keymap::{DesktopOs, ShortcutMap, ShortcutMode};
use super::{frame::*, Edge, Layout};

pub(crate) const QUEUE_AGE: Duration = Duration::from_millis(120);
const CROSS_TIMEOUT: Duration = Duration::from_millis(150);
const RECROSS_DELAY: Duration = Duration::from_millis(180);
/// Return focus to the local desktop without tearing down the session.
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
    physical: Pressed,
    injected: Pressed,
    hotkeys: LocalHotkeys,
    toggle_pending: bool,
    pub(super) deadline: Option<Instant>,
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
            physical: Pressed::empty(),
            injected: Pressed::empty(),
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

    /// Wake the writer for buffered input or a failure requiring teardown.
    pub(super) fn needs_writer(&self) -> bool {
        self.queues.has_frames() || self.mode == FocusMode::Failed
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
        // edge crossing or hotkey switching via `self.physical.held()`.
        self.physical = Pressed::empty();
        self.injected = Pressed::empty();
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
            self.injected = Pressed::empty();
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
                self.physical.buttons.fill(false);
            }
            return false;
        }
        if kind == ENTER_REMOTE {
            if matches!(self.mode, FocusMode::Local | FocusMode::Standby) {
                self.physical.buttons.fill(false);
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
            return matches!(self.mode, FocusMode::Remote | FocusMode::Entering)
                && matches!(kind, MOVE | SCROLL);
        }
        let switch_input = self.mode == FocusMode::Remote
            && self
                .shortcuts
                .shift_tapped(now, [kind, a, b, c, d], self.physical.held());
        self.physical.update(kind, a, b);
        if self.mode == FocusMode::Receiving {
            return self.local_while_receiving(now, kind, a, b, c, d);
        }
        let suppressed = kind == KEY && self.hotkey(now, a, b);
        // The final release may itself be the suppressed Space key.
        if self.toggle_pending && !self.physical.held() {
            self.toggle_pending = false;
            self.enter(now, u16::MAX / 2);
            return suppressed;
        }
        if suppressed {
            return true;
        }
        match self.mode {
            FocusMode::Local | FocusMode::Standby => {
                if kind == MOVE && !self.physical.held() {
                    if let Some(position) = self.layout.crossing(self.edge, (a, b), (c, d)) {
                        self.enter(now, position);
                    }
                }
                false
            }
            FocusMode::Entering => {
                if matches!(kind, KEY | BUTTON) && b == 1 {
                    self.leave(now, true);
                    return false;
                }
                if matches!(kind, MOVE | SCROLL) {
                    let (x, y) = if kind == MOVE { (c, d) } else { (a, b) };
                    if !self.queues.buffer_entering(kind, x, y) {
                        self.fail();
                    }
                    return true;
                }
                false
            }
            FocusMode::Remote => {
                if kind == KEY {
                    for (usage, down) in self.shortcuts.translate(&self.physical.keys, a, b).iter()
                    {
                        self.send(now, [KEY, self.generation, usage, down, 0]);
                    }
                    if switch_input {
                        // macOS Control-Space must follow the physical Shift release.
                        for (usage, down) in [(0xe0, 1), (0x2c, 1), (0x2c, 0), (0xe0, 0)] {
                            self.send(now, [KEY, self.generation, usage, down, 0]);
                        }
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
            self.queues.observe_local_pointer(self.cursor);
            if !self.physical.held()
                && !self.injected.held()
                && self.inhibit.is_none_or(|until| now >= until)
            {
                if let Some(position) = self.layout.crossing(self.edge, (a, b), (c, d)) {
                    self.handoff_to_remote(now, position);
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

    fn hotkey(&mut self, now: Instant, usage: i32, down: i32) -> bool {
        match self
            .hotkeys
            .check_active(&self.physical.keys, self.mode, usage, down)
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
        self.toggle_pending = false;
        self.returning = returning;
        self.generation = generation;
        self.mode = FocusMode::Entering;
        self.queues.cancel_entering();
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
        self.queues.cancel_entering();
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
                self.injected = Pressed::empty();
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
        self.queues.cancel_entering();
        self.generation = generation;
        self.cursor = cursor;
        self.edge = edge;
        self.deadline = None;
        self.hotkeys.clear_receiver_mods();
        self.toggle_pending = false;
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
            (FocusMode::Entering, ENTERED)
                if generation == self.generation && !self.physical.held() =>
            {
                tracing::info!(generation, "input_sharing controller received ENTERED");
                self.deadline = None;
                self.mode = FocusMode::Remote;
                if !self.queues.confirm_entering(now, self.generation) {
                    self.fail();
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
            let held = self.physical.held() || self.injected.held();
            if !held && self.inhibit.is_none_or(|until| now >= until) {
                if let Some(fraction) = self.layout.return_crossing(self.edge, self.cursor, (a, b))
                {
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
            self.injected.update(kind, a, b);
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
