//! Radio-scoped discovery, bounded retry and ordered handover to a Direct stream.
use super::{frame::*, owner::Attempt, InputOwner};
use std::{
    net::{IpAddr, Ipv4Addr},
    sync::{Arc, Mutex, Weak},
    time::{Duration, Instant},
};

/// Metadata stays attached to this authenticated radio generation only.
struct State {
    remote: Option<[i32; 2]>,
    addresses: Vec<u64>,
    index: usize,
    due: Instant,
    delay: u64,
    issued: Option<u64>,
    busy: bool,
    request: u16,
    sent: bool,
    received: u16,
}

pub(super) struct Upgrade {
    attempt: Weak<Attempt>,
    initiator: bool,
    nonce: [i32; 2],
    state: Mutex<State>,
}

impl Upgrade {
    /// Bind both encrypted streams using a fresh correlation value per side.
    pub(super) fn new(attempt: &Arc<Attempt>, initiator: bool) -> Arc<Self> {
        Arc::new(Self {
            attempt: Arc::downgrade(attempt),
            initiator,
            nonce: [rand::random::<i32>() | 1, rand::random()],
            state: Mutex::new(State {
                remote: None,
                addresses: vec![],
                index: 0,
                due: Instant::now(),
                delay: 1,
                issued: None,
                busy: false,
                request: 0,
                sent: false,
                received: 0,
            }),
        })
    }

    /// One record per distinct allowed interface, sent only after authentication.
    pub(super) fn advertise(&self, owner: &InputOwner) -> std::vec::IntoIter<Frame> {
        let (port, ips) = owner.advertisements();
        let [a, b] = self.nonce;
        ips.into_iter()
            .filter_map(|ip| {
                Frame::try_from([ADDRESS, a, b, u32::from(ip) as i32, port.into()]).ok()
            })
            .collect::<Vec<_>>()
            .into_iter()
    }

    /// Ignore out-of-scope offers. A peer cannot rotate its nonce or turn a
    /// single interface into an arbitrary port list.
    pub(super) fn observe(&self, owner: &InputOwner, frame: Frame) {
        let [_, a, b, ip, port] = frame.words();
        let address = Ipv4Addr::from(ip as u32);
        if !owner.allows(address.into()) {
            return;
        }
        let mut s = self.state.lock().expect("radio candidates");
        if *s.remote.get_or_insert([a, b]) != [a, b]
            || s.addresses.len() >= 32
            || s.addresses
                .first()
                .is_some_and(|old| *old as u16 != port as u16)
        {
            return;
        }
        let endpoint = ((ip as u32 as u64) << 16) | port as u64;
        if !s.addresses.contains(&endpoint) {
            s.addresses.push(endpoint);
        }
    }

    /// Only the original controller dials. Never race both ends against one
    /// another. Back off after a round while the input path remains usable.
    pub(super) fn next_ticket(&self) -> u64 {
        let Some(attempt) = self.attempt.upgrade() else {
            return 0;
        };
        let mut s = self.state.lock().expect("radio candidates");
        let now = Instant::now();
        if !self.initiator || s.busy || s.addresses.is_empty() || now < s.due {
            return 0;
        }
        if s.index == s.addresses.len() {
            s.index = 0;
            s.due = now + Duration::from_secs(s.delay);
            s.delay = (s.delay * 2).min(30);
            return 0;
        }
        let ticket = ((attempt.serial & 0x7fff) << 48) | s.addresses[s.index];
        s.index += 1;
        s.issued = Some(ticket);
        s.due = now + Duration::from_millis(200);
        ticket
    }

    /// Reserve exactly one stream, bound to the authenticated radio and
    /// (for an outgoing attempt) the last ticket returned to the HTTPS owner.
    pub(super) fn reserve(
        self: &Arc<Self>,
        ticket: Option<u64>,
    ) -> Option<(Arc<Attempt>, Promotion)> {
        let attempt = self.attempt.upgrade()?;
        if !attempt.healthy() || self.initiator != ticket.is_some() {
            return None;
        }
        let mut s = self.state.lock().ok()?;
        let remote = s.remote?;
        if s.busy || s.issued != ticket {
            return None;
        }
        s.issued = None;
        s.busy = true;
        Some((
            attempt,
            Promotion {
                upgrade: self.clone(),
                remote,
                ip: ticket.map(|t| Ipv4Addr::from((t >> 16) as u32).into()),
            },
        ))
    }

    /// Only the radio writer may append this fence after its last input frame.
    pub(super) fn fence(&self) -> Option<Frame> {
        let s = self.state.lock().ok()?;
        if s.sent || s.request == 0 {
            return None;
        }
        Frame::try_from([DRAIN, i32::from(s.request), 0, 0, 0]).ok()
    }

    /// Stop taking new input until the LAN writer owns the same queue.
    pub(super) fn sent(&self) {
        self.state.lock().expect("radio fence").sent = true;
    }

    /// A peer may drain slightly before the local stream handshake finishes.
    pub(super) fn receive_fence(&self, frame: Frame) -> bool {
        let mut s = self.state.lock().expect("radio fence");
        if !s.busy || s.received != 0 {
            return false;
        }
        s.received = frame.words()[1] as u16;
        true
    }

    /// No old-lane input may arrive after the peer's final marker.
    pub(super) fn drained_inbound(&self) -> bool {
        self.state.lock().expect("radio fence").received != 0
    }

    /// A drained radio can disappear while the authenticated LAN stream
    /// delivers the final commit. The bounded stream handshake then owns loss.
    pub(super) fn committing(&self) -> bool {
        let s = self.state.lock().expect("radio promotion");
        s.busy && s.sent && s.request != 0 && s.received == s.request
    }

    /// Hold newly queued events during the short mutual drain.
    pub(super) fn drained_outbound(&self) -> bool {
        self.state.lock().expect("radio fence").sent
    }
}

/// A failed connection attempt before the fence leaves RFCOMM untouched.
pub(super) struct Promotion {
    upgrade: Arc<Upgrade>,
    remote: [i32; 2],
    pub(super) ip: Option<IpAddr>,
}

impl Promotion {
    /// Prove that this authenticated LAN peer received our radio offer.
    pub(super) fn greeting(&self) -> Frame {
        let [a, b] = self.remote;
        Frame::try_from([JOIN, a, b, 0, 0]).expect("radio greeting")
    }

    /// Drain both directions before allowing the LAN writer to consume events.
    pub(super) async fn drain(
        &self,
        attempt: &Attempt,
        id: u16,
        reply: Frame,
    ) -> Result<Frame, ()> {
        let [a, b] = self.upgrade.nonce;
        if reply.words() != [JOIN, a, b, 0, 0] || id == 0 {
            return Err(());
        }
        self.upgrade.state.lock().map_err(|_| ())?.request = id;
        attempt.owner.input_ready.notify_one();
        loop {
            if !attempt.healthy() {
                return Err(());
            }
            {
                let s = self.upgrade.state.lock().map_err(|_| ())?;
                if s.sent && s.received == id {
                    return Frame::try_from([COMMIT, id.into(), 0, 0, 0]).map_err(|_| ());
                }
            }
            tokio::time::sleep(Duration::from_millis(1)).await;
        }
    }
}

impl Drop for Promotion {
    /// On an ambiguous partial handover release pressed keys, never replay them.
    fn drop(&mut self) {
        let interrupted = {
            let mut s = self.upgrade.state.lock().expect("radio promotion");
            s.busy = false;
            s.request != 0 || s.received != 0
        };
        if interrupted {
            if let Some(attempt) = self.upgrade.attempt.upgrade() {
                attempt.owner.bluetooth_close(attempt.serial);
            }
        }
    }
}
