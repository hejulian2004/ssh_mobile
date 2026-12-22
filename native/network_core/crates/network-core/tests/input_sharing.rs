use network_core::input_sharing::{DesktopOs, Edge, Frame, Layout, Rect, ShortcutMode};

#[test]
fn accepts_only_bounded_typed_frames() {
    for words in [
        [1, 0, 1, 0, 0],
        [1, 0, 2, 0, 0],
        [2, 0, 1, 0, 0],
        [2, 0, 2, 0, 0],
        [3, 0, 0, 0, 0],
        [4, 1, 2, 32768, 0],
        [5, 1, 0, 0, 0],
        [6, 1, 0, 0, 0],
        [6, 1, 49153, 0, 0],
        [7, 1, -400, 300, 0],
        [8, 1, 3, 1, 0],
        [9, 1, -4, 0, 0],
        [10, 1, 0xe0, 1, 0],
        [11, 0, 0, 0, 0],
    ] {
        let frame = Frame::try_from(words).unwrap();
        assert_eq!(Frame::decode(&frame.encode()).unwrap(), frame);
    }
    for words in [
        [0, 0, 0, 0, 0],
        [1, 0, 0, 0, 0],
        [1, 0, 3, 0, 0],
        [1, 1, 0, 0, 0],
        [2, 0, 1, 1, 0],
        [3, 0, 0, 0, 1],
        [4, 0, 2, 32768, 0],
        [4, 1, 4, 0, 0],
        [4, 1, 1, 65536, 0],
        [5, -1, 0, 0, 0],
        [6, 1, 0, 0, 1],
        [6, 1, 65537, 0, 0],
        [6, 1, 0, 1, 0],
        [7, 1, i32::MIN, 0, 0],
        [8, 1, 0, 0, 0],
        [9, 1, 0, 8000, 0],
        [10, 1, 0xf0, 1, 0],
        [10, 1, 4, 2, 0],
    ] {
        assert!(Frame::try_from(words).is_err());
    }
    assert!(Frame::decode(&[0; 19]).is_err());
}

#[test]
fn exposed_edge_preserves_local_screen_arrangement_and_maps_between_sizes() {
    let layout = Layout::new(
        vec![
            Rect::new(-800, 0, 800, 600).unwrap(),
            Rect::new(0, 200, 400, 200).unwrap(),
        ],
        0,
        Edge::Right,
        0,
        u16::MAX,
    )
    .unwrap();
    assert_eq!(layout.crossing(Edge::Right, (-1, 300), (20, 0)), None);
    assert_eq!(layout.crossing(Edge::Right, (-1, 100), (-20, 0)), None);
    assert_eq!(layout.crossing(Edge::Right, (-1, 0), (20, 0)), None);
    assert_eq!(layout.crossing(Edge::Right, (-40, 100), (20, 0)), None);
    let fraction = layout.crossing(Edge::Right, (-1, 150), (20, 0)).unwrap();
    // Fractional/exclusive edge coordinates within 1px of the outer edge also cross.
    assert!(layout.crossing(Edge::Right, (0, 150), (20, 0)).is_some());
    assert!(layout.crossing(Edge::Right, (-2, 150), (20, 0)).is_some());
    let wide = Layout::new(
        vec![Rect::new(0, 0, 1800, 1000).unwrap()],
        0,
        Edge::Left,
        0,
        u16::MAX,
    )
    .unwrap();
    let (x, y) = wide.entry(Edge::Left, fraction).unwrap();
    assert!(x > 0 && x < 32);
    assert!((y - 250).abs() < 4);
    assert_eq!(layout.move_pointer((-1, 300), (10, 0)), (9, 300));
    assert_eq!(layout.move_pointer((-1, 100), (10, 0)), (-1, 100));
}

#[test]
fn rejects_invalid_or_fully_blocked_layouts() {
    assert!(Rect::new(i32::MAX, 0, 2, 10).is_none());
    assert!(Rect::new(0, 0, 0, 10).is_none());
    let screen = Rect::new(0, 0, 100, 100).unwrap();
    assert!(Layout::new(vec![screen], 1, Edge::Right, 0, u16::MAX).is_none());
    assert!(Layout::new(vec![screen], 0, Edge::Right, 50, 50).is_none());
    let left = Rect::new(-100, 0, 100, 100).unwrap();
    let layout = Layout::new(vec![screen, left], 0, Edge::Left, 0, u16::MAX).unwrap();
    assert_eq!(layout.entry(Edge::Left, 32768), None);
    // Fallback entry stays on the selected display (x in 0..100), never jumping to `left`.
    let (fx, fy) = layout.entry_or_fallback(Edge::Left, 32768);
    assert_eq!(fx, 3);
    assert!((48..=52).contains(&fy));
    // Partial overhang on a multi-monitor receiver must still map proportionally
    // instead of snapping upper crossings down to the exposed bottom-left overhang.
    let tall = Rect::new(0, 0, 2560, 1440).unwrap();
    let shorter_left = Rect::new(-1920, 0, 1920, 1080).unwrap();
    let multi = Layout::new(vec![tall, shorter_left], 0, Edge::Left, 0, u16::MAX).unwrap();
    let (tx, ty) = multi.entry_or_fallback(Edge::Left, u16::MAX / 4);
    assert_eq!(tx, 3);
    assert!((ty - 360).abs() <= 4, "expected ~360, got {ty}");
}

use network_core::input_sharing::{
    allows_input_address, allows_input_endpoint, AllowedPrefix, FocusMode, InputFocus, LocalNetwork,
};
use std::net::IpAddr;
use std::time::{Duration, Instant};

fn focus(controller: bool) -> InputFocus {
    let display = Rect::new(0, 0, 1000, 600).unwrap();
    let layout = Layout::new(vec![display], 0, Edge::Right, 0, u16::MAX).unwrap();
    let mut state = InputFocus::new(layout);
    state.activate(controller);
    state
}

#[test]
fn switches_only_after_current_ack_and_releases_on_return() {
    let now = Instant::now();
    let mut source = focus(true);
    let mut target = focus(false);
    assert!(!source.local(now, [10, 4, 1, 0, 0]));
    assert!(!source.local(now, [7, 999, 300, 9, 0]));
    assert_eq!(source.mode(), FocusMode::Local);
    assert!(!source.local(now, [10, 4, 0, 0, 0]));
    assert!(!source.local(now, [7, 999, 300, 9, 0]));
    assert_eq!(source.mode(), FocusMode::Entering);
    assert!(source.local(now, [7, 999, 340, 12, 8]));
    // The parked desktop must not consume a scroll while waiting for ENTERED.
    assert!(source.local(now, [9, 0, 1, 0, 0]));
    assert!(target.receive(now, source.outgoing(now).unwrap()));
    assert!(source.receive(now, target.outgoing(now).unwrap()));
    assert_eq!(source.mode(), FocusMode::Remote);
    assert_eq!(source.outgoing(now).unwrap().words(), [7, 1, 12, 8, 0]);
    assert_eq!(source.outgoing(now).unwrap().words(), [9, 1, 0, 1, 0]);
    assert_eq!(target.action(now).unwrap()[0], 7);
    assert!(source.local(now, [10, 0xe0, 1, 0, 0]));
    assert!(target.receive(now, source.outgoing(now).unwrap()));
    assert_eq!(target.action(now).unwrap(), [10, 0xe0, 1, 0, 0]);
    assert!(source.receive(now, Frame::try_from([6, 1, 0, 0, 0]).unwrap()));
    target.reset();
    assert_eq!(target.action(now).unwrap()[0], 6);
    assert_eq!(source.mode(), FocusMode::Local);
    assert!(!source.local(now, [10, 0xe0, 0, 0, 0]));
}

#[test]
fn leave_carries_return_edge_position_back_to_controller() {
    let now = Instant::now();
    let mut source = focus(true); // Right edge, 1000x600
    let mut target = InputFocus::new(
        Layout::new(
            vec![Rect::new(0, 0, 1000, 600).unwrap()],
            0,
            Edge::Left,
            0,
            u16::MAX,
        )
        .unwrap(),
    );
    target.activate(false);
    // Enter target near the top edge (y = 100).
    assert!(!source.local(now, [7, 999, 100, 10, 0]));
    assert!(target.receive(now, source.outgoing(now).unwrap()));
    assert!(source.receive(now, target.outgoing(now).unwrap()));
    assert_eq!(source.mode(), FocusMode::Remote);
    assert!(target.action(now).is_some());
    // Move near the bottom of target (x = 0, y ~= 500) and cross back left after RECROSS_DELAY.
    let later = now + Duration::from_millis(250);
    assert!(source.local(later, [7, 0, 0, -10, 400]));
    assert!(target.receive(later, source.outgoing(later).unwrap()));
    assert!(target.action(later).is_some());
    assert!(source.local(later, [7, 0, 0, -20, 0]));
    assert!(target.receive(later, source.outgoing(later).unwrap()));
    assert_eq!(target.mode(), FocusMode::Entering);
    // Target sends LEAVE(1) then ENTER(2, Right, fraction) to hand off seamlessly.
    assert!(source.receive(later, target.outgoing(later).unwrap()));
    assert!(source.receive(later, target.outgoing(later).unwrap()));
    assert_eq!(source.mode(), FocusMode::Receiving);
    assert!(target.receive(later, source.outgoing(later).unwrap()));
    assert_eq!(target.mode(), FocusMode::Remote);
    let restore = source.action(later).unwrap();
    assert_eq!(restore[0], 7);
    assert!(
        (restore[2] - 500).abs() <= 4,
        "expected return near y=500, got y={}",
        restore[2]
    );
}

#[test]
fn responder_returning_from_initiator_hands_off_keyboard_focus_back_to_responder() {
    let now = Instant::now();
    let mut win = focus(true); // Initiator (Windows), Edge::Right
    let mut mac = InputFocus::new(
        Layout::new(
            vec![Rect::new(0, 0, 1000, 600).unwrap()],
            0,
            Edge::Left,
            0,
            u16::MAX,
        )
        .unwrap(),
    );
    mac.activate(false); // Responder (Mac), starts Standby
                         // 1. Mac trackpad crosses Left edge -> controls Windows.
    assert!(!mac.local(now, [7, 0, 200, -10, 0]));
    assert!(win.receive(now, mac.outgoing(now).unwrap()));
    assert!(mac.receive(now, win.outgoing(now).unwrap()));
    assert_eq!(mac.mode(), FocusMode::Remote);
    assert_eq!(win.mode(), FocusMode::Receiving);
    assert!(win.action(now).is_some());
    // 2. Mac trackpad moves Windows cursor to y ~= 450 at Right edge and crosses back to Mac.
    let later = now + Duration::from_millis(250);
    assert!(mac.local(later, [7, 0, 0, 10, 250]));
    assert!(win.receive(later, mac.outgoing(later).unwrap()));
    assert!(win.action(later).is_some());
    assert!(mac.local(later, [7, 0, 0, 20, 0]));
    assert!(win.receive(later, mac.outgoing(later).unwrap()));
    assert_eq!(win.mode(), FocusMode::Entering);
    // Drain LEAVE(1) and ENTER(2) from Windows -> Mac.
    assert!(mac.receive(later, win.outgoing(later).unwrap()));
    assert!(mac.receive(later, win.outgoing(later).unwrap()));
    assert_eq!(mac.mode(), FocusMode::Receiving);
    // Mac replies ENTERED(2) -> Windows enters Remote (cursor hides, keyboard routes to Mac).
    assert!(win.receive(later, mac.outgoing(later).unwrap()));
    assert_eq!(win.mode(), FocusMode::Remote);
    let entry = mac.action(later).unwrap();
    assert_eq!(entry[0], 7);
    assert!((entry[2] - 450).abs() <= 4);
    // 3. Mac trackpad taps an input box, then Windows physical keyboard types -> arrives on Mac.
    assert!(!mac.local(later, [8, 1, 1, 0, 0]));
    assert!(!mac.local(later, [8, 1, 0, 0, 0]));
    assert_eq!(mac.mode(), FocusMode::Receiving);
    assert!(win.local(later, [10, 4, 1, 0, 0]));
    assert!(mac.receive(later, win.outgoing(later).unwrap()));
    assert_eq!(mac.action(later).unwrap(), [10, 4, 1, 0, 0]);
}

#[test]
fn timed_out_focus_ack_cannot_capture_input_and_stale_queue_is_discarded() {
    let now = Instant::now();
    let mut source = focus(true);
    source.local(now, [7, 999, 300, 9, 0]);
    assert_eq!(source.outgoing(now).unwrap().words()[0], 4);
    let later = now + Duration::from_millis(151);
    source.tick(later);
    assert_eq!(source.mode(), FocusMode::Local);
    assert!(source.receive(later, Frame::try_from([5, 1, 0, 0, 0]).unwrap()));
    assert_eq!(source.mode(), FocusMode::Local);
    assert_eq!(source.outgoing(later).unwrap().words()[0], 6);
    let mut target = focus(false);
    assert!(target.receive(now, Frame::try_from([4, 1, 0, 32768, 0]).unwrap()));
    assert!(target.receive(now, Frame::try_from([8, 1, 1, 1, 0]).unwrap()));
    assert!(target.action(later).is_none());
    assert_eq!(target.mode(), FocusMode::Failed);
}

#[test]
fn receiver_local_input_keeps_focus_and_hotkey_releases_cleanly() {
    let now = Instant::now();
    let mut target = focus(false);
    assert!(target.receive(now, Frame::try_from([4, 1, 0, 32768, 0]).unwrap()));
    assert!(target.receive(now, Frame::try_from([10, 1, 4, 1, 0]).unwrap()));
    assert_eq!(target.action(now).unwrap()[0], 7);
    assert_eq!(target.action(now).unwrap()[0], 10);
    // Local click, scroll, and trackpad motion (e.g., 3-finger swipe) keep focus on receiver.
    assert!(!target.local(now, [8, 1, 1, 0, 0]));
    assert!(!target.local(now, [9, 0, 24, 0, 0]));
    assert!(!target.local(now, [7, 500, 300, 12, -4]));
    assert_eq!(target.mode(), FocusMode::Receiving);
    // Remote moves continue smoothly from where the local trackpad left the cursor.
    assert!(target.receive(now, Frame::try_from([7, 1, 10, 5, 0]).unwrap()));
    assert_eq!(target.action(now).unwrap(), [7, 510, 305, 0, 0]);
    // Ctrl+Alt+Space on receiver returns cleanly to Standby and emits LEAVE.
    assert!(!target.local(now, [10, 0xe0, 1, 0, 0]));
    assert!(!target.local(now, [10, 0xe2, 1, 0, 0]));
    assert!(target.local(now, [10, 0x2c, 1, 0, 0]));
    assert_eq!(target.mode(), FocusMode::Standby);
    assert_eq!(target.action(now).unwrap()[0], 6);
    assert!(target.action(now).is_none());
    // Session stays alive so a new generation ENTER can resume seamlessly.
    assert!(target.receive(
        now + Duration::from_millis(250),
        Frame::try_from([4, 2, 0, 32768, 0]).unwrap(),
    ));
    assert_eq!(target.mode(), FocusMode::Receiving);
    // Ctrl+Alt+Esc on receiver stops the session immediately.
    assert!(!target.local(now, [10, 0xe0, 1, 0, 0]));
    assert!(!target.local(now, [10, 0xe2, 1, 0, 0]));
    assert!(target.local(now, [10, 0x29, 1, 0, 0]));
    assert_eq!(target.mode(), FocusMode::Failed);
}

#[test]
fn bidirectional_control_and_direct_handoff_work_both_ways() {
    let now = Instant::now();
    let mut win = focus(true); // Edge::Right
    let mac_layout = Layout::new(
        vec![Rect::new(0, 0, 1000, 600).unwrap()],
        0,
        Edge::Left,
        0,
        u16::MAX,
    )
    .unwrap();
    let mut mac = InputFocus::new(mac_layout);
    mac.activate(false); // Starts in Standby

    // 1. Standby side (Mac) crosses its Left edge to control Windows directly.
    assert!(!mac.local(now, [7, 0, 300, -8, 0]));
    assert_eq!(mac.mode(), FocusMode::Entering);
    let enter1 = mac.outgoing(now).unwrap();
    assert_eq!(enter1.words()[0], 4);
    assert_eq!(enter1.words()[1], 1);
    assert_eq!(enter1.words()[2], Edge::Right as i32);
    assert!(win.receive(now, enter1));
    assert_eq!(win.mode(), FocusMode::Receiving);
    let entered1 = win.outgoing(now).unwrap();
    assert!(mac.receive(now, entered1));
    assert_eq!(mac.mode(), FocusMode::Remote);

    // 2. While Windows is Receiving (gen=1), Windows crosses its Right edge directly -> handoff!
    let later = now + Duration::from_millis(250);
    // Simulate an in-flight MOVE(gen=1) from Mac that arrives during handoff.
    assert!(mac.local(later, [7, 10, 10, 4, 2]));
    let stale_move = mac.outgoing(later).unwrap();
    assert!(!win.local(later, [7, 999, 300, 8, 0]));
    assert_eq!(win.mode(), FocusMode::Entering);
    let leave1 = win.outgoing(later).unwrap();
    let enter2 = win.outgoing(later).unwrap();
    assert_eq!(leave1.words()[0], 6);
    assert_eq!(leave1.words()[1], 1);
    assert_eq!(enter2.words()[0], 4);
    assert_eq!(enter2.words()[1], 2);
    // Stale MOVE(gen=1) arriving at Windows while Entering(gen=2) is safely ignored.
    assert!(win.receive(later, stale_move));
    assert_eq!(win.mode(), FocusMode::Entering);

    // Mac receives LEAVE(1) -> Standby, then ENTER(2) -> Receiving(2).
    assert!(mac.receive(later, leave1));
    assert_eq!(mac.mode(), FocusMode::Standby);
    assert!(mac.receive(later, enter2));
    assert_eq!(mac.mode(), FocusMode::Receiving);
    let entered2 = mac.outgoing(later).unwrap();
    assert!(win.receive(later, entered2));
    assert_eq!(win.mode(), FocusMode::Remote);
}

#[test]
fn bidirectional_simultaneous_enter_glare_resolves_for_initiator() {
    let now = Instant::now();
    let mut win = focus(true);
    let mac_layout = Layout::new(
        vec![Rect::new(0, 0, 1000, 600).unwrap()],
        0,
        Edge::Left,
        0,
        u16::MAX,
    )
    .unwrap();
    let mut mac = InputFocus::new(mac_layout);
    mac.activate(false);

    // Both cross simultaneously at gen=1.
    assert!(!win.local(now, [7, 999, 300, 8, 0]));
    assert!(!mac.local(now, [7, 0, 300, -8, 0]));
    let win_enter = win.outgoing(now).unwrap();
    let mac_enter = mac.outgoing(now).unwrap();

    // Initiator (Windows) ignores peer ENTER; non-initiator (Mac) yields to Receiving.
    assert!(win.receive(now, mac_enter));
    assert_eq!(win.mode(), FocusMode::Entering);
    assert!(mac.receive(now, win_enter));
    assert_eq!(mac.mode(), FocusMode::Receiving);
    let mac_entered = mac.outgoing(now).unwrap();
    assert!(win.receive(now, mac_entered));
    assert_eq!(win.mode(), FocusMode::Remote);
}

#[test]
fn firewall_scope_accepts_only_on_link_private_unicast() {
    let lan = LocalNetwork::new(0xc0a80115, 24).unwrap();
    assert!(lan.allows("192.168.1.94".parse().unwrap()));
    for address in [
        "192.168.1.0",
        "192.168.1.255",
        "192.168.2.1",
        "192.168.1.21",
        "127.0.0.1",
        "1.1.1.1",
        "::1",
    ] {
        assert!(!lan.allows(address.parse().unwrap()));
    }
    assert!(LocalNetwork::new(0xc0a80115, 0).is_none());
    assert!(LocalNetwork::new(0x7f000001, 8).is_none());
    assert!(LocalNetwork::new(0xe0000001, 24).is_none());
}

#[test]
fn firewall_accepts_configured_private_prefixes_and_the_pinned_endpoint() {
    let home = [LocalNetwork::new(0xc0a80115, 24).unwrap()];
    let campus = [AllowedPrefix::new(0xac10_0000, 12).unwrap()];
    let pinned: IpAddr = "10.2.2.2".parse().unwrap();
    assert!(allows_input_endpoint(
        &home,
        &campus,
        "172.16.8.8".parse().unwrap(),
        pinned,
    ));
    assert!(allows_input_endpoint(
        &home,
        &campus,
        "172.31.0.1".parse().unwrap(),
        pinned,
    ));
    assert!(!allows_input_endpoint(
        &home,
        &[],
        "172.16.8.8".parse().unwrap(),
        pinned,
    ));
    assert!(allows_input_endpoint(&home, &[], pinned, pinned));
    assert!(!allows_input_endpoint(
        &home,
        &campus,
        "10.2.2.3".parse().unwrap(),
        pinned,
    ));
    assert!(!allows_input_endpoint(
        &home,
        &campus,
        "172.15.1.1".parse().unwrap(),
        pinned,
    ));
    // Loopback, unspecified, and multicast stay rejected even when pinned;
    // valid unicast overlay endpoints (any subnet) work when pinned.
    assert!(!allows_input_endpoint(
        &home,
        &[],
        "127.0.0.1".parse().unwrap(),
        "127.0.0.1".parse().unwrap(),
    ));
    assert!(!allows_input_endpoint(
        &home,
        &[],
        "224.0.0.1".parse().unwrap(),
        "224.0.0.1".parse().unwrap(),
    ));
    assert!(allows_input_endpoint(
        &home,
        &[],
        "100.121.58.35".parse().unwrap(),
        "100.121.58.35".parse().unwrap(),
    ));
    let adapter: IpAddr = "192.168.1.21".parse().unwrap();
    assert!(!allows_input_endpoint(&home, &campus, adapter, adapter));
    assert!(allows_input_endpoint(
        &home,
        &[],
        "192.168.1.94".parse().unwrap(),
        pinned,
    ));
    assert!(!allows_input_endpoint(
        &home,
        &campus,
        "192.168.2.1".parse().unwrap(),
        pinned,
    ));
    let own_172 = [LocalNetwork::new(0xac10_0001, 16).unwrap()];
    assert!(!allows_input_endpoint(
        &own_172,
        &campus,
        "172.16.0.1".parse().unwrap(),
        "172.16.0.1".parse().unwrap(),
    ));
    assert!(allows_input_endpoint(
        &own_172,
        &campus,
        "172.17.1.1".parse().unwrap(),
        pinned,
    ));
    assert!(!allows_input_endpoint(
        &own_172,
        &[],
        "172.17.1.1".parse().unwrap(),
        pinned,
    ));
    assert!(!allows_input_endpoint(
        &[],
        &campus,
        "172.16.8.8".parse().unwrap(),
        pinned,
    ));
    assert!(AllowedPrefix::new(0, 0).is_none());
    assert!(AllowedPrefix::new(0x0a00_0000, 7).is_none());
    assert!(AllowedPrefix::new(0x0a00_0001, 8).is_none());
    assert!(AllowedPrefix::new(0x7f00_0000, 8).is_none());
    assert!(AllowedPrefix::new(0xa9fe_0000, 16).is_none());
    assert!(AllowedPrefix::new(0xe000_0000, 8).is_none());
    assert!(AllowedPrefix::new(0xc0a8_0000, 15).is_none());
}

/// Verifies inbound cross-subnet peers without a locally pinned endpoint are
/// accepted when inside configured private prefixes, while self/public/CGNAT
/// addresses remain rejected.
#[test]
fn firewall_accepts_configured_prefixes_without_pinned_endpoint() {
    let windows_subnet = [LocalNetwork::new(0x0a02_0308, 24).unwrap()];
    let campus = [AllowedPrefix::new(0x0a00_0000, 8).unwrap()];
    // Cross-subnet peer on campus 10.1.1.5 is allowed via configured 10.0.0.0/8.
    assert!(allows_input_address(
        &windows_subnet,
        &campus,
        "10.1.1.5".parse().unwrap(),
    ));
    // Without configured prefixes, cross-subnet peer is rejected.
    assert!(!allows_input_address(
        &windows_subnet,
        &[],
        "10.1.1.5".parse().unwrap(),
    ));
    // On-link peer still works even with empty configured prefixes.
    assert!(allows_input_address(
        &windows_subnet,
        &[],
        "10.2.3.99".parse().unwrap(),
    ));
    // Adapter's own address stays rejected even though 10.0.0.0/8 covers it.
    assert!(!allows_input_address(
        &windows_subnet,
        &campus,
        "10.2.3.8".parse().unwrap(),
    ));
    // Unconfigured outside-prefix addresses and empty-adapter cases fail closed;
    // any active OS adapter (including /32 P2P TUN) or configured CIDR works.
    assert!(!allows_input_address(
        &windows_subnet,
        &campus,
        "1.1.1.1".parse().unwrap(),
    ));
    assert!(!allows_input_address(
        &windows_subnet,
        &campus,
        "100.121.58.35".parse().unwrap(),
    ));
    let overlay_adapter = [LocalNetwork::new(0x6440_0102, 10).unwrap()];
    assert!(allows_input_address(
        &overlay_adapter,
        &[],
        "100.121.58.35".parse().unwrap(),
    ));
    let p2p_adapter = [LocalNetwork::new(0x6440_0102, 32).unwrap()];
    assert!(allows_input_endpoint(
        &p2p_adapter,
        &[],
        "100.121.58.35".parse().unwrap(),
        "100.121.58.35".parse().unwrap(),
    ));
    assert!(!allows_input_address(
        &[],
        &campus,
        "10.1.1.5".parse().unwrap(),
    ));
}

#[test]
fn relative_motion_is_coalesced_without_reordering_a_click() {
    let now = Instant::now();
    let mut source = focus(true);
    source.local(now, [7, 999, 300, 9, 0]);
    source.outgoing(now);
    assert!(source.receive(now, Frame::try_from([5, 1, 0, 0, 0]).unwrap()));
    assert!(source.local(now, [7, 500, 300, -7, 6]));
    assert!(source.local(now, [7, 500, 300, 2, 1]));
    assert!(source.local(now, [8, 1, 1, 0, 0]));
    assert!(source.local(now, [7, 500, 300, 11, -3]));
    assert_eq!(source.outgoing(now).unwrap().words(), [7, 1, -5, 7, 0]);
    assert_eq!(source.outgoing(now).unwrap().words(), [8, 1, 1, 1, 0]);
    assert_eq!(source.outgoing(now).unwrap().words(), [7, 1, 11, -3, 0]);
    assert!(source.outgoing(now).is_none());
}

#[test]
fn semantic_shortcuts_follow_the_other_desktop() {
    let now = Instant::now();
    let mut mac = controlling(DesktopOs::Mac, DesktopOs::Windows, ShortcutMode::Semantic);
    assert!(mac.local(now, [10, 0xe3, 1, 0, 0]));
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0xe0, 1, 0]);
    assert!(mac.local(now, [10, 0x06, 1, 0, 0]));
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0x06, 1, 0]);
    assert!(mac.local(now, [10, 0x2b, 1, 0, 0]));
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0xe0, 0, 0]);
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0xe2, 1, 0]);
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0x2b, 1, 0]);
    assert!(mac.local(now, [10, 0x2b, 0, 0, 0]));
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0x2b, 0, 0]);
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0xe2, 0, 0]);
    assert_eq!(mac.outgoing(now).unwrap().words(), [10, 1, 0xe0, 1, 0]);

    let mut windows = controlling(DesktopOs::Windows, DesktopOs::Mac, ShortcutMode::Semantic);
    assert!(windows.local(now, [10, 0xe0, 1, 0, 0]));
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0xe3, 1, 0]);
    assert!(windows.local(now, [10, 0x06, 1, 0, 0]));
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0x06, 1, 0]);
    assert!(windows.local(now, [10, 0xe0, 0, 0, 0]));
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0xe3, 0, 0]);
    assert!(windows.local(now, [10, 0xe2, 1, 0, 0]));
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0xe2, 1, 0]);
    assert!(windows.local(now, [10, 0x2b, 1, 0, 0]));
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0xe2, 0, 0]);
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0xe3, 1, 0]);
    assert_eq!(windows.outgoing(now).unwrap().words(), [10, 1, 0x2b, 1, 0]);

    let mut win_to_mac = controlling(DesktopOs::Windows, DesktopOs::Mac, ShortcutMode::Physical);
    // Win (0xe3/0xe7) -> Mac Option (0xe2/0xe6); Alt (0xe2/0xe6) -> Mac Command (0xe3/0xe7).
    assert!(win_to_mac.local(now, [10, 0xe3, 1, 0, 0]));
    assert_eq!(
        win_to_mac.outgoing(now).unwrap().words(),
        [10, 1, 0xe2, 1, 0]
    );
    assert!(win_to_mac.local(now, [10, 0xe2, 1, 0, 0]));
    assert_eq!(
        win_to_mac.outgoing(now).unwrap().words(),
        [10, 1, 0xe3, 1, 0]
    );
    assert!(win_to_mac.local(now, [10, 0xe7, 1, 0, 0]));
    assert_eq!(
        win_to_mac.outgoing(now).unwrap().words(),
        [10, 1, 0xe6, 1, 0]
    );
    assert!(win_to_mac.local(now, [10, 0xe6, 1, 0, 0]));
    assert_eq!(
        win_to_mac.outgoing(now).unwrap().words(),
        [10, 1, 0xe7, 1, 0]
    );
    // Ctrl stays untouched in physical mode.
    assert!(win_to_mac.local(now, [10, 0xe0, 1, 0, 0]));
    assert_eq!(
        win_to_mac.outgoing(now).unwrap().words(),
        [10, 1, 0xe0, 1, 0]
    );

    let mut mac_to_win = controlling(DesktopOs::Mac, DesktopOs::Windows, ShortcutMode::Physical);
    assert!(mac_to_win.local(now, [10, 0xe3, 1, 0, 0]));
    assert_eq!(
        mac_to_win.outgoing(now).unwrap().words(),
        [10, 1, 0xe2, 1, 0]
    );
    assert!(mac_to_win.local(now, [10, 0xe2, 1, 0, 0]));
    assert_eq!(
        mac_to_win.outgoing(now).unwrap().words(),
        [10, 1, 0xe3, 1, 0]
    );

    let mut same = controlling(DesktopOs::Mac, DesktopOs::Mac, ShortcutMode::Semantic);
    assert!(same.local(now, [10, 0xe3, 1, 0, 0]));
    assert_eq!(same.outgoing(now).unwrap().words(), [10, 1, 0xe3, 1, 0]);
}

fn controlling(local: DesktopOs, remote: DesktopOs, mode: ShortcutMode) -> InputFocus {
    let now = Instant::now();
    let mut source = focus(true);
    source.use_shortcuts(local, mode);
    source.peer_platform(remote);
    assert!(!source.local(now, [7, 999, 300, 9, 0]));
    assert_eq!(source.mode(), FocusMode::Entering);
    assert_eq!(source.outgoing(now).unwrap().words()[0], 4);
    assert!(source.receive(now, Frame::try_from([5, 1, 0, 0, 0]).unwrap()));
    assert_eq!(source.mode(), FocusMode::Remote);
    source
}

#[test]
fn old_input_is_discarded_when_focus_returns_to_source() {
    let now = Instant::now();
    let mut source = focus(true);
    source.local(now, [7, 999, 300, 9, 0]);
    source.outgoing(now);
    source.receive(now, Frame::try_from([5, 1, 0, 0, 0]).unwrap());
    source.local(now, [10, 4, 1, 0, 0]);
    source.receive(now, Frame::try_from([6, 1, 0, 0, 0]).unwrap());
    assert_eq!(source.mode(), FocusMode::Local);
    assert!(source.outgoing(now).is_none());
}

/// Verifies stale key/button events before session activation and latched
/// Caps Lock (0x39) do not block edge crossing.
#[test]
fn idle_input_and_capslock_do_not_block_edge_crossing() {
    let now = Instant::now();
    let display = Rect::new(0, 0, 1000, 600).unwrap();
    let layout = Layout::new(vec![display], 0, Edge::Right, 0, u16::MAX).unwrap();
    let mut source = InputFocus::new(layout);
    // Physical key/button pressed while Idle before session starts.
    assert!(!source.local(now, [10, 4, 1, 0, 0]));
    assert!(!source.local(now, [8, 1, 1, 0, 0]));
    source.activate(true);
    // Latched Caps Lock (0x39) turned on while active.
    assert!(!source.local(now, [10, 0x39, 1, 0, 0]));
    // Moving across the right edge still enters Remote control.
    assert!(!source.local(now, [7, 999, 300, 9, 0]));
    assert_eq!(source.mode(), FocusMode::Entering);
}

/// Hand off a file without forwarding the original local press.
fn drag_pair(now: Instant) -> (InputFocus, InputFocus) {
    let mut source = focus(true);
    let mut target = focus(false);
    source.local(now, [8, 1, 1, 0, 0]);
    source.local(now, [13, 0, 0, 0, 0]);
    assert!(target.receive(now, source.outgoing(now).unwrap()));
    assert!(source.receive(now, target.outgoing(now).unwrap()));
    assert_eq!(target.action(now).unwrap()[0], 7);
    (source, target)
}

/// A native drag pins receiving focus until the real button release.
#[test]
fn drag_hold_is_accepted_until_remote_release_and_pins_the_receiver() {
    let now = Instant::now();
    let (mut source, mut target) = drag_pair(now);
    assert!(target.local(now, [14, 0, 0, 0, 0]));
    assert!(target.action(now).is_none());
    for (kind, a, b) in [(7, -90, 0), (8, 1, 0), (7, -90, 0)] {
        let e = if kind == 7 {
            [7, 0, 0, a, b]
        } else {
            [8, a, b, 0, 0]
        };
        assert!(source.local(now, e));
        assert!(target.receive(now, source.outgoing(now).unwrap()));
        if kind == 8 {
            assert_eq!(target.mode(), FocusMode::Receiving);
            assert_eq!(target.action(now).unwrap()[0], 7);
            assert_eq!(target.action(now).unwrap(), [8, 1, 0, 0, 0]);
        }
    }
    assert_eq!(target.mode(), FocusMode::Entering);
}

/// A late promise cannot revive an already released click.
#[test]
fn drag_hold_is_refused_after_remote_left_release() {
    let now = Instant::now();
    let (mut source, mut target) = drag_pair(now);
    for down in [0, 1, 0] {
        assert!(source.local(now, [8, 1, down, 0, 0]));
        assert!(target.receive(now, source.outgoing(now).unwrap()));
        assert_eq!(target.local(now, [14, 0, 0, 0, 0]), down == 1);
    }
}

/// A release during the ENTER round trip must reach the receiving desktop too.
#[test]
fn drag_release_before_ack_is_not_lost() {
    let now = Instant::now();
    let (mut source, mut target) = (focus(true), focus(false));
    source.local(now, [13, 0, 0, 0, 0]);
    source.local(now, [8, 1, 0, 0, 0]);
    assert!(target.receive(now, source.outgoing(now).unwrap()));
    assert!(source.receive(now, target.outgoing(now).unwrap()));
    assert!(target.receive(now, source.outgoing(now).unwrap()));
    assert!(!target.local(now, [14, 0, 0, 0, 0]));
}

/// A returning physical mouse must release before it can cross again.
#[test]
fn drag_hold_after_return_local_keeps_physical_hold_until_release() {
    let now = Instant::now();
    let (mut source, _) = drag_pair(now);
    source.local(now, [12, 0, 0, 0, 0]);
    let later = now + Duration::from_millis(200);
    assert!(source.local(now, [14, 0, 0, 0, 0]));
    source.local(later, [7, 999, 300, 15, 0]);
    assert_eq!(source.mode(), FocusMode::Local);
    source.local(later, [8, 1, 0, 0, 0]);
    source.local(later, [7, 999, 300, 15, 0]);
    assert_eq!(source.mode(), FocusMode::Entering);
    assert!(focus(false).local(now, [14, 0, 0, 0, 0]));
}

/// Control messages are local-only and must never enable an inactive stream.
#[test]
fn drag_hold_is_refused_while_entering_remote_or_idle() {
    let now = Instant::now();
    let (mut source, mut target) = drag_pair(now);
    assert!(Frame::try_from([14, 1, 0, 0, 0]).is_err());
    assert!(!source.local(now, [14, 0, 0, 0, 0]));
    source.reset();
    assert!(!source.local(now, [14, 0, 0, 0, 0]));
    target.local(now, [13, 0, 0, 0, 0]);
    assert_eq!(target.mode(), FocusMode::Entering);
    assert!(!target.local(now, [14, 0, 0, 0, 0]));
}

/// A peer LEAVE between the platform's status read and the press must not
/// convert a receiving drag into a local press with no matching release.
#[test]
fn drag_hold_rechecks_focus_at_press_for_all_desktop_pairs() {
    let now = Instant::now();
    for local in [DesktopOs::Mac, DesktopOs::Windows] {
        for remote in [DesktopOs::Mac, DesktopOs::Windows] {
            let (mut source, mut target) = drag_pair(now);
            source.use_shortcuts(local, ShortcutMode::Physical);
            source.peer_platform(remote);
            target.use_shortcuts(remote, ShortcutMode::Physical);
            target.peer_platform(local);
            assert!(!target.local(now, [14, 7, 0, 0, 0]));
            assert!(target.local(now, [14, 6, 0, 0, 0]));
            // Escape cancels the OS gesture, the physical release still follows.
            for (kind, code, down) in [(10, 41, 1), (10, 41, 0), (8, 1, 0)] {
                assert!(source.local(now, [kind, code, down, 0, 0]));
                assert!(target.receive(now, source.outgoing(now).unwrap()));
                assert_eq!(target.action(now), Some([kind, code, down, 0, 0]));
            }
            source.local(now, [12, 0, 0, 0, 0]);
            assert!(target.receive(now, source.outgoing(now).unwrap()));
            assert_eq!(target.mode(), FocusMode::Standby);
            assert!(!target.local(now, [14, 6, 0, 0, 0]));
            assert!(target.local(now, [14, 7, 0, 0, 0]));
            target.local(now, [8, 1, 0, 0, 0]);
            target.local(now + Duration::from_millis(200), [7, 0, 300, -16, 0]);
            assert_eq!(target.mode(), FocusMode::Entering);
        }
    }
}
