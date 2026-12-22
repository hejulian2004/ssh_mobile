use std::net::SocketAddr;
use std::sync::Arc;
use std::time::{Duration, Instant};

use crate::connect::{
    ConnectivityAttemptCoordinator, PathHandle, PathLease, StreamCarrier,
    CAPABILITY_RELIABLE_STREAM,
};
use crate::connection::{RouteTopology, RouteTransport};
use crate::runtime::RuntimeState;
use crate::session::SessionId;
use crate::stream::{
    close_stream_after_path_loss, close_stream_with_opener, open_stream_on_path,
    receive_stream_with_opener, send_stream_with_opener, spawn_quic_stream_reader, InboundPath,
    StreamConsumer, StreamError, StreamOpener,
};

use super::upgrade::Promotion;
use super::{frame::*, owner::Attempt, DesktopOs, InputOwner, SERVICE};

const HEARTBEAT_INTERVAL: Duration = Duration::from_millis(250);
const LINK_LOSS_TIMEOUT: Duration = Duration::from_secs(3);
const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(2);
const WRITE_TIMEOUT: Duration = Duration::from_millis(500);
const STOP_TIMEOUT: Duration = Duration::from_millis(1);
const MAX_ENVELOPE: usize = 128;

struct RouteBinding {
    path: PathHandle,
    session: SessionId,
    address: SocketAddr,
    carrier: StreamCarrier,
}

impl RouteBinding {
    async fn new(state: &RuntimeState, owner: &InputOwner, lease: &PathLease) -> Option<Self> {
        if lease.profile().topology() != RouteTopology::Direct
            || !matches!(
                lease.profile().transport(),
                RouteTransport::Quic | RouteTransport::Tcp
            )
            || !lease.is_active()
        {
            return None;
        }
        let carrier = lease.stream_carrier()?;
        let address = carrier_address(&carrier)?;
        let session = state
            .connection_sessions
            .current_session_id(&owner.peer.id)
            .await?;
        let binding = Self {
            path: lease.handle().clone(),
            session,
            address,
            carrier,
        };
        binding.valid(state, owner).await.then_some(binding)
    }

    async fn valid(&self, state: &RuntimeState, owner: &InputOwner) -> bool {
        let pinned = {
            let peers = state.peers.read().await;
            peers.get(&owner.peer.id).and_then(|config| config.endpoint)
        };
        let allowed = match pinned {
            Some(pinned) => owner.allows_endpoint(self.address.ip(), pinned.ip()),
            None => owner.allows(self.address.ip()),
        };
        carrier_address(&self.carrier) == Some(self.address)
            && allowed
            && owner.approved(state).await
            && state
                .route_is_authorized(&owner.peer.id, RouteTopology::Direct)
                .await
            && state
                .is_current_direct_path(&owner.peer.id, self.session, &self.path)
                .await
    }
}

fn carrier_address(carrier: &StreamCarrier) -> Option<SocketAddr> {
    match carrier {
        StreamCarrier::Quic(connection) if connection.close_reason().is_none() => {
            Some(connection.remote_address())
        }
        StreamCarrier::Generic(handle) => handle.peer_address(),
        #[cfg(test)]
        StreamCarrier::GenericTest(handle) => handle.peer_address(),
        _ => None,
    }
}

struct Link {
    state: Arc<RuntimeState>,
    attempt: Arc<Attempt>,
    promotion: Option<Promotion>,
    binding: RouteBinding,
    opener: StreamOpener,
    id: u16,
}

pub(super) async fn start(
    state: Arc<RuntimeState>,
    attempt: Arc<Attempt>,
    promotion: Option<Promotion>,
) {
    let peer = &attempt.owner.peer.id;
    if !attempt.owner.approved(&state).await {
        return;
    }
    let target = promotion.as_ref().and_then(|p| p.ip);
    if let Some(ip) = target {
        if !attempt.owner.allows(ip)
            || !attempt.healthy()
            || state
                .peers
                .read()
                .await
                .get(peer)
                .and_then(|p| p.endpoint)
                .map(|e| e.ip())
                != Some(ip)
        {
            return;
        }
    }
    let lease = match state.acquire_direct_stream_path(peer).await {
        Ok(lease) => lease,
        Err(_) => {
            let address = state
                .peers
                .read()
                .await
                .get(peer)
                .and_then(|config| config.endpoint);
            let Some(address) =
                address.filter(|address| attempt.owner.allows_endpoint(address.ip(), address.ip()))
            else {
                return;
            };
            if target.is_some_and(|ip| ip != address.ip()) || !attempt.healthy() {
                return;
            }
            let result = ConnectivityAttemptCoordinator::new(Arc::clone(&state))
                .probe_input_path(peer, address)
                .await;
            if !matches!(result, Ok(true)) || !attempt.healthy() {
                return;
            }
            let Ok(lease) = state.acquire_direct_stream_path(peer).await else {
                return;
            };
            lease
        }
    };
    let Some(binding) = RouteBinding::new(&state, &attempt.owner, &lease).await else {
        return;
    };
    if !attempt.healthy() || target.is_some_and(|ip| ip != binding.address.ip()) {
        return;
    }
    let id = rand::random::<u16>().max(1);
    let opened = tokio::time::timeout(
        HANDSHAKE_TIMEOUT,
        open_stream_on_path(&state, peer, id, SERVICE, StreamConsumer::Input, lease),
    )
    .await;
    if matches!(opened, Ok(Ok(()))) {
        Link {
            state,
            attempt,
            promotion,
            binding,
            opener: StreamOpener::Local,
            id,
        }
        .run()
        .await;
    }
}

pub(crate) async fn accept(
    state: Arc<RuntimeState>,
    peer: &str,
    id: u16,
    path: InboundPath,
    quic: Option<(quinn::SendStream, quinn::RecvStream)>,
) -> Result<(), StreamError> {
    let owner = state
        .input_owner
        .lock()
        .expect("input owner slot")
        .clone()
        .filter(|owner| owner.peer.id == peer)
        .ok_or(StreamError::Closed)?;
    let lease = match path {
        InboundPath::Quic(connection) => {
            state
                .acquire_path_lease_for_connection(peer, &connection, CAPABILITY_RELIABLE_STREAM)
                .await
        }
        InboundPath::Generic(route) => {
            state
                .acquire_path_lease_for_generic_route(peer, route, CAPABILITY_RELIABLE_STREAM)
                .await
        }
        _ => return Err(StreamError::UnsupportedTransport),
    }
    .map_err(|_| StreamError::NotConnected)?;
    let binding = RouteBinding::new(&state, &owner, &lease)
        .await
        .ok_or(StreamError::NotConnected)?;
    let (attempt, promotion) = if let Some((attempt, promotion)) = owner.promotion(None) {
        (attempt, Some(promotion))
    } else {
        (owner.claim().ok_or(StreamError::Closed)?, None)
    };
    let manager = state.stream_manager(peer).await;
    let opener = StreamOpener::Remote;
    manager
        .open(opener, id, SERVICE, StreamConsumer::Input)
        .await?;
    let prepared = async {
        manager.bind_lease(opener, id, lease).await?;
        if let Some((send, receive)) = quic {
            manager.register_quic_send(opener, id, send).await?;
            spawn_quic_stream_reader(&state, peer, opener, id, receive).await;
        }
        let supervisor = Arc::clone(&state.task_supervisor);
        let session_key = binding.session.wire_key();
        let link = Link {
            state: Arc::clone(&state),
            attempt,
            promotion,
            binding,
            opener,
            id,
        };
        supervisor
            .spawn_session(session_key, "desktop-input", link.run())
            .ok_or(StreamError::Closed)?;
        Ok(())
    }
    .await;
    if prepared.is_err() {
        let _ = close_stream_after_path_loss(&manager, peer, opener, id).await;
    }
    prepared
}

impl Link {
    async fn run(self) {
        let controller = self.opener == StreamOpener::Local;
        let handshake = async {
            if let Some(promotion) = &self.promotion {
                self.write(promotion.greeting()).await?;
                let commit = promotion
                    .drain(&self.attempt, self.id, self.read().await?)
                    .await?;
                self.write(commit).await?;
                if self.read().await? != commit || !self.attempt.owner.promoted(self.attempt.serial)
                {
                    return Err(());
                }
                return Ok(());
            }
            let remote = if controller {
                self.send_platform(REQUEST).await?;
                self.expect_platform(ACCEPT).await?
            } else {
                let remote = self.expect_platform(REQUEST).await?;
                self.send_platform(ACCEPT).await?;
                remote
            };
            if !self.attempt.activate(controller, remote) {
                return Err(());
            }
            Ok::<_, ()>(())
        };
        if matches!(
            tokio::time::timeout(HANDSHAKE_TIMEOUT, handshake).await,
            Ok(Ok(()))
        ) {
            tokio::select! {
                _ = self.read_input() => {}
                _ = self.write_input() => {}
            }
        }
        // Drop the focus lease before any network cleanup. The desktop action
        // queue can restore local control even if the transport is blocked.
        let peer = self.attempt.owner.peer.id.clone();
        drop(self.promotion);
        drop(self.attempt);
        let manager = self.state.stream_manager(&peer).await;
        let _ = tokio::time::timeout(
            super::focus::QUEUE_AGE,
            close_stream_with_opener(&self.state, &peer, self.opener, self.id),
        )
        .await;
        let _ = close_stream_after_path_loss(&manager, &peer, self.opener, self.id).await;
    }

    async fn read_input(&self) {
        while let Ok(Ok(frame)) = tokio::time::timeout(LINK_LOSS_TIMEOUT, self.read()).await {
            match frame.words()[0] {
                HEARTBEAT => {}
                STOP => {
                    self.attempt.mark_peer_stopped();
                    return;
                }
                _ if self.attempt.receive(frame) => {}
                _ => return,
            }
        }
    }

    async fn write_input(&self) {
        let mut heartbeat = Instant::now();
        // Immediately flush input queued while a Bluetooth handover was fenced.
        let mut check = heartbeat;
        loop {
            self.attempt.wait_for_input(check).await;
            if !self.attempt.healthy() {
                if self.attempt.stop_requested() {
                    let _ = tokio::time::timeout(STOP_TIMEOUT, self.send_control(STOP)).await;
                }
                return;
            }
            if heartbeat.elapsed() >= HEARTBEAT_INTERVAL {
                if !matches!(
                    tokio::time::timeout(WRITE_TIMEOUT, self.send_control(HEARTBEAT)).await,
                    Ok(Ok(()))
                ) {
                    return;
                }
                heartbeat = Instant::now();
            }
            check =
                (Instant::now() + super::owner::HEALTH_CHECK).min(heartbeat + HEARTBEAT_INTERVAL);
            for index in 0..16 {
                let Some(frame) = self.attempt.outgoing() else {
                    break;
                };
                if !matches!(
                    tokio::time::timeout(WRITE_TIMEOUT, self.write(frame)).await,
                    Ok(Ok(()))
                ) {
                    return;
                }
                // Continue a full burst without waiting for another physical event.
                if index == 15 {
                    check = Instant::now();
                }
            }
        }
    }

    async fn expect_platform(&self, kind: i32) -> Result<DesktopOs, ()> {
        let words = self.read().await?.words();
        if words[0] != kind {
            return Err(());
        }
        DesktopOs::try_from(words[2]).map_err(|_| ())
    }

    async fn send_platform(&self, kind: i32) -> Result<(), ()> {
        let platform = self.attempt.local_platform().ok_or(())? as i32;
        self.write(Frame::try_from([kind, 0, platform, 0, 0]).map_err(|_| ())?)
            .await
    }

    async fn send_control(&self, kind: i32) -> Result<(), ()> {
        self.write(Frame::try_from([kind, 0, 0, 0, 0]).map_err(|_| ())?)
            .await
    }

    fn aad(&self, sending: bool) -> [u8; 22] {
        let mut aad = *b"ssh-mobile-input-v1\0\0\0";
        aad[19..21].copy_from_slice(&self.id.to_be_bytes());
        aad[21] = ((self.opener == StreamOpener::Local) == sending) as u8;
        aad
    }

    async fn write(&self, frame: Frame) -> Result<(), ()> {
        let owner = &self.attempt.owner;
        if !self.binding.valid(&self.state, owner).await {
            return Err(());
        }
        let payload = self
            .state
            .encrypt_application_payload(
                &owner.peer.id,
                &self.binding.session.wire_key(),
                &self.aad(true),
                &frame.encode(),
            )
            .await
            .map_err(|_| ())?;
        if payload.len() > MAX_ENVELOPE {
            return Err(());
        }
        let mut record = Vec::with_capacity(payload.len() + 1);
        record.push(payload.len() as u8);
        record.extend(payload);
        send_stream_with_opener(&self.state, &owner.peer.id, self.opener, self.id, &record)
            .await
            .map_err(|_| ())
    }

    async fn read(&self) -> Result<Frame, ()> {
        let mut length = [0];
        self.read_exact(&mut length).await?;
        let length = length[0] as usize;
        if length == 0 || length > MAX_ENVELOPE {
            return Err(());
        }
        let mut payload = [0; MAX_ENVELOPE];
        self.read_exact(&mut payload[..length]).await?;
        let owner = &self.attempt.owner;
        if !self.binding.valid(&self.state, owner).await {
            return Err(());
        }
        let clear = zeroize::Zeroizing::new(
            self.state
                .decrypt_application_payload(
                    &owner.peer.id,
                    &self.binding.session.wire_key(),
                    &self.aad(false),
                    &payload[..length],
                )
                .await
                .map_err(|_| ())?,
        );
        Frame::decode(&clear).map_err(|_| ())
    }

    async fn read_exact(&self, mut buffer: &mut [u8]) -> Result<(), ()> {
        while !buffer.is_empty() {
            let n = receive_stream_with_opener(
                &self.state,
                &self.attempt.owner.peer.id,
                self.opener,
                self.id,
                buffer,
            )
            .await
            .map_err(|_| ())?;
            if n == 0 {
                return Err(());
            }
            buffer = &mut buffer[n..];
        }
        Ok(())
    }
}
