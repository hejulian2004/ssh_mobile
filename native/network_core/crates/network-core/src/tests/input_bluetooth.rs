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
        vec![],
        vec![],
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
