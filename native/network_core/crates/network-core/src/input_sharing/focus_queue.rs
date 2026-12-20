use std::collections::VecDeque;
use std::time::Instant;

use super::focus::QUEUE_AGE;
use super::frame::*;

const CAPACITY: usize = 64;
// Keep space for key/button transitions and control frames during gesture bursts.
const MOTION_WATERMARK: usize = CAPACITY * 3 / 4;

pub(super) type Event = [i32; 5];
pub(super) type Point = (i32, i32);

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

/// Bounded, coalescing outbound frame and local platform action queues.
#[derive(Default)]
pub(super) struct FocusQueues {
    outbox: VecDeque<(Instant, Frame)>,
    actions: VecDeque<(Instant, Event)>,
    release: bool,
    restore: Option<Point>,
    local_pointer: Option<Point>,
    entering: VecDeque<Event>,
}

impl FocusQueues {
    /// Whether the transport has work, independent of pending desktop actions.
    pub(super) fn has_frames(&self) -> bool {
        !self.outbox.is_empty()
    }

    pub(super) fn clear_outbox(&mut self) {
        self.outbox.clear();
    }

    pub(super) fn clear_actions(&mut self) {
        self.actions.clear();
        self.local_pointer = None;
    }

    pub(super) fn clear_all(&mut self) {
        self.outbox.clear();
        self.clear_actions();
        self.entering.clear();
    }

    /// The platform already moved the cursor. Only rebase on an injected click,
    /// never synthesize a second move in response to physical motion alone.
    pub(super) fn observe_local_pointer(&mut self, point: Point) {
        if self.actions.back().is_some_and(|(_, e)| e[0] == MOVE) {
            self.actions.pop_back();
        }
        self.local_pointer = Some(point);
    }

    /// Hold movement and wheel samples until the peer confirms focus.
    pub(super) fn buffer_entering(&mut self, kind: i32, x: i32, y: i32) -> bool {
        let event = [kind, x.clamp(-4096, 4096), y.clamp(-4096, 4096), 0, 0];
        if let Some(last) = motion_tail(&mut self.entering, kind, |e| e[0]) {
            if merge_delta(last, event, 1) {
                return true;
            }
        }
        if self.entering.len() == CAPACITY {
            return false;
        }
        self.entering.push_back(event);
        true
    }

    /// Discard unacknowledged input on cancellation or generation changes.
    pub(super) fn cancel_entering(&mut self) {
        self.entering.clear();
    }

    /// Only the acknowledged generation may transmit these relative events.
    pub(super) fn confirm_entering(&mut self, now: Instant, generation: i32) -> bool {
        while let Some([kind, x, y, ..]) = self.entering.pop_front() {
            if !self.push_frame(now, [kind, generation, x, y, 0]) {
                return false;
            }
        }
        true
    }

    pub(super) fn set_release(&mut self) {
        self.release = true;
    }

    pub(super) fn set_restore(&mut self, point: Point) {
        self.restore = Some(point);
    }

    pub(super) fn clear_restore(&mut self) {
        self.restore = None;
    }

    pub(super) fn retain_control_frames(&mut self) {
        self.outbox
            .retain(|(_, frame)| !matches!(frame.words()[0], MOVE | SCROLL | KEY | BUTTON));
    }

    /// Queues a local platform action, coalescing consecutive pointer moves.
    /// Returns `false` when the bounded queue overflows.
    pub(super) fn push_action(&mut self, now: Instant, event: Event) -> bool {
        let kind = event[0];
        if kind == BUTTON {
            if let Some((x, y)) = self.local_pointer.take() {
                if !self.push_action(now, [MOVE, x, y, 0, 0]) {
                    return false;
                }
            }
        } else if kind == MOVE {
            self.local_pointer = None;
        }
        if let Some((_, last)) = motion_tail(&mut self.actions, kind, |(_, e)| e[0]) {
            if kind == MOVE {
                *last = event;
                return true;
            }
            if merge_delta(last, event, 1) {
                return true;
            }
        }
        if self.actions.len() == CAPACITY {
            return false;
        }
        self.actions.push_back((now, event));
        true
    }

    /// Queues an outbound frame, coalescing consecutive relative pointer moves.
    /// Returns `false` on overflow or invalid frame encoding.
    pub(super) fn push_frame(&mut self, now: Instant, words: Event) -> bool {
        if let Some((_, last)) = motion_tail(&mut self.outbox, words[0], |(_, f)| f.words()[0]) {
            let mut combined = last.words();
            if combined[1] == words[1] && merge_delta(&mut combined, words, 2) {
                if let Ok(frame) = Frame::try_from(combined) {
                    *last = frame;
                    return true;
                }
            }
        }
        if self.outbox.len() == CAPACITY {
            return false;
        }
        let Ok(frame) = Frame::try_from(words) else {
            return false;
        };
        self.outbox.push_back((now, frame));
        true
    }

    /// Pops the next outbound frame, returning `Err(())` if it exceeded `QUEUE_AGE`.
    pub(super) fn pop_frame(&mut self, now: Instant) -> Result<Option<Frame>, ()> {
        let Some((queued, frame)) = self.outbox.pop_front() else {
            return Ok(None);
        };
        if now.saturating_duration_since(queued) > QUEUE_AGE {
            return Err(());
        }
        Ok(Some(frame))
    }

    /// Pops the next platform action, prioritizing release and cursor restore.
    pub(super) fn pop_action(&mut self, now: Instant) -> Result<Option<Event>, ()> {
        if std::mem::take(&mut self.release) {
            return Ok(Some([LEAVE, 0, 0, 0, 0]));
        }
        if let Some((x, y)) = self.restore.take() {
            return Ok(Some([MOVE, x, y, 0, 0]));
        }
        let Some((queued, event)) = self.actions.pop_front() else {
            return Ok(None);
        };
        if now.saturating_duration_since(queued) > QUEUE_AGE {
            return Err(());
        }
        Ok(Some(event))
    }
}

/// Normally batch adjacent samples only. Under pressure, treat a trailing
/// move/scroll pair as one gesture sample with independent axes. Never look
/// beyond the pair or past a key, button, or focus change.
fn motion_tail<T>(queue: &mut VecDeque<T>, kind: i32, tag: impl Fn(&T) -> i32) -> Option<&mut T> {
    if !matches!(kind, MOVE | SCROLL) {
        return None;
    }
    let last = tag(queue.back()?);
    if last == kind {
        return queue.back_mut();
    }
    if queue.len() < MOTION_WATERMARK || !matches!(last, MOVE | SCROLL) {
        return None;
    }
    let i = queue.len() - 2;
    queue.get_mut(i).filter(|item| tag(item) == kind)
}

/// Keep the original timestamp and respect the per-axis wire limit.
fn merge_delta(last: &mut Event, next: Event, axis: usize) -> bool {
    if last[0] != next[0] {
        return false;
    }
    let x = last[axis].saturating_add(next[axis]);
    let y = last[axis + 1].saturating_add(next[axis + 1]);
    if x.unsigned_abs().max(y.unsigned_abs()) > 4096 {
        return false;
    }
    last[axis] = x;
    last[axis + 1] = y;
    true
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;

    #[test]
    fn action_queue_coalesces_moves_prioritizes_control_and_enforces_limits() {
        let now = Instant::now();
        let mut queues = FocusQueues::default();
        assert!(queues.push_action(now, [MOVE, 10, 20, 0, 0]));
        assert!(queues.push_action(now, [MOVE, 30, 40, 0, 0]));
        queues.set_release();
        queues.set_restore((5, 6));
        assert_eq!(queues.pop_action(now), Ok(Some([LEAVE, 0, 0, 0, 0])));
        assert_eq!(queues.pop_action(now), Ok(Some([MOVE, 5, 6, 0, 0])));
        assert_eq!(queues.pop_action(now), Ok(Some([MOVE, 30, 40, 0, 0])));
        assert_eq!(queues.pop_action(now), Ok(None));

        for i in 0..CAPACITY {
            assert!(queues.push_action(now, [KEY, 4 + (i as i32 % 10), 1, 0, 0]));
        }
        assert!(!queues.push_action(now, [KEY, 4, 1, 0, 0]));
        assert_eq!(
            queues.pop_action(now + QUEUE_AGE + Duration::from_millis(1)),
            Err(())
        );
        queues.clear_actions();
        assert_eq!(queues.pop_action(now), Ok(None));
    }

    #[test]
    fn frame_queue_coalesces_moves_retains_control_and_enforces_limits() {
        let now = Instant::now();
        let mut queues = FocusQueues::default();
        assert!(queues.push_frame(now, [ENTER, 1, 0, 100, 0]));
        assert!(queues.push_frame(now, [MOVE, 1, 3, -2, 0]));
        assert!(queues.push_frame(now, [MOVE, 1, 4, 5, 0]));
        queues.retain_control_frames();
        assert_eq!(queues.pop_frame(now).unwrap().unwrap().words()[0], ENTER);
        assert_eq!(queues.pop_frame(now), Ok(None));

        assert!(!queues.push_frame(now, [99, 0, 0, 0, 0]));
        for _ in 0..CAPACITY {
            assert!(queues.push_frame(now, [KEY, 1, 4, 1, 0]));
        }
        assert!(!queues.push_frame(now, [KEY, 1, 4, 1, 0]));
        assert_eq!(
            queues.pop_frame(now + QUEUE_AGE + Duration::from_millis(1)),
            Err(())
        );
        queues.clear_outbox();
        queues.clear_all();
        assert_eq!(queues.pop_frame(now), Ok(None));
    }
}
