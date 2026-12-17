use std::collections::VecDeque;
use std::time::Instant;

use super::focus::QUEUE_AGE;
use super::frame::*;

const CAPACITY: usize = 64;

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
    entering_motion: Point,
}

impl FocusQueues {
    pub(super) fn clear_outbox(&mut self) {
        self.outbox.clear();
    }

    pub(super) fn clear_actions(&mut self) {
        self.actions.clear();
    }

    pub(super) fn clear_all(&mut self) {
        self.outbox.clear();
        self.actions.clear();
        self.entering_motion = (0, 0);
    }

    pub(super) fn buffer_entering_motion(&mut self, dx: i32, dy: i32) {
        self.entering_motion.0 = self.entering_motion.0.saturating_add(dx).clamp(-4096, 4096);
        self.entering_motion.1 = self.entering_motion.1.saturating_add(dy).clamp(-4096, 4096);
    }

    pub(super) fn take_entering_motion(&mut self) -> Point {
        std::mem::take(&mut self.entering_motion)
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
        if let Some((_, last)) = self.actions.back_mut() {
            if event[0] == MOVE && last[0] == MOVE {
                *last = event;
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
        if words[0] == MOVE {
            if let Some((_, last)) = self.outbox.back_mut() {
                let old = last.words();
                if old[0] == MOVE {
                    let mut combined = words;
                    combined[2] += old[2];
                    combined[3] += old[3];
                    if let Ok(frame) = Frame::try_from(combined) {
                        *last = frame;
                        return true;
                    }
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
