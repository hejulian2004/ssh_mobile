use std::sync::{Arc, Mutex};

use crate::session::{ConnectionAdmission, SessionId};

use super::RuntimeState;

#[derive(Clone, Debug)]
struct PendingClaim {
    peer_id: String,
    session_id: SessionId,
    remote_session_binding: String,
    claimed_reserved: bool,
}

/// Shareable handle that records an unfinalized `AdmissionPhase::Claimed`
/// session inside an inner handshake callback before the handshake returns.
#[derive(Clone)]
pub(crate) struct SessionClaimRecorder {
    pending: Arc<Mutex<Option<PendingClaim>>>,
}

impl SessionClaimRecorder {
    pub(crate) fn record(
        &self,
        peer_id: &str,
        admission: &ConnectionAdmission,
        remote_session_binding: &str,
    ) {
        if let Ok(mut slot) = self.pending.lock() {
            *slot = Some(PendingClaim {
                peer_id: peer_id.to_string(),
                session_id: admission.session_id,
                remote_session_binding: remote_session_binding.to_string(),
                claimed_reserved: admission.claimed_reserved,
            });
        }
    }
}

/// RAII rollback guard for an unfinalized `AdmissionPhase::Claimed` session.
///
/// Record a claim immediately after `admit_authenticated_session` succeeds.
/// Call `rollback().await` on synchronous error/timeout paths for deterministic
/// cleanup, or `disarm()` once `finalize_authenticated_session` succeeds (or
/// when ownership is explicitly handed to the next stage). If the owning
/// future is cancelled early by `timeout` or `JoinSet::abort_all`, `Drop`
/// schedules an asynchronous fallback rollback.
pub(crate) struct SessionClaimGuard {
    state: Arc<RuntimeState>,
    pending: Arc<Mutex<Option<PendingClaim>>>,
}

impl SessionClaimGuard {
    pub(crate) fn new(state: Arc<RuntimeState>) -> Self {
        Self {
            state,
            pending: Arc::new(Mutex::new(None)),
        }
    }

    pub(crate) fn armed(
        state: Arc<RuntimeState>,
        peer_id: &str,
        admission: &ConnectionAdmission,
        remote_session_binding: &str,
    ) -> Self {
        let guard = Self::new(state);
        guard.arm(peer_id, admission, remote_session_binding);
        guard
    }

    pub(crate) fn recorder(&self) -> SessionClaimRecorder {
        SessionClaimRecorder {
            pending: Arc::clone(&self.pending),
        }
    }

    pub(crate) fn arm(
        &self,
        peer_id: &str,
        admission: &ConnectionAdmission,
        remote_session_binding: &str,
    ) {
        if let Ok(mut slot) = self.pending.lock() {
            *slot = Some(PendingClaim {
                peer_id: peer_id.to_string(),
                session_id: admission.session_id,
                remote_session_binding: remote_session_binding.to_string(),
                claimed_reserved: admission.claimed_reserved,
            });
        }
    }

    pub(crate) fn disarm(&self) {
        if let Ok(mut slot) = self.pending.lock() {
            *slot = None;
        }
    }

    pub(crate) async fn rollback(&self) -> bool {
        let pending = self.pending.lock().ok().and_then(|mut slot| slot.take());
        let Some(pending) = pending else {
            return false;
        };
        self.state
            .rollback_claimed_session(
                &pending.peer_id,
                pending.session_id,
                &pending.remote_session_binding,
                pending.claimed_reserved,
            )
            .await
    }
}

impl Drop for SessionClaimGuard {
    fn drop(&mut self) {
        let pending = self.pending.lock().ok().and_then(|mut slot| slot.take());
        let Some(pending) = pending else {
            return;
        };
        let state = Arc::clone(&self.state);
        if let Ok(handle) = tokio::runtime::Handle::try_current() {
            handle.spawn(async move {
                state
                    .rollback_claimed_session(
                        &pending.peer_id,
                        pending.session_id,
                        &pending.remote_session_binding,
                        pending.claimed_reserved,
                    )
                    .await;
            });
        }
    }
}

#[cfg(test)]
#[path = "../tests/claim_guard.rs"]
mod tests;
