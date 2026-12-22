//! Exercise the native radio boundary with two independent, offline runtimes.
use super::*;
use crate::runtime::{NetworkRuntime, PeerConfig};
use network_identity::DeviceIdentity;
use network_protocol::E2eePolicy;
use std::{
    sync::Arc,
    time::{Duration, Instant},
};

/// Create one authorized desktop without an IP endpoint.
fn desktop(
    me: &DeviceIdentity,
    peer: &DeviceIdentity,
    os: DesktopOs,
) -> (NetworkRuntime, Arc<InputOwner>) {
    with_adapters(me, peer, os, &[])
}

/// Supply synthetic adapter addresses without opening a network socket.
fn with_adapters(
    me: &DeviceIdentity,
    peer: &DeviceIdentity,
    os: DesktopOs,
    addresses: &[u32],
) -> (NetworkRuntime, Arc<InputOwner>) {
    let runtime = NetworkRuntime::new().unwrap();
    runtime.start().unwrap();
    let state = runtime.state.lock().unwrap().clone().unwrap();
    let id = peer.device_id.clone();
    let identity_key = peer.public_identity_key().to_bytes();
    let encryption_key = peer.public_e2e_key().to_bytes();
    runtime.handle().block_on(async {
        *state.lifecycle.identity.write().await =
            Some(Arc::new(DeviceIdentity::from_private_keys(
                me.device_id.clone(),
                me.identity_key.to_bytes(),
                me.e2e_key.to_bytes(),
            )));
        state.peers.write().await.insert(
            id.clone(),
            PeerConfig {
                endpoint: None,
                identity_public_key: identity_key,
                e2e_public_key: encryption_key,
                e2ee_policy: E2eePolicy::Required,
            },
        );
        state.allow_routes_for_test(&id).await;
    });
    let owner = runtime
        .create_input_owner(InputPeer {
            id,
            identity_key,
            encryption_key,
        })
        .unwrap();
    assert!(owner.attach(
        Layout::new(
            vec![Rect::new(0, 0, 1000, 600).unwrap()],
            0,
            Edge::Right,
            0,
            65535
        )
        .unwrap(),
        addresses
            .iter()
            .map(|ip| LocalNetwork::new(*ip, 24).unwrap())
            .collect(),
        vec![AllowedPrefix::new(0x0a000000, 8).unwrap()],
        os,
        ShortcutMode::Physical
    ));
    (runtime, owner)
}

/// Forward each opaque record in fragments, like a short RFCOMM read.
fn forward(from: &InputOwner, a: u64, to: &InputOwner, b: u64) -> bool {
    let mut bytes = [0; 8192];
    let Some(n) = from.bluetooth_read(a, &mut bytes) else {
        return false;
    };
    bytes[..n]
        .chunks(61)
        .all(|part| to.bluetooth_write(b, part))
}

/// Drive both halves until an observable state or a bounded failure.
fn drive(a: &InputOwner, x: u64, b: &InputOwner, y: u64, mut done: impl FnMut() -> bool) {
    let until = Instant::now() + Duration::from_secs(2);
    while !done() {
        assert!(Instant::now() < until, "{:?}", (a.status(), b.status()));
        forward(a, x, b, y);
        forward(b, y, a, x);
        std::thread::sleep(Duration::from_millis(1));
    }
}

/// Verify end-to-end focus handoff, event delivery, revocation and stale callbacks.
#[test]
fn offline_bluetooth_session_is_pinned_and_stops_on_revocation() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let (ra, a) = desktop(&me, &peer, DesktopOs::Mac);
    let (rb, b) = desktop(&peer, &me, DesktopOs::Windows);
    assert!(!a.start());
    assert!(!a.allows_endpoint("10.0.0.2".parse().unwrap(), "10.0.0.2".parse().unwrap()));
    let x = a.bluetooth_open(true).unwrap();
    let y = b.bluetooth_open(false).unwrap();
    assert!(a.bluetooth_open(true).is_none());
    drive(&a, x, &b, y, || a.status() == 3 && b.status() == 7);
    assert!(!a.local([7, 999, 300, 9, 0]));
    drive(&a, x, &b, y, || a.status() == 5 && b.status() == 6);
    assert_eq!(b.next_action().unwrap()[0], 7);
    assert!(a.local([10, 4, 1, 0, 0]));
    drive(&a, x, &b, y, || b.next_action() == Some([10, 4, 1, 0, 0]));
    // Alternating movement and keyboard transitions may share a radio write,
    // but the receiver must observe every key in its original order.
    let mut latencies = Vec::new();
    for i in 0..200 {
        let start = Instant::now();
        let down = i % 2;
        assert!(a.local([7, 0, 0, 1, 0]));
        assert!(a.local([10, 4, down, 0, 0]));
        let mut moved = false;
        loop {
            assert!(start.elapsed() < Duration::from_secs(1));
            forward(&a, x, &b, y);
            forward(&b, y, &a, x);
            if let Some(event) = b.next_action() {
                if event[0] == 7 {
                    moved = true;
                    continue;
                }
                assert!(moved);
                assert_eq!(event, [10, 4, down, 0, 0]);
                latencies.push(start.elapsed());
                break;
            }
            std::thread::yield_now();
        }
    }
    latencies.sort();
    eprintln!(
        "in-memory move + key to desktop queue: p50 {:?}, p95 {:?}",
        latencies[99], latencies[189]
    );
    let state = ra.state.lock().unwrap().clone().unwrap();
    ra.handle()
        .block_on(async { state.peer_route_authorizations.write().await.clear() });
    drive(&a, x, &b, y, || a.status() == STATUS_DISCONNECTED);
    assert!(!a.bluetooth_write(x, &[0]));
    b.bluetooth_close(y);
    assert_eq!(b.status(), STATUS_DISCONNECTED);
    assert_eq!(b.next_action().unwrap()[0], 6);
    let z = b.bluetooth_open(true).unwrap();
    b.bluetooth_close(y);
    assert_eq!(b.status(), STATUS_CONNECTING);
    assert!(!b.bluetooth_write(y, &[1]));
    assert!(!b.bluetooth_write(z, &[1; 8193]));
    b.end_session();
    assert_eq!(b.status(), 1);
    ra.stop().unwrap();
    rb.stop().unwrap();
}

/// The same device name with a different identity must never activate.
#[test]
fn bluetooth_rejects_unpinned_identity_and_invalid_lengths() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let wrong = DeviceIdentity::from_private_keys("win".into(), [5; 32], [6; 32]);
    let (ra, a) = desktop(&me, &wrong, DesktopOs::Mac);
    let (rb, b) = desktop(&peer, &me, DesktopOs::Windows);
    let x = a.bluetooth_open(true).unwrap();
    let y = b.bluetooth_open(false).unwrap();
    drive(&a, x, &b, y, || a.status() == STATUS_DISCONNECTED);
    assert_ne!(b.status(), 7);
    assert!(b.bluetooth_write(y, &[255, 255]));
    drive(&a, x, &b, y, || b.status() == STATUS_DISCONNECTED);
    ra.stop().unwrap();
    rb.stop().unwrap();
}

/// The radio publishes only allowed adapter candidates, with a bounded retry
/// interval and a generation-scoped ticket. No network is dialed in this test.
#[test]
fn bluetooth_candidates_rotate_without_replaying_old_grants() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let (ra, a) = with_adapters(&me, &peer, DesktopOs::Mac, &[0x0a000001]);
    let (rb, b) = with_adapters(
        &peer,
        &me,
        DesktopOs::Windows,
        &[0x0a000001, 0x0a010002, 0x0a010002, 0x0a020003, 0xc0a80101],
    );
    assert_eq!(a.lan_candidate(7111), 0);
    assert_eq!(b.lan_candidate(7222), 0);
    let x = a.bluetooth_open(true).unwrap();
    let y = b.bluetooth_open(false).unwrap();
    assert_eq!(a.lan_candidate(7111), 0);
    drive(&a, x, &b, y, || a.status() == 3 && b.status() == 7);
    let mut ticket = 0;
    drive(&a, x, &b, y, || {
        ticket = a.lan_candidate(7111);
        ticket != 0
    });
    assert_eq!((ticket >> 16) as u32, 0x0a010002);
    assert_eq!(ticket as u16, 7222);
    assert!(!a.lan_verified(ticket + 1));
    assert_eq!(a.lan_candidate(7111), 0);
    let mut next = 0;
    drive(&a, x, &b, y, || {
        next = a.lan_candidate(7111);
        next != 0
    });
    assert_eq!((next >> 16) as u32, 0x0a020003);
    assert!(!a.lan_verified(ticket));
    assert_eq!(b.lan_candidate(7222), 0);
    assert!(a.lan_verified(next));
    drive(&a, x, &b, y, || {
        let id = a.lan_candidate(7111);
        id != 0 && (id >> 16) as u32 == 0x0a010002
    });
    assert_eq!(a.status(), 3);
    a.end_session();
    assert!(!a.lan_verified(next));
    assert_eq!(a.lan_candidate(7111), 0);
    ra.stop().unwrap();
    rb.stop().unwrap();
}

/// Simulate the authenticated Direct stream's JOIN/COMMIT exchange while
/// driving both real RFCOMM writers and keeping a physical key held.
#[test]
fn bluetooth_handover_preserves_focus_and_key_order() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let (ra, a) = with_adapters(&me, &peer, DesktopOs::Mac, &[0x0a000001]);
    let (rb, b) = with_adapters(&peer, &me, DesktopOs::Windows, &[0x0a020003]);
    a.lan_candidate(7123);
    b.lan_candidate(7234);
    let x = a.bluetooth_open(true).unwrap();
    let y = b.bluetooth_open(false).unwrap();
    let mut ticket = 0;
    drive(&a, x, &b, y, || {
        ticket = a.lan_candidate(7123);
        ticket != 0
    });
    assert!(!a.local([7, 999, 300, 9, 0]));
    drive(&a, x, &b, y, || a.status() == 5 && b.status() == 6);
    assert_eq!(b.next_action().unwrap()[0], 7);
    let (left, tx) = a.promotion(Some(ticket)).unwrap();
    let (right, rx) = b.promotion(None).unwrap();
    assert!(b.promotion(None).is_none());
    assert!(a.promotion(Some(ticket)).is_none());
    assert!(a.local([10, 4, 1, 0, 0]));
    ra.handle().block_on(async {
        assert!(tx.drain(&left, 9, tx.greeting()).await.is_err());
        let transfer = async {
            let (one, two) = tokio::join!(
                tx.drain(&left, 9, rx.greeting()),
                rx.drain(&right, 9, tx.greeting())
            );
            assert_eq!(one.unwrap(), two.unwrap());
        };
        let radio = async {
            loop {
                forward(&a, x, &b, y);
                forward(&b, y, &a, x);
                tokio::time::sleep(Duration::from_millis(1)).await;
            }
        };
        tokio::select! {
            _=transfer=>{},
            _=radio=>unreachable!(),
            _=tokio::time::sleep(Duration::from_secs(1))=>panic!("handover stalled")
        }
    });
    assert!(a.promoted(x));
    // The peer's RFCOMM close can beat the last Direct commit read.
    b.bluetooth_close(y);
    assert!(b.promoted(y));
    a.bluetooth_close(x);
    b.bluetooth_close(y);
    assert_eq!(a.status(), 5);
    assert_eq!(b.status(), 6);
    let pressed = b.next_action().or_else(|| {
        assert!(right.receive(left.outgoing().unwrap()));
        b.next_action()
    });
    assert_eq!(pressed, Some([10, 4, 1, 0, 0]));
    assert!(a.local([10, 4, 0, 0, 0]));
    assert!(right.receive(left.outgoing().unwrap()));
    assert_eq!(b.next_action(), Some([10, 4, 0, 0, 0]));
    assert!(b.next_action().is_none());
    assert_eq!(a.lan_candidate(7123), 0);
    drop((tx, rx, left, right));
    a.end_session();
    b.end_session();
    ra.stop().unwrap();
    rb.stop().unwrap();
}

/// Local-only moves should not wake the writer. On acknowledgment, buffered
/// motion must wake it immediately even when the mouse has already stopped.
#[test]
fn writer_wakes_only_for_queued_input_including_the_last_crossing_move() {
    let me = DeviceIdentity::from_private_keys("win".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("mac".into(), [3; 32], [4; 32]);
    let (runtime, owner) = desktop(&me, &peer, DesktopOs::Windows);
    let attempt = owner.claim().unwrap();
    assert!(attempt.activate(true, DesktopOs::Mac));
    // Consume only permits already issued by the synchronous focus transitions.
    let notified = || {
        runtime.handle().block_on(async {
            tokio::time::timeout(Duration::ZERO, owner.input_ready.notified())
                .await
                .is_ok()
        })
    };
    for x in 1..501 {
        assert!(!owner.local([7, x, 300, 1, 0]));
    }
    assert!(
        !notified(),
        "ordinary local movement woke the network writer"
    );
    assert!(!owner.local([7, 999, 300, 9, 0]));
    assert!(notified());
    assert_eq!(attempt.outgoing().unwrap().words()[0], frame::ENTER);
    assert!(owner.local([7, 0, 0, 2, -1]));
    assert!(!notified());
    assert!(attempt.receive(Frame::try_from([frame::ENTERED, 1, 0, 0, 0]).unwrap()));
    assert!(notified());
    assert_eq!(attempt.outgoing().unwrap().words(), [7, 1, 2, -1, 0]);
    owner.end_session();
    assert!(notified());
    runtime.stop().unwrap();
}

/// Verifies explicit `end_session()` flushes a STOP frame so the peer returns
/// to ready (1) instead of disconnected (-2), then closes the radio drain.
#[test]
fn explicit_end_session_signals_ready_to_peer_over_bluetooth() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let (ra, a) = desktop(&me, &peer, DesktopOs::Mac);
    let (rb, b) = desktop(&peer, &me, DesktopOs::Windows);
    let x = a.bluetooth_open(true).unwrap();
    let y = b.bluetooth_open(false).unwrap();
    drive(&a, x, &b, y, || a.status() == 3 && b.status() == 7);
    a.end_session();
    assert_eq!(a.status(), 1);
    drive(&a, x, &b, y, || b.status() == 1);
    let mut bytes = [0; 64];
    let until = Instant::now() + Duration::from_secs(1);
    while a.bluetooth_read(x, &mut bytes).is_some() {
        assert!(Instant::now() < until, "stopping radio did not close");
        std::thread::sleep(Duration::from_millis(1));
    }
    assert_eq!(b.status(), 1);
    ra.stop().unwrap();
    rb.stop().unwrap();
}

/// Verifies `close()` (sleep/lock/quit) omits STOP and leaves the peer in
/// STATUS_DISCONNECTED so auto-reconnect resumes when it returns.
#[test]
fn close_does_not_send_stop_and_marks_peer_disconnected() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let (ra, a) = desktop(&me, &peer, DesktopOs::Mac);
    let (rb, b) = desktop(&peer, &me, DesktopOs::Windows);
    let x = a.bluetooth_open(true).unwrap();
    let y = b.bluetooth_open(false).unwrap();
    drive(&a, x, &b, y, || a.status() == 3 && b.status() == 7);
    a.close();
    assert_eq!(a.status(), STATUS_CLOSED);
    assert!(a.bluetooth_read(x, &mut [0; 64]).is_none());
    b.bluetooth_close(y);
    assert_eq!(b.status(), STATUS_DISCONNECTED);
    ra.stop().unwrap();
    rb.stop().unwrap();
}

/// Verifies Attempt stop flags separate explicit user stop from close/drop.
#[test]
fn attempt_distinguishes_stop_requested_and_peer_stopped() {
    let me = DeviceIdentity::from_private_keys("mac".into(), [1; 32], [2; 32]);
    let peer = DeviceIdentity::from_private_keys("win".into(), [3; 32], [4; 32]);
    let (ra, a) = desktop(&me, &peer, DesktopOs::Mac);

    let first = a.claim().unwrap();
    assert!(!first.stop_requested());
    a.end_session();
    assert!(first.stop_requested());
    drop(first);
    assert_eq!(a.status(), 1);

    let second = a.claim().unwrap();
    second.mark_peer_stopped();
    drop(second);
    assert_eq!(a.status(), 1);

    let third = a.claim().unwrap();
    a.close();
    assert!(!third.stop_requested());
    drop(third);
    assert_eq!(a.status(), STATUS_CLOSED);

    let (rb, b) = desktop(&peer, &me, DesktopOs::Windows);
    let fourth = b.claim().unwrap();
    drop(fourth);
    assert_eq!(b.status(), STATUS_DISCONNECTED);

    ra.stop().unwrap();
    rb.stop().unwrap();
}
