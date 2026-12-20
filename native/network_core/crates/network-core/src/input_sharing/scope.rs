use std::net::{IpAddr, Ipv4Addr};

/// One current on-link IPv4 network from a desktop adapter.
#[derive(Clone, Copy)]
pub struct LocalNetwork {
    address: u32,
    mask: u32,
}

impl LocalNetwork {
    pub fn new(address: u32, prefix: u8) -> Option<Self> {
        let ip = Ipv4Addr::from(address);
        if !(8..=32).contains(&prefix) || !routable_adapter_unicast(ip) {
            return None;
        }
        let mask = if prefix == 32 {
            u32::MAX
        } else {
            u32::MAX << (32 - prefix)
        };
        Some(Self { address, mask })
    }

    /// Return this adapter's address, excluding subnet and broadcast addresses.
    pub(super) fn candidate(self) -> Option<Ipv4Addr> {
        let host = self.address & !self.mask;
        (self.mask >= u32::MAX - 1 || (host != 0 && host != !self.mask))
            .then(|| Ipv4Addr::from(self.address))
    }

    pub fn allows(self, address: IpAddr) -> bool {
        let ip = match address {
            IpAddr::V4(ip) => ip,
            IpAddr::V6(ip) => match ip.to_ipv4_mapped() {
                Some(ip) => ip,
                None => return false,
            },
        };
        let address = u32::from(ip);
        let network = self.address & self.mask;
        let broadcast = network | !self.mask;
        routable_adapter_unicast(ip)
            && address != self.address
            && address & self.mask == network
            && (self.mask >= u32::MAX - 1 || (address != network && address != broadcast))
    }

    /// Report whether `address` is this adapter's own IPv4 address.
    pub fn is_self(self, address: IpAddr) -> bool {
        canonical_v4(address).is_some_and(|ip| u32::from(ip) == self.address)
    }
}

/// An explicit IPv4 prefix, independent of the active adapter list.
///
/// Both ends of an aligned prefix must have the same accepted scope tag.
/// Overlay and public unicast ranges are eligible when explicitly configured.
#[derive(Clone, Copy)]
pub struct AllowedPrefix {
    network: u32,
    mask: u32,
}

impl AllowedPrefix {
    /// Build a prefix from a network address and a length of 8..=32.
    pub fn new(network: u32, prefix: u8) -> Option<Self> {
        if !(8..=32).contains(&prefix) {
            return None;
        }
        let mask = u32::MAX << (32 - u32::from(prefix));
        if network & !mask != 0 {
            return None;
        }
        let last = network | !mask;
        if !same_private_class(network, last) {
            return None;
        }
        Some(Self { network, mask })
    }

    /// True when `address` falls inside this prefix, including the network address.
    pub fn contains(self, address: IpAddr) -> bool {
        canonical_v4(address).is_some_and(|ip| u32::from(ip) & self.mask == self.network)
    }
}

/// Accept an input peer on the local prefix or inside `allowed` when no pinned
/// endpoint is stored locally (for example, an inbound cross-subnet peer).
///
/// Requires an active adapter. The configured-prefix fallback excludes
/// the local adapters' own addresses.
pub fn allows_input_address(
    networks: &[LocalNetwork],
    allowed: &[AllowedPrefix],
    address: IpAddr,
) -> bool {
    if networks.is_empty() {
        return false;
    }
    if networks.iter().any(|network| network.allows(address)) {
        return true;
    }
    let Some(address_v4) = canonical_v4(address) else {
        return false;
    };
    let not_self = networks.iter().all(|network| !network.is_self(address));
    not_self
        && allowed
            .iter()
            .any(|prefix| prefix.contains(IpAddr::V4(address_v4)))
}

/// Accept an input peer on the local prefix, inside `allowed`, or at the exact pinned unicast endpoint.
///
/// `pinned` is the paired device's stored direct address. An empty adapter
/// list fails closed. The pinned fallback requires an exact unicast match
/// and rejects the local adapters' own addresses.
pub fn allows_input_endpoint(
    networks: &[LocalNetwork],
    allowed: &[AllowedPrefix],
    address: IpAddr,
    pinned: IpAddr,
) -> bool {
    if allows_input_address(networks, allowed, address) {
        return true;
    }
    if networks.is_empty() {
        return false;
    }
    let Some(address_v4) = canonical_v4(address) else {
        return false;
    };
    let Some(pinned_v4) = canonical_v4(pinned) else {
        return false;
    };
    let not_self = networks.iter().all(|network| !network.is_self(address));
    address_v4 == pinned_v4 && pinned_private_unicast(address_v4) && not_self
}

/// Match the first and last address tags using the same rule as LAN settings.
fn same_private_class(start: u32, end: u32) -> bool {
    private_class(start).is_some_and(|class| private_class(end) == Some(class))
}

/// Scope tag for an allowed unicast prefix; rejects 0/8, loopback 127/8,
/// link-local 169.254/16, and multicast/reserved ranges (>= 224.0.0.0), and
/// assigns separate tags to the RFC 1918 ranges.
fn private_class(ip: u32) -> Option<u16> {
    match ip.to_be_bytes() {
        [0 | 127 | 224..=255, ..] => None,
        [169, 254, ..] => None,
        [10, ..] => Some(1000),
        [172, second, ..] if (16..=31).contains(&second) => Some(1001),
        [172, second, ..] if second < 16 => Some(1002),
        [172, ..] => Some(1003),
        [192, 168, ..] => Some(1004),
        [first, ..] => Some(u16::from(first)),
    }
}

/// Any valid non-loopback, non-multicast, non-unspecified, non-broadcast unicast
/// IPv4 for an already PIN-paired and Ed25519-pinned direct endpoint.
fn pinned_private_unicast(ip: Ipv4Addr) -> bool {
    routable_adapter_unicast(ip)
}

/// True for any unicast IPv4 usable on an active OS network adapter (physical
/// or overlay/TUN), rejecting 0/8, loopback, broadcast, and multicast/reserved.
fn routable_adapter_unicast(ip: Ipv4Addr) -> bool {
    let [first, ..] = ip.octets();
    !ip.is_unspecified()
        && !ip.is_loopback()
        && !ip.is_broadcast()
        && !ip.is_multicast()
        && first != 0
        && first < 224
}

fn canonical_v4(address: IpAddr) -> Option<Ipv4Addr> {
    match address {
        IpAddr::V4(ip) => Some(ip),
        IpAddr::V6(ip) => ip.to_ipv4_mapped(),
    }
}
