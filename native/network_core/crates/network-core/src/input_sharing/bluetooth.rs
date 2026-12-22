//! Authenticated, single-purpose RFCOMM sessions. The desktop transports opaque
//! chunks, never a peer identity, plain input, or a generic network route.
use super::{frame::*, owner::Attempt, DesktopOs};
use crate::{
    connection::RouteTopology,
    crypto::CryptoContext,
    crypto_handshake::{
        initiate_generic_with_policy, path_handshake::E2eePolicy, respond_generic_with_policy,
        CryptoHandshakeError as Error, HandshakeChannel,
    },
    runtime::RuntimeState,
    session::{ConnectionSessionStore, SessionId},
};
use std::{
    collections::HashMap,
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{
    sync::{mpsc, RwLock},
    time::timeout,
};
use zeroize::Zeroizing;

const LIMIT: usize = 8192;
const PROFILE: &[u8] = b"direct/rfcomm/desktop-input/v1";

pub(super) struct RadioPort {
    pub(super) upgrade: Arc<super::upgrade::Upgrade>,
    input: mpsc::Sender<Vec<u8>>,
    output: mpsc::Receiver<(Instant, Vec<u8>)>,
}

impl RadioPort {
    /// Fail closed on backpressure. Lost bytes would desynchronize RFCOMM.
    pub(super) fn push(&self, bytes: &[u8]) -> Option<()> {
        if bytes.is_empty() || bytes.len() > LIMIT {
            return None;
        }
        self.input.try_send(bytes.to_vec()).ok()
    }

    /// Returns true once the async task has dropped its outbound sender.
    pub(super) fn is_closed(&self) -> bool {
        self.output.is_closed()
    }

    /// Expired input may not be injected after a stalled desktop resumes.
    pub(super) fn pop(&mut self, buffer: &mut [u8]) -> Option<usize> {
        // Combine only records already ready. Never delay the first key to fill a packet.
        let mut n = 0;
        loop {
            match self.output.try_recv() {
                Ok((when, bytes))
                    if n + bytes.len() <= buffer.len()
                        && when.elapsed() < super::focus::QUEUE_AGE =>
                {
                    buffer[n..n + bytes.len()].copy_from_slice(&bytes);
                    n += bytes.len();
                    // During the handshake every write waits for a reply. After
                    // admission records are bounded to 128 bytes plus the prefix.
                    if buffer.len() - n < 130 || n >= 1024 {
                        return Some(n);
                    }
                }
                Err(mpsc::error::TryRecvError::Empty) => return Some(n),
                Err(mpsc::error::TryRecvError::Disconnected) if n > 0 => return Some(n),
                _ => return None,
            }
        }
    }
}

pub(super) struct Pipe {
    input: mpsc::Receiver<Vec<u8>>,
    output: mpsc::Sender<(Instant, Vec<u8>)>,
    pending: Vec<u8>,
}

/// Allocate finite queues only for a claimed input owner.
pub(super) fn pair(upgrade: Arc<super::upgrade::Upgrade>) -> (RadioPort, Pipe) {
    let (tx, input) = mpsc::channel(64);
    let (output, rx) = mpsc::channel(32);
    (
        RadioPort {
            upgrade,
            input: tx,
            output: rx,
        },
        Pipe {
            input,
            output,
            pending: vec![],
        },
    )
}

impl HandshakeChannel for Pipe {
    /// The Noise proofs must name this service and cannot be replayed on TCP.
    fn binding(&self) -> Result<&'static [u8], Error> {
        Ok(PROFILE)
    }

    /// Prefix each message with an unsigned big-endian length.
    async fn send(&mut self, bytes: &[u8]) -> Result<(), Error> {
        if bytes.is_empty() || bytes.len() > LIMIT - 2 {
            return Err(Error::Invalid);
        }
        let mut record = Vec::with_capacity(bytes.len() + 2);
        record.extend_from_slice(&(bytes.len() as u16).to_be_bytes());
        record.extend_from_slice(bytes);
        self.output
            .try_send((Instant::now(), record))
            .map_err(|_| Error::Failed)
    }

    /// Preserve partial headers and coalesced messages across cancelled reads.
    async fn recv(&mut self) -> Result<Vec<u8>, Error> {
        loop {
            if self.pending.len() >= 2 {
                let len = u16::from_be_bytes([self.pending[0], self.pending[1]]) as usize;
                if !(1..=LIMIT - 2).contains(&len) {
                    return Err(Error::Invalid);
                }
                if self.pending.len() >= len + 2 {
                    let value = self.pending[2..2 + len].to_vec();
                    self.pending.drain(..2 + len);
                    return Ok(value);
                }
            }
            let data = self.input.recv().await.ok_or(Error::Failed)?;
            self.pending.extend(data);
        }
    }
}

/// This connection owns its admission and keys exclusively. It cannot replace
/// the peer's existing LAN/Relay ConnectionSession or carry other services.
struct RadioSession {
    _admission: ConnectionSessionStore,
    crypto: CryptoContext,
    tx: u64,
    rx: u64,
}

impl RadioSession {
    /// Reuse the runtime identity, pinned peer and Required Noise XX exchange.
    async fn authenticate(
        state: &RuntimeState,
        attempt: &Attempt,
        pipe: &mut Pipe,
        initiator: bool,
    ) -> Result<Self, Error> {
        let identity = state
            .lifecycle
            .identity
            .read()
            .await
            .clone()
            .ok_or(Error::Failed)?;
        let peer = &attempt.owner.peer;
        let id = SessionId::new();
        let sessions = ConnectionSessionStore::new();
        sessions
            .register_pending_session(&peer.id, id)
            .await
            .map_err(|_| Error::InvalidBinding)?;
        // Admit only the authorized identity and this fresh connection binding.
        let admit = |name: &str, remote: &str| {
            let valid = name == peer.id && remote.len() == 32;
            let remote = remote.to_owned();
            let store = &sessions;
            async move {
                if !valid {
                    return Err(Error::UntrustedIdentity);
                }
                store
                    .admit_authenticated_session(&peer.id, Some(id), &remote)
                    .await
                    .map_err(|_| Error::InvalidBinding)?;
                Ok((id.wire_key(), ()))
            }
        };
        let material = if initiator {
            initiate_generic_with_policy(
                pipe,
                identity,
                &peer.id,
                peer.identity_key,
                &id.wire_key(),
                E2eePolicy::Required,
                admit,
            )
            .await?
            .0
        } else {
            let pins = RwLock::new(HashMap::from([(peer.id.clone(), peer.identity_key)]));
            respond_generic_with_policy(pipe, identity, &pins, E2eePolicy::Required, admit)
                .await?
                .1
        };
        if !material.has_application_e2ee() || material.local_session_binding != id.wire_key() {
            return Err(Error::InvalidBinding);
        }
        sessions
            .finalize_authenticated_session(&peer.id, id, &material.remote_session_binding)
            .await
            .map_err(|_| Error::InvalidBinding)?;
        Ok(Self {
            _admission: sessions,
            crypto: CryptoContext::from_session_root(material.root_key, initiator),
            tx: 0,
            rx: 0,
        })
    }

    /// Authenticate the exact record position in addition to envelope replay checks.
    async fn write(&mut self, pipe: &mut Pipe, frame: Frame) -> Result<(), Error> {
        let payload = self
            .crypto
            .encrypt(&self.tx.to_be_bytes(), &frame.encode())
            .map_err(|_| Error::Failed)?;
        self.tx = self.tx.checked_add(1).ok_or(Error::Failed)?;
        pipe.send(&payload).await
    }

    /// Reject wrong-order or untyped data before any desktop action is queued.
    fn decode(&mut self, data: &[u8]) -> Result<Frame, Error> {
        if data.len() > 128 {
            return Err(Error::Invalid);
        }
        let raw = Zeroizing::new(
            self.crypto
                .decrypt(&self.rx.to_be_bytes(), data)
                .map_err(|_| Error::Failed)?,
        );
        self.rx = self.rx.checked_add(1).ok_or(Error::Failed)?;
        Frame::decode(&raw).map_err(|_| Error::Invalid)
    }

    /// Only a mutually authenticated desktop handshake can activate focus.
    async fn activate(
        &mut self,
        pipe: &mut Pipe,
        attempt: &Attempt,
        initiator: bool,
    ) -> Result<DesktopOs, Error> {
        let platform = attempt.local_platform().ok_or(Error::Failed)? as i32;
        let kind = if initiator { REQUEST } else { ACCEPT };
        let hello = Frame::try_from([kind, 0, platform, 0, 0]).map_err(|_| Error::Invalid)?;
        if initiator {
            self.write(pipe, hello).await?;
        }
        let words = self.decode(&pipe.recv().await?)?.words();
        if words[0] != if initiator { ACCEPT } else { REQUEST } {
            return Err(Error::Invalid);
        }
        if !initiator {
            self.write(pipe, hello).await?;
        }
        DesktopOs::try_from(words[2]).map_err(|_| Error::Invalid)
    }
}

/// Check both pinned keys, direct-route policy and the live desktop lease.
async fn authorized(state: &RuntimeState, attempt: &Attempt) -> bool {
    attempt.healthy()
        && attempt.owner.approved(state).await
        && state
            .route_is_authorized(&attempt.owner.peer.id, RouteTopology::Direct)
            .await
}

/// Bound setup and liveness. Dropping the exact attempt releases all held keys.
pub(super) async fn run(
    state: Arc<RuntimeState>,
    attempt: Arc<Attempt>,
    mut pipe: Pipe,
    initiator: bool,
    upgrade: Arc<super::upgrade::Upgrade>,
) {
    if !authorized(&state, &attempt).await {
        return;
    }
    let setup = async {
        let mut session =
            RadioSession::authenticate(&state, &attempt, &mut pipe, initiator).await?;
        let remote = session.activate(&mut pipe, &attempt, initiator).await?;
        Ok::<_, Error>((session, remote))
    };
    let Ok(Ok((mut session, remote))) = timeout(Duration::from_secs(5), setup).await else {
        return;
    };
    if !authorized(&state, &attempt).await || !attempt.activate(initiator, remote) {
        return;
    }
    let mut check = Instant::now();
    // Failed radio I/O must revoke a provisional LAN borrower immediately.
    let _lifetime = RadioLifetime(&attempt);
    let mut offers = upgrade.advertise(&attempt.owner);
    let mut heartbeat = Instant::now();
    let mut last = Instant::now();
    loop {
        tokio::select! {
            data=pipe.recv()=>{
                if attempt.stop_requested() {
                    let frame=Frame::try_from([STOP,0,0,0,0]).expect("stop");
                    let _ = session.write(&mut pipe,frame).await;
                    return;
                }
                let Ok(data)=data else{return;};
                if !authorized(&state,&attempt).await {return;}
                let Ok(frame)=session.decode(&data) else{return;};
                last=Instant::now();
                match frame.words()[0] {
                    HEARTBEAT=>{},
                    ADDRESS => upgrade.observe(&attempt.owner, frame),
                    DRAIN if upgrade.receive_fence(frame) => {},
                    _ if upgrade.drained_inbound()=>return,
                    STOP=>{
                        attempt.mark_peer_stopped();
                        return;
                    },
                    _ if attempt.receive(frame)=>{},
                    _=>return,
                }
            }
            _=async {
                // Leave queued input and its wakeup for the promoted LAN link.
                if upgrade.drained_outbound() {
                    tokio::time::sleep_until(check.into()).await;
                } else {
                    attempt.wait_for_input(check).await;
                }
            }=>{
                if attempt.stop_requested() {
                    let frame=Frame::try_from([STOP,0,0,0,0]).expect("stop");
                    let _ = session.write(&mut pipe,frame).await;
                    return;
                }
                if last.elapsed()>=Duration::from_secs(3) || !authorized(&state,&attempt).await {return;}
                if heartbeat.elapsed()>=Duration::from_millis(250){
                    let frame=Frame::try_from([HEARTBEAT,0,0,0,0]).expect("heartbeat");
                    if session.write(&mut pipe,frame).await.is_err(){return;}
                    heartbeat=Instant::now();
                }
                check = (Instant::now() + super::owner::HEALTH_CHECK)
                    .min(heartbeat + Duration::from_millis(250));
                if let Some(frame)=upgrade.fence() {
                    if session.write(&mut pipe,frame).await.is_err(){return;}
                    upgrade.sent();
                }
                if upgrade.drained_outbound() {continue;}
                for index in 0..16 {
                    let Some(frame)=attempt.outgoing() else{break;};
                    if session.write(&mut pipe,frame).await.is_err(){return;}
                    if index == 15 { check = Instant::now(); }
                }
                // Interleave just one adapter after the real-time input burst.
                if let Some(frame)=offers.next() {
                    check = check.min(Instant::now() + Duration::from_millis(2));
                    if session.write(&mut pipe,frame).await.is_err(){return;}
                }
            }
        }
    }
}

struct RadioLifetime<'a>(&'a Attempt);

impl Drop for RadioLifetime<'_> {
    /// After a committed handover the radio has already detached.
    fn drop(&mut self) {
        self.0.owner.bluetooth_close(self.0.serial);
    }
}
