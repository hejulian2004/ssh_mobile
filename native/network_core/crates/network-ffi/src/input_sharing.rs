//! Opaque desktop leases. Dart owns lifecycle and pinned HTTPS preflight only.

use std::collections::HashMap;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock, Weak};

use network_core::input_sharing::{
    AllowedPrefix, DesktopOs, Edge, InputOwner, InputPeer, Layout, LocalNetwork, Rect, ShortcutMode,
};

use crate::{SshNetRuntime, SshNetRuntimeHandle};

static OWNERS: OnceLock<Mutex<HashMap<u64, Weak<InputOwner>>>> = OnceLock::new();
static NEXT_OWNER: AtomicU64 = AtomicU64::new(1);

fn owners() -> &'static Mutex<HashMap<u64, Weak<InputOwner>>> {
    OWNERS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn with_owner<T>(token: u64, fallback: T, operation: impl FnOnce(&InputOwner) -> T) -> T {
    catch_unwind(AssertUnwindSafe(|| {
        let owner = owners().lock().ok()?.get(&token)?.upgrade()?;
        Some(operation(&owner))
    }))
    .ok()
    .flatten()
    .unwrap_or(fallback)
}

/// # Safety
/// The handle must be a live network runtime. Peer is a readable byte slice
/// of length peer_len. keys points to 64 readable bytes (Ed25519, then X25519).
#[no_mangle]
pub unsafe extern "C" fn ssh_net_input_create(
    handle: SshNetRuntimeHandle,
    peer: *const u8,
    peer_len: usize,
    keys: *const u8,
) -> u64 {
    if handle.is_null() || peer.is_null() || keys.is_null() || !(1..=128).contains(&peer_len) {
        return 0;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let id = std::str::from_utf8(unsafe { std::slice::from_raw_parts(peer, peer_len) }).ok()?;
        let keys = unsafe { std::slice::from_raw_parts(keys, 64) };
        let runtime = unsafe { &*(handle as *const SshNetRuntime) };
        let owner = runtime.runtime.create_input_owner(InputPeer {
            id: id.to_owned(),
            identity_key: keys[..32].try_into().ok()?,
            encryption_key: keys[32..].try_into().ok()?,
        })?;
        let token = NEXT_OWNER
            .fetch_update(Ordering::Relaxed, Ordering::Relaxed, |current| {
                current
                    .checked_add(1)
                    .filter(|next| *next <= i64::MAX as u64)
            })
            .ok()?;
        let mut table = owners().lock().ok()?;
        table.retain(|_, weak| weak.strong_count() != 0);
        table.insert(token, Arc::downgrade(&owner));
        Some(token)
    }))
    .ok()
    .flatten()
    .unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn ssh_net_input_close(owner: u64) {
    with_owner(owner, (), InputOwner::close);
}

#[no_mangle]
pub extern "C" fn ssh_net_input_end(owner: u64) {
    with_owner(owner, (), InputOwner::end_session);
}

#[no_mangle]
pub extern "C" fn ssh_net_input_start(owner: u64) -> bool {
    catch_unwind(|| {
        let instance = owners().lock().ok()?.get(&owner)?.upgrade()?;
        Some(instance.start())
    })
    .ok()
    .flatten()
    .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn ssh_net_input_status(owner: u64) -> i32 {
    with_owner(owner, -1, InputOwner::status)
}

#[no_mangle]
pub extern "C" fn ssh_net_input_local(
    owner: u64,
    kind: i32,
    a: i32,
    b: i32,
    c: i32,
    d: i32,
) -> bool {
    with_owner(owner, false, |owner| owner.local([kind, a, b, c, d]))
}

/// # Safety
/// output points to 5 writable i32 values. Returns true when all are filled.
#[no_mangle]
pub unsafe extern "C" fn ssh_net_input_next(owner: u64, output: *mut i32) -> bool {
    if output.is_null() {
        return false;
    }
    with_owner(owner, false, |owner| {
        let Some(action) = owner.next_action() else {
            return false;
        };
        unsafe { std::ptr::copy_nonoverlapping(action.as_ptr(), output, action.len()) };
        true
    })
}

/// # Safety
/// words is readable for count i32 values. Format: edge, span low/high,
/// shortcut mode, local desktop, selected index, display count, display rects
/// (x/y/w/h), adapter count, adapter IPv4/prefix pairs, extra count, extra
/// network/prefix pairs. An invalid pair fails the whole attach.
#[no_mangle]
pub unsafe extern "C" fn ssh_net_input_attach(owner: u64, words: *const i32, count: usize) -> bool {
    if words.is_null() || !(13..=153).contains(&count) {
        return false;
    }
    with_owner(owner, false, |owner| {
        let words = unsafe { std::slice::from_raw_parts(words, count) };
        let Some((layout, networks, allowed, platform, shortcuts)) = settings(words) else {
            return false;
        };
        owner.attach(layout, networks, allowed, platform, shortcuts)
    })
}

/// Layout, adapter networks, user prefixes, desktop, and shortcut mode.
type AttachSettings = (
    Layout,
    Vec<LocalNetwork>,
    Vec<AllowedPrefix>,
    DesktopOs,
    ShortcutMode,
);

/// Parse adapter networks and the user allowlist. Trailing or short words fail.
fn settings(words: &[i32]) -> Option<AttachSettings> {
    let edge = Edge::try_from(words[0]).ok()?;
    let low = u16::try_from(words[1]).ok()?;
    let high = u16::try_from(words[2]).ok()?;
    let shortcuts = ShortcutMode::try_from(words[3]).ok()?;
    let platform = DesktopOs::try_from(words[4]).ok()?;
    let selected = usize::try_from(words[5]).ok()?;
    let displays = usize::try_from(words[6]).ok()?;
    if !(1..=16).contains(&displays) {
        return None;
    }
    let rect_end = 7 + displays * 4;
    if words.len() < rect_end + 2 {
        return None;
    }
    let rects = words[7..rect_end]
        .chunks_exact(4)
        .map(|rect| Rect::new(rect[0], rect[1], rect[2], rect[3]))
        .collect::<Option<Vec<_>>>()?;
    let adapter_count = usize::try_from(words[rect_end]).ok()?;
    if adapter_count > 32 {
        return None;
    }
    let adapter_end = rect_end + 1 + adapter_count * 2;
    if words.len() < adapter_end + 1 {
        return None;
    }
    let networks = words[rect_end + 1..adapter_end]
        .chunks_exact(2)
        .map(|pair| LocalNetwork::new(pair[0] as u32, u8::try_from(pair[1]).ok()?))
        .collect::<Option<Vec<_>>>()?;
    let extra_count = usize::try_from(words[adapter_end]).ok()?;
    if extra_count > 8 {
        return None;
    }
    let extra_end = adapter_end + 1 + extra_count * 2;
    if words.len() != extra_end {
        return None;
    }
    let allowed = words[adapter_end + 1..extra_end]
        .chunks_exact(2)
        .map(|pair| AllowedPrefix::new(pair[0] as u32, u8::try_from(pair[1]).ok()?))
        .collect::<Option<Vec<_>>>()?;
    Some((
        Layout::new(rects, selected, edge, low, high)?,
        networks,
        allowed,
        platform,
        shortcuts,
    ))
}

/// Claim one radio socket on the attached desktop, returning its generation.
#[no_mangle]
pub extern "C" fn ssh_net_input_bt_open(owner: u64, initiator: bool) -> u64 {
    catch_unwind(|| {
        let instance = owners().lock().ok()?.get(&owner)?.upgrade()?;
        instance.bluetooth_open(initiator)
    })
    .ok()
    .flatten()
    .unwrap_or(0)
}

/// Consume an opaque chunk for the current radio generation.
/// # Safety
/// The source buffer must contain at least count readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ssh_net_input_bt_write(
    owner: u64,
    serial: u64,
    bytes: *const u8,
    count: usize,
) -> bool {
    if bytes.is_null() || !(1..=8192).contains(&count) {
        return false;
    }
    with_owner(owner, false, |instance| {
        instance.bluetooth_write(serial, unsafe { std::slice::from_raw_parts(bytes, count) })
    })
}

/// Return an opaque record, zero for idle or -1 to close the socket.
/// # Safety
/// The destination buffer must contain count writable bytes.
#[no_mangle]
pub unsafe extern "C" fn ssh_net_input_bt_read(
    owner: u64,
    serial: u64,
    bytes: *mut u8,
    count: usize,
) -> i32 {
    if bytes.is_null() || !(1..=8192).contains(&count) {
        return -1;
    }
    with_owner(owner, -1, |instance| {
        instance
            .bluetooth_read(serial, unsafe {
                std::slice::from_raw_parts_mut(bytes, count)
            })
            .map_or(-1, |n| n as i32)
    })
}

/// Release only the generation held by this RFCOMM socket.
#[no_mangle]
pub extern "C" fn ssh_net_input_bt_close(owner: u64, serial: u64) {
    with_owner(owner, (), |instance| instance.bluetooth_close(serial));
}

/// Exchange the local HTTPS port for one transient, authenticated endpoint.
#[no_mangle]
pub extern "C" fn ssh_net_input_lan_candidate(owner: u64, port: u16) -> u64 {
    with_owner(owner, 0, |input| input.lan_candidate(port))
}

/// Only a current ticket can start a direct probe.
#[no_mangle]
pub extern "C" fn ssh_net_input_lan_verified(owner: u64, ticket: u64) -> bool {
    with_owner(owner, false, |input| input.lan_verified(ticket))
}
