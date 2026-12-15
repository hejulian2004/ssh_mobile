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
}

fn private_unicast(ip: Ipv4Addr) -> bool {
    ip.is_private() || ip.is_link_local()
}
