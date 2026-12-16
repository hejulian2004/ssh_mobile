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
        if !(8..=31).contains(&prefix) || !private_unicast(ip) {
            return None;
        }
        Some(Self {
            address,
            mask: u32::MAX << (32 - prefix),
        })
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
        private_unicast(ip)
            && address != self.address
            && address & self.mask == network
            && (self.mask == u32::MAX - 1 || (address != network && address != broadcast))
    }

    /// Report whether `address` is this adapter's own IPv4 address.
    pub fn is_self(self, address: IpAddr) -> bool {
        canonical_v4(address).is_some_and(|ip| u32::from(ip) == self.address)
    }
}

/// One user-configured non-public prefix. This is not an adapter network.
///
/// The prefix must be aligned and lie wholly inside one RFC1918 or RFC6598
/// (`100.64.0.0/10`) class. Public and link-local prefixes stay out of this list.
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
/// An empty adapter list fails closed. Public addresses and this adapter's own
/// address stay rejected even when a configured prefix would otherwise contain them.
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

/// Accept an input peer on the local prefix, inside `allowed`, or at the exact pinned private endpoint.
///
/// `pinned` is the paired device's stored direct address. An empty adapter
/// list fails closed. Public addresses and this adapter's own address stay
/// rejected even when a configured prefix would otherwise contain them.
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

/// True when both ends of a prefix share one RFC1918 or RFC6598 class.
fn same_private_class(start: u32, end: u32) -> bool {
    private_class(start).is_some_and(|class| private_class(end) == Some(class))
}

/// `10`, `100` (RFC6598 `100.64.0.0/10`), `172`, or `192` for standard
/// non-public classes, otherwise none.
fn private_class(ip: u32) -> Option<u8> {
    match ip.to_be_bytes() {
        [10, ..] => Some(10),
        [100, second, ..] if (64..=127).contains(&second) => Some(100),
        [172, second, ..] if (16..=31).contains(&second) => Some(172),
        [192, 168, ..] => Some(192),
        _ => None,
    }
}

/// Private, RFC6598 shared-address (`100.64.0.0/10`), and link-local unicast only.
fn pinned_private_unicast(ip: Ipv4Addr) -> bool {
    !ip.is_unspecified() && !ip.is_broadcast() && !ip.is_multicast() && private_unicast(ip)
}

fn private_unicast(ip: Ipv4Addr) -> bool {
    ip.is_private() || ip.is_link_local() || is_shared_cgnat(ip)
}

/// True when `ip` lies inside RFC6598 shared address space (`100.64.0.0/10`).
fn is_shared_cgnat(ip: Ipv4Addr) -> bool {
    matches!(ip.octets(), [100, second, ..] if (64..=127).contains(&second))
}

fn canonical_v4(address: IpAddr) -> Option<Ipv4Addr> {
    match address {
        IpAddr::V4(ip) => Some(ip),
        IpAddr::V6(ip) => ip.to_ipv4_mapped(),
    }
}
