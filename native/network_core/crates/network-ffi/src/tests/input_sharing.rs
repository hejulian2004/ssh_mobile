//! Desktop input FFI validates network settings and owns one lease per runtime.
use crate::{
    input_sharing::{
        ssh_net_input_attach, ssh_net_input_create, ssh_net_input_end, ssh_net_input_local,
        ssh_net_input_next, ssh_net_input_start, ssh_net_input_status,
    },
    ssh_net_runtime_create, ssh_net_runtime_destroy, ssh_net_runtime_start, ssh_net_runtime_stop,
};

/// Reject invalid adapters and CIDRs before attaching a valid mixed scope.
#[test]
fn opaque_input_owner_is_exclusive_validated_and_revoked_on_runtime_stop() {
    let mut runtime = std::ptr::null_mut();
    let peer = b"test-paired-desktop";
    let keys = [3u8; 64];
    let loopback_adapter = [
        1,
        0,
        65535,
        0,
        1,
        0,
        1,
        0,
        0,
        1920,
        1080,
        1,
        0x7f00_0001,
        24,
        0,
    ];
    let multicast_extra = [
        1,
        0,
        65535,
        0,
        1,
        0,
        1,
        0,
        0,
        1920,
        1080,
        1,
        0xc0a80109_u32 as i32,
        24,
        1,
        0xe000_0000_u32 as i32,
        24,
    ];
    let configured = [
        1,
        0,
        65535,
        0,
        1,
        0,
        1,
        0,
        0,
        1920,
        1080,
        1,
        // Active unicast adapters and explicit prefixes may use public space.
        192_168_001_u32 as i32,
        24,
        2,
        0xac100000_u32 as i32,
        12,
        0x0101_0100,
        24,
    ];
    // A single invalid prefix rejects the entire list, including valid entries.
    let mut unaligned = configured;
    unaligned[17] |= 1;
    unsafe {
        assert_eq!(ssh_net_runtime_create(&mut runtime), 0);
        assert_eq!(
            ssh_net_input_create(runtime, peer.as_ptr(), peer.len(), keys.as_ptr()),
            0
        );
        assert_eq!(ssh_net_runtime_start(runtime), 0);
        let owner = ssh_net_input_create(runtime, peer.as_ptr(), peer.len(), keys.as_ptr());
        assert_ne!(owner, 0);
        assert_eq!(
            ssh_net_input_create(runtime, peer.as_ptr(), peer.len(), keys.as_ptr()),
            0
        );
        assert_eq!(ssh_net_input_status(owner), 0);
        assert_eq!(
            crate::input_sharing::ssh_net_input_lan_candidate(owner, 12345),
            0
        );
        assert!(!crate::input_sharing::ssh_net_input_lan_verified(owner, 42));
        assert!(!ssh_net_input_attach(
            owner,
            loopback_adapter.as_ptr(),
            loopback_adapter.len()
        ));
        assert!(!ssh_net_input_attach(
            owner,
            multicast_extra.as_ptr(),
            multicast_extra.len()
        ));
        assert!(!ssh_net_input_attach(
            owner,
            unaligned.as_ptr(),
            unaligned.len()
        ));
        assert!(ssh_net_input_attach(
            owner,
            configured.as_ptr(),
            configured.len()
        ));
        assert!(!ssh_net_input_attach(
            owner,
            configured.as_ptr(),
            configured.len()
        ));
        assert!(!ssh_net_input_local(owner, 10, 4, 1, 0, 0));
        assert_eq!(ssh_net_input_status(owner), 1);
        // A stale or missing radio handle must not deliver anything.
        use crate::input_sharing::{
            ssh_net_input_bt_close, ssh_net_input_bt_open, ssh_net_input_bt_read,
            ssh_net_input_bt_write,
        };
        let mut data = [0u8; 8192];
        assert_eq!(ssh_net_input_bt_open(0, true), 0);
        assert_eq!(
            ssh_net_input_bt_read(owner, 1, data.as_mut_ptr(), data.len()),
            -1
        );
        assert!(!ssh_net_input_bt_write(owner, 1, data.as_ptr(), data.len()));
        assert!(!ssh_net_input_bt_write(owner, 1, std::ptr::null(), 1));
        ssh_net_input_bt_close(owner, 1);
        assert!(ssh_net_input_start(owner));
        ssh_net_input_end(owner);
        let mut action = [0; 5];
        assert!(ssh_net_input_next(owner, action.as_mut_ptr()));
        assert_eq!(action[0], 6);
        assert_eq!(ssh_net_runtime_stop(runtime), 0);
        assert_eq!(ssh_net_input_status(owner), -1);
        assert_eq!(ssh_net_runtime_destroy(runtime), 0);
        assert_eq!(ssh_net_input_status(owner), -1);
    }
}
