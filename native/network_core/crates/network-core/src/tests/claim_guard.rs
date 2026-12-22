use std::sync::atomic::AtomicU16;
use std::sync::Arc;
use std::time::{Duration, Instant};

use crate::runtime::{RuntimeState, SessionClaimGuard};
use crate::session::SessionId;

fn new_test_state() -> Arc<RuntimeState> {
    let (event_tx, _event_rx) = tokio::sync::mpsc::unbounded_channel();
    Arc::new(RuntimeState::new(event_tx, Arc::new(AtomicU16::new(0))))
}

#[tokio::test]
async fn session_claim_guard_rolls_back_recorded_claim_and_disarms_cleanly() {
    let state = new_test_state();

    // Unarmed rollback is a safe no-op.
    let empty_guard = SessionClaimGuard::new(Arc::clone(&state));
    assert!(!empty_guard.rollback().await);

    // Recording via SessionClaimRecorder rolls back a fresh responder claim completely.
    let guard = SessionClaimGuard::new(Arc::clone(&state));
    let recorder = guard.recorder();
    let admission = state
        .admit_authenticated_session("peer-recorder", None, "remote-1")
        .await
        .expect("admit fresh claim");
    recorder.record("peer-recorder", &admission, "remote-1");
    assert!(guard.rollback().await);
    assert_eq!(
        state
            .connection_sessions
            .current_session_id("peer-recorder")
            .await,
        None
    );

    // Disarmed guard leaves the claimed session intact on drop or rollback.
    let session_id = SessionId::new();
    state
        .connection_sessions
        .register_pending_session("peer-disarm", session_id)
        .await
        .expect("register reserved session");
    let reserved_admission = state
        .admit_authenticated_session("peer-disarm", Some(session_id), "remote-2")
        .await
        .expect("claim reserved session");
    let armed_guard = SessionClaimGuard::armed(
        Arc::clone(&state),
        "peer-disarm",
        &reserved_admission,
        "remote-2",
    );
    armed_guard.disarm();
    assert!(!armed_guard.rollback().await);
    drop(armed_guard);
    assert_eq!(
        state
            .connection_sessions
            .current_remote_session_binding("peer-disarm")
            .await
            .as_deref(),
        Some("remote-2")
    );
}

#[tokio::test]
async fn session_claim_guard_drop_rolls_back_reserved_claim_on_cancellation() {
    let state = new_test_state();
    let session_id = SessionId::new();
    state
        .connection_sessions
        .register_pending_session("peer-drop", session_id)
        .await
        .expect("register reserved session");
    let admission = state
        .admit_authenticated_session("peer-drop", Some(session_id), "remote-drop")
        .await
        .expect("claim reserved session");

    {
        let _guard =
            SessionClaimGuard::armed(Arc::clone(&state), "peer-drop", &admission, "remote-drop");
    }

    let deadline = Instant::now() + Duration::from_secs(1);
    while state
        .connection_sessions
        .current_remote_session_binding("peer-drop")
        .await
        .is_some()
    {
        assert!(
            Instant::now() < deadline,
            "SessionClaimGuard::drop should asynchronously restore Reserved"
        );
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    assert_eq!(
        state
            .connection_sessions
            .current_session_id("peer-drop")
            .await,
        Some(session_id)
    );
    assert!(state.retire_reserved_session("peer-drop", session_id).await);
    assert_eq!(
        state
            .connection_sessions
            .current_session_id("peer-drop")
            .await,
        None
    );
}
