// Cross-desktop trackpad, focus handoff and input source shortcut regressions.
use network_core::input_sharing::{
    DesktopOs, Edge, FocusMode, Frame, InputFocus, Layout, Rect, ShortcutMode,
};
use std::time::{Duration, Instant};

/// Start the Mac on the right of the Windows display, as a responder.
fn mac() -> InputFocus {
    let mut f = InputFocus::new(
        Layout::new(
            vec![Rect::new(0, 0, 1000, 600).unwrap()],
            0,
            Edge::Left,
            0,
            u16::MAX,
        )
        .unwrap(),
    );
    f.activate(false);
    f
}

/// Deliver a peer frame in order.
fn deliver(f: &mut InputFocus, t: Instant, words: [i32; 5]) {
    assert!(f.receive(t, Frame::try_from(words).unwrap()));
}

/// Local Mac drag while Windows owns the keyboard should stay local.
#[test]
fn receiver_drag() {
    let mut f = mac();
    let now = Instant::now();
    deliver(&mut f, now, [4, 1, 0, 32768, 0]);
    f.action(now);
    f.outgoing(now);
    let t = now + Duration::from_millis(250);
    f.local(t, [8, 1, 1, 0, 0]);
    f.local(t, [7, 0, 300, -5, 0]);
    assert_eq!(f.mode(), FocusMode::Receiving);
}

/// A sequence of small intentional movements can push past an exposed edge.
#[test]
fn slow_movement() {
    let mut f = mac();
    let now = Instant::now();
    for i in 0..20 {
        f.local(now + Duration::from_millis(i * 8), [7, 0, 300, -1, 0]);
    }
    assert_eq!(f.mode(), FocusMode::Entering);
}

/// Physical button-up arriving after a focus reversal must clear local state.
#[test]
fn in_flight_button() {
    let mut f = mac();
    let now = Instant::now();
    f.local(now, [7, 0, 300, -6, 0]);
    f.outgoing(now);
    deliver(&mut f, now, [5, 1, 0, 0, 0]);
    let t = now + Duration::from_millis(250);
    assert!(f.local(t, [8, 1, 1, 0, 0]));
    f.outgoing(t);
    deliver(&mut f, t, [6, 1, 0, 0, 0]);
    deliver(&mut f, t, [4, 2, 0, 32768, 0]);
    f.action(t);
    f.outgoing(t);
    f.local(t, [8, 1, 0, 0, 0]);
    let next = t + Duration::from_millis(250);
    f.local(next, [7, 0, 300, -6, 0]);
    assert_eq!(f.mode(), FocusMode::Entering);
}

/// A two-finger scroll in the focus handshake should not reach a parked local cursor.
#[test]
fn wheel_during_enter() {
    let mut f = mac();
    let now = Instant::now();
    f.local(now, [7, 0, 300, -6, 0]);
    f.outgoing(now);
    assert_eq!(f.mode(), FocusMode::Entering);
    assert!(
        f.local(now, [9, 0, 12, 0, 0]),
        "scroll passed through locally"
    );
}

/// One local drag with the same geometry prior to a handoff stays put.
#[test]
fn standby_drag_control() {
    let mut f = mac();
    let now = Instant::now();
    f.local(now, [8, 1, 1, 0, 0]);
    f.local(now, [7, 0, 300, -5, 0]);
    assert_eq!(f.mode(), FocusMode::Standby);
}

/// A single large movement onto and through the edge should not require another sample.
#[test]
fn coalesced_return() {
    let mut f = mac();
    let now = Instant::now();
    deliver(&mut f, now, [4, 1, 0, 32768, 0]);
    f.action(now);
    f.outgoing(now);
    let t = now + Duration::from_millis(250);
    deliver(&mut f, t, [7, 1, -30, 0, 0]);
    assert_eq!(f.mode(), FocusMode::Entering);
}

#[test]
fn rapid_reverse_hands_off_once_on_all_edges() {
    let now = Instant::now();
    for (edge, dx, dy) in [(0, -8, 0), (1, 8, 0), (2, 0, -8), (3, 0, 8)] {
        let mut f = mac();
        deliver(&mut f, now, [4, 1, edge, 32768, 0]);
        f.action(now);
        f.outgoing(now);
        let t = now + Duration::from_millis(8);
        deliver(&mut f, t, [7, 1, dx, dy, 0]);
        assert_eq!(f.mode(), FocusMode::Entering);
        assert_eq!(f.outgoing(t).unwrap().words()[..2], [6, 1]);
        assert_eq!(f.outgoing(t).unwrap().words()[..3], [4, 2, edge ^ 1]);
        deliver(&mut f, t, [7, 1, dx, dy, 0]);
        assert!(f.outgoing(t).is_none());
        assert_eq!(f.action(t).unwrap()[0], 6);
        assert!(f.action(t).is_none());
    }
}

#[test]
fn immediate_physical_return_ignores_edge_noise_and_tangential_motion() {
    let now = Instant::now();
    let mut f = mac();
    deliver(&mut f, now, [4, 1, 0, 32768, 0]);
    f.action(now);
    f.outgoing(now);
    for i in 1..=4 {
        f.local(now, [7, 0, 300, -1, i * 9]);
        assert_eq!(f.mode(), FocusMode::Receiving);
    }
    f.local(now, [7, 0, 300, -1, 0]);
    assert_eq!(f.mode(), FocusMode::Receiving);
    f.local(now, [7, 0, 300, -6, 1]);
    assert_eq!(f.mode(), FocusMode::Entering);
}

#[test]
fn gradual_reverse_crosses_without_waiting_but_not_during_drag() {
    let now = Instant::now();
    let mut f = mac();
    deliver(&mut f, now, [4, 1, 0, 32768, 0]);
    f.action(now);
    f.outgoing(now);
    deliver(&mut f, now, [8, 1, 1, 1, 0]);
    deliver(&mut f, now, [7, 1, -20, 0, 0]);
    assert_eq!(f.mode(), FocusMode::Receiving);
    deliver(&mut f, now, [8, 1, 1, 0, 0]);
    for i in 1..=4 {
        deliver(&mut f, now + Duration::from_millis(i * 8), [7, 1, -1, 0, 0]);
        if i == 1 {
            assert_eq!(f.mode(), FocusMode::Receiving);
        }
    }
    assert_eq!(f.mode(), FocusMode::Entering);
}

/// Establish an acknowledged controller at the left edge.
fn remote(now: Instant, local: DesktopOs, other: DesktopOs) -> InputFocus {
    let mut f = mac();
    f.use_shortcuts(local, ShortcutMode::Physical);
    f.peer_platform(other);
    f.local(now, [7, 0, 300, -6, 0]);
    f.outgoing(now);
    deliver(&mut f, now, [5, 1, 0, 0, 0]);
    f
}

/// Two-axis momentum bursts must stay bounded without losing the click after them.
#[test]
fn scroll_burst_before_click() {
    let t = Instant::now();
    let mut src = remote(t, DesktopOs::Mac, DesktopOs::Windows);
    for _ in 0..256 {
        assert!(src.local(t, [9, 2, -3, 0, 0]));
    }
    assert!(src.local(t, [8, 1, 1, 0, 0]));
    assert_eq!(src.outgoing(t).unwrap().words(), [9, 1, 512, -768, 0]);
    assert_eq!(src.outgoing(t).unwrap().words(), [8, 1, 1, 1, 0]);
    assert_eq!(src.mode(), FocusMode::Remote);
}

/// The desktop action queue must also tolerate bursts after network batching.
#[test]
fn scroll_burst_at_receiver() {
    let t = Instant::now();
    let mut dst = mac();
    deliver(&mut dst, t, [4, 1, 0, 32768, 0]);
    dst.action(t);
    for _ in 0..256 {
        deliver(&mut dst, t, [9, 1, -3, 2, 0]);
    }
    deliver(&mut dst, t, [8, 1, 1, 1, 0]);
    assert_eq!(dst.action(t), Some([9, -768, 512, 0, 0]));
    assert_eq!(dst.action(t), Some([8, 1, 1, 0, 0]));
    assert_eq!(dst.mode(), FocusMode::Receiving);
}

/// Both standalone Windows Shift keys should request the default Mac input shortcut.
#[test]
fn windows_shift_tap() {
    let t = Instant::now();
    let mut src = remote(t, DesktopOs::Windows, DesktopOs::Mac);
    for shift in [0xe1, 0xe5] {
        assert!(src.local(t, [10, shift, 1, 0, 0]));
        assert!(src.local(t + Duration::from_millis(100), [10, shift, 0, 0, 0]));
        for (key, down) in [
            (shift, 1),
            (shift, 0),
            (0xe0, 1),
            (0x2c, 1),
            (0x2c, 0),
            (0xe0, 0),
        ] {
            assert_eq!(
                src.outgoing(t + Duration::from_millis(100))
                    .unwrap()
                    .words(),
                [10, 1, key, down, 0]
            );
        }
        assert!(src.outgoing(t).is_none());
    }
}

/// A chord, click, wheel gesture, or long hold must never switch input sources.
#[test]
fn shift_chords_stay_physical() {
    for event in [
        [10, 4, 1, 0, 0],
        [8, 1, 1, 0, 0],
        [9, 0, 4, 0, 0],
        [10, 0xe5, 1, 0, 0],
    ] {
        let t = Instant::now();
        let mut src = remote(t, DesktopOs::Windows, DesktopOs::Mac);
        for input in [[10, 0xe1, 1, 0, 0], event, [10, 0xe1, 0, 0, 0]] {
            assert!(src.local(t, input));
            assert_eq!(
                src.outgoing(t).unwrap().words(),
                [input[0], 1, input[1], input[2], 0]
            );
        }
        assert!(src.outgoing(t).is_none());
    }
    for (a, b, ms) in [
        (DesktopOs::Mac, DesktopOs::Windows, 50),
        (DesktopOs::Windows, DesktopOs::Mac, 800),
    ] {
        let t = Instant::now();
        let mut src = remote(t, a, b);
        src.local(t, [10, 0xe1, 1, 0, 0]);
        src.outgoing(t);
        let later = t + Duration::from_millis(ms);
        src.local(later, [10, 0xe1, 0, 0, 0]);
        src.outgoing(later);
        assert!(src.outgoing(later).is_none());
    }
}

/// A stale acknowledgement cannot replay a two-finger gesture on another desktop.
#[test]
fn cancelled_scroll_never_reappears() {
    let now = Instant::now();
    let mut f = mac();
    f.local(now, [7, 0, 300, -5, 0]);
    f.outgoing(now);
    assert!(f.local(now, [9, 1, -2, 0, 0]));
    assert!(f.local(now, [9, 0, 0, 0, 0]));
    let late = now + Duration::from_millis(160);
    f.tick(late);
    assert_eq!(f.outgoing(late).unwrap().words()[0], 6);
    deliver(&mut f, late, [5, 1, 0, 0, 0]);
    let next = late + Duration::from_millis(200);
    f.local(next, [7, 0, 300, -5, 0]);
    assert_eq!(f.outgoing(next).unwrap().words()[0], 4);
    deliver(&mut f, next, [5, 2, 0, 0, 0]);
    assert!(f.outgoing(next).is_none());
}

/// Match real platform roles and deliver both axes through the handshake.
#[test]
fn mac_scroll_reaches_windows_after_ack() {
    let mut src = mac();
    let mut dst = mac();
    dst.use_shortcuts(DesktopOs::Windows, ShortcutMode::Physical);
    dst.peer_platform(DesktopOs::Mac);
    dst.activate(true);
    src.peer_platform(DesktopOs::Windows);
    let t = Instant::now();
    src.local(t, [7, 0, 300, -8, 0]);
    assert!(dst.receive(t, src.outgoing(t).unwrap()));
    dst.action(t);
    for _ in 0..128 {
        assert!(src.local(t, [9, 1, -2, 0, 0]));
    }
    assert!(src.outgoing(t).is_none());
    assert!(src.receive(t, dst.outgoing(t).unwrap()));
    assert!(dst.receive(t, src.outgoing(t).unwrap()));
    assert_eq!(dst.action(t), Some([9, 128, -256, 0, 0]));
    assert_eq!(dst.mode(), FocusMode::Receiving);
    assert_eq!(src.mode(), FocusMode::Remote);
}

/// Never merge wheel motion across a key, button or per-frame limit.
#[test]
fn wheel_deltas_respect_wire_limits_and_order() {
    let now = Instant::now();
    let mut src = remote(now, DesktopOs::Mac, DesktopOs::Windows);
    for event in [
        [9, 4096, 0, 0, 0],
        [9, 1, 0, 0, 0],
        [10, 4, 1, 0, 0],
        [9, 0, -3, 0, 0],
    ] {
        assert!(src.local(now, event));
    }
    for frame in [
        [9, 1, 4096, 0, 0],
        [9, 1, 1, 0, 0],
        [10, 1, 4, 1, 0],
        [9, 1, 0, -3, 0],
    ] {
        assert_eq!(src.outgoing(now).unwrap().words(), frame);
    }
}

/// Exercise the handshake, outbound and injection queues with interleaved
/// trackpad jitter and two-axis scroll, preserving totals and click order.
#[test]
fn mixed_samples_survive_bursts() {
    let t = Instant::now();
    let mut src = mac();
    let mut dst = mac();
    dst.activate(true);
    src.local(t, [7, 0, 300, -1, 0]);
    assert!(dst.receive(t, src.outgoing(t).unwrap()));
    let origin = dst.action(t).unwrap();
    let ack = dst.outgoing(t).unwrap();
    for batch in 0..2 {
        for _ in 0..128 {
            assert!(src.local(t, [7, 0, 0, -1, 0]));
            assert!(src.local(t, [9, 2, -3, 0, 0]));
        }
        if batch == 0 {
            assert_eq!(src.mode(), FocusMode::Entering);
            assert!(src.outgoing(t).is_none());
            assert!(src.receive(t, ack));
        }
        assert!(src.local(t, [8, 1, 1 - batch, 0, 0]));
        assert_eq!(src.mode(), FocusMode::Remote);
        while let Some(frame) = src.outgoing(t) {
            assert!(dst.receive(t, frame));
        }
    }
    let mut pos = origin[1];
    for down in [1, 0] {
        let mut scroll = (0, 0);
        loop {
            match dst.action(t).unwrap() {
                [7, x, _, ..] => pos = x,
                [9, x, y, ..] => {
                    scroll.0 += x;
                    scroll.1 += y;
                }
                [8, 1, value, ..] => {
                    assert_eq!(value, down);
                    break;
                }
                _ => panic!("unexpected action"),
            }
        }
        assert_eq!(scroll, (256, -384));
        assert_eq!(pos, origin[1] - (2 - down) * 128);
    }
    assert!(dst.action(t).is_none());
    assert_eq!(dst.mode(), FocusMode::Receiving);
}

/// A network burst can also reach the receiver without sender-side batching.
#[test]
fn mixed_samples_at_receiver() {
    let t = Instant::now();
    let mut dst = mac();
    deliver(&mut dst, t, [4, 1, 0, 32768, 0]);
    dst.action(t);
    for _ in 0..256 {
        deliver(&mut dst, t, [7, 1, 1, 0, 0]);
        deliver(&mut dst, t, [9, 1, 1, -1, 0]);
    }
    let mut x = 0;
    let mut vertical = 0;
    while let Some(event) = dst.action(t) {
        match event[0] {
            7 => x = event[1],
            9 => vertical += event[2],
            _ => panic!("unexpected action"),
        }
    }
    assert_eq!((x, vertical), (259, -256));
    assert_eq!(dst.mode(), FocusMode::Receiving);
}

/// A physical trackpad movement must rebase the next injected button even
/// when the controller has not moved its own mouse since entering.
#[test]
fn local_pointer_rebases_click() {
    let t = Instant::now();
    let mut dst = mac();
    deliver(&mut dst, t, [4, 1, 0, 32768, 0]);
    dst.action(t);
    dst.local(t, [7, 700, 400, 40, 0]);
    assert!(dst.action(t).is_none());
    deliver(&mut dst, t, [8, 1, 1, 1, 0]);
    assert_eq!(dst.action(t), Some([7, 700, 400, 0, 0]));
    assert_eq!(dst.action(t), Some([8, 1, 1, 0, 0]));
    deliver(&mut dst, t, [8, 1, 1, 0, 0]);
    assert_eq!(dst.action(t), Some([8, 1, 0, 0, 0]));
}

/// The suppressed Space release must still complete a manual focus switch.
#[test]
fn toggle_on_last_release() {
    for order in [[0xe0, 0xe2, 0x2c], [0xe2, 0x2c, 0xe0], [0x2c, 0xe0, 0xe2]] {
        let t = Instant::now();
        let mut src = mac();
        for usage in [0xe0, 0xe2, 0x2c] {
            assert_eq!(src.local(t, [10, usage, 1, 0, 0]), usage == 0x2c);
        }
        for usage in order {
            assert_eq!(src.mode(), FocusMode::Standby);
            assert_eq!(src.local(t, [10, usage, 0, 0, 0]), usage == 0x2c);
        }
        assert_eq!(src.mode(), FocusMode::Entering);
        assert_eq!(src.outgoing(t).unwrap().words()[0], 4);
        assert!(src.outgoing(t).is_none());
    }
}

/// Both Windows Control keys must reach Mac arrows unchanged, then release.
#[test]
fn windows_desktop_switch_chord() {
    let t = Instant::now();
    let mut src = remote(t, DesktopOs::Windows, DesktopOs::Mac);
    for ctrl in [0xe0, 0xe4] {
        for arrow in [0x50, 0x4f] {
            for (code, down) in [(ctrl, 1), (arrow, 1), (arrow, 0), (ctrl, 0)] {
                assert!(src.local(t, [10, code, down, 0, 0]));
                assert_eq!(src.outgoing(t).unwrap().words(), [10, 1, code, down, 0]);
            }
            assert!(src.outgoing(t).is_none());
        }
    }
}
