use crate::{
    input_sharing::{
        ssh_net_input_attach, ssh_net_input_create, ssh_net_input_end, ssh_net_input_local,
        ssh_net_input_next, ssh_net_input_start, ssh_net_input_status,
    },
    ssh_net_runtime_create, ssh_net_runtime_destroy, ssh_net_runtime_start, ssh_net_runtime_stop,
};

#[test]
fn opaque_input_owner_is_exclusive_validated_and_revoked_on_runtime_stop() {
    let mut runtime = std::ptr::null_mut();
    let peer = b"test-paired-desktop";
    let keys = [3u8; 64];
    let settings = [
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
        192_168_001_u32 as i32,
        24,
        0,
    ];
    let public_extra = [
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
        0x01010100_u32 as i32,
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
        0xc0a80109_u32 as i32,
        24,
        1,
        0xac100000_u32 as i32,
        12,
    ];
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
        assert!(!ssh_net_input_attach(
            owner,
            settings.as_ptr(),
            settings.len()
        ));
        assert!(!ssh_net_input_attach(
            owner,
            public_extra.as_ptr(),
            public_extra.len()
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
