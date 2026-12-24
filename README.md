> Last updated: 2026-12-24

<p align="center">
  <img src="apps/ssh_mobile_full/assets/app_icon_1024.png" alt="SSH Mobile icon" width="112" />
</p>

<h1 align="center">SSH Mobile</h1>

<p align="center">
  A cross-platform SSH, SFTP, server monitoring, and AI-assisted operations client for long-running remote sessions
</p>

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/hejulian2004/ssh_mobile/actions/workflows/flutter.yml"><img src="https://github.com/hejulian2004/ssh_mobile/actions/workflows/flutter.yml/badge.svg" alt="Flutter CI" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-Apache_2.0-blue.svg" alt="License: Apache-2.0" /></a>
</p>

SSH Mobile is a Flutter SSH and SFTP client for Android, iOS, macOS, and Windows (with a Web shell for non-native targets).

## Features

- **SSH terminals** with multiple sessions, jump hosts, password and key authentication, host-key verification, tmux integration, Android foreground keep-alive, cancelable verification/launch, and Android Keystore biometric credential protection (API 30+).
- **SFTP & system files** with uploads, downloads, previews, editing, favorite/recent paths, Android SAF document import/export, Apple Files preview/save (including iCloud Drive copies), and read-only macOS Finder File Provider integration for direct SFTP servers.
- **Server monitoring & system administration** for performance metrics, ports, processes, services, alert rules, system administration tools, and Android home-screen monitoring widgets (Jetpack Glance).
- **AI-assisted operations & Cloud Agent** with OpenAI-compatible providers, streaming chat, approval-controlled tools bound to target snapshots, Skills, Playbooks, local RAG retrieval, MCP server integration, and optional Cloud Agent execution via an HTTPS gateway and isolated gVisor sandboxes (SSH credentials remain local).
- **Device sharing & realtime media** with encrypted LAN Quick Share (text, clipboard, and resumable file transfer, plus optional BLE discovery and temporary hotspot behind build flags), peer-to-peer WebRTC screen sharing (Direct QUIC/TCP signaling or Relay fallback, H.264 hardware-first with CPU fallback, annotation, fullscreen/rotation, and Android PiP), and desktop keyboard & mouse sharing.
- **Appearance, Relay & Admin Console** with an optional Liquid Glass visual style (native UIKit `UIGlassEffect` / AppKit `NSGlassEffectView` on OS 26+ with Flutter shader fallback), plus a self-hosted Go Relay/Admin backend and React observability console.

For long-running shell sessions, use tmux on the remote server so work can continue when the client disconnects.

## Desktop Keyboard & Mouse Sharing

Share one keyboard and mouse seamlessly between paired, locally authorized **macOS and Windows** computers from the device chat page, with menu bar and system tray controls.

- **Layout & input:** Configure the target display, shared edge, edge mapping, and polling rate (`125` / `250` / `500` / `1000` Hz, default `1000` Hz). Layout edits sync bidirectionally in mirrored form over encrypted LAN. Supports Mac two-finger scrolling and Windows-to-Mac single-tap Shift (within 500 ms) to send `Control + Space` for input-source switching.
- **LAN-first with optional Bluetooth fallback:** Defaults to LAN-only. Selecting **LAN first** on both desktops enables classic Bluetooth RFCOMM fallback when direct LAN is unavailable, with explicit system pairing from the sharing page or tray. After Bluetooth authentication, both sides exchange allowed-subnet IPv4/HTTPS candidates over the encrypted channel and hand over to Direct LAN (retrying from 1 s up to 30 s) without re-prompting.
- **Background keep-alive & auto-reconnect:** Enabled by default. Keeps the session active when the main window is closed to the menu bar or system tray (preventing macOS App Nap timer throttling) and silently retries after network jitter, Bluetooth drops, sleep/wake, lock/unlock, or display hot-plug using 1 s–15 s jittered exponential backoff with immediate wake on LAN discovery. The sharing page and tray expose reconnecting status plus **Retry Now** and **Stop** actions; manual stop pauses auto-reconnect.
- **Clipboard sync & native drag-and-drop:** Bidirectional ephemeral E2E clipboard sync for plain text (up to 262,144 chars), PNG images (up to 32 MiB), and files. Dragging files across the shared edge creates native macOS/Windows drag promises so file contents only transfer after dropping onto the target desktop, folder, or app (`Esc` cancels; Windows waits up to 60 s per file). Clipboard sync and drag-and-drop require a network connection.
- **Multi-display & lightweight mode:** macOS prioritizes external displays and switches automatically on hot-plug (attempting to restore active sharing within 10 s). On macOS and Windows, lightweight mode defers full-mode modules and databases (preserving active/paused Playbooks) while keeping input sharing active.

See [Full App keyboard & mouse sharing](apps/ssh_mobile_full/README.md#desktop-keyboard--mouse-sharing) and [Device collaboration](packages/features/feature_device_collaboration/README.md) for setup and behavior details.

## Run locally

Install the versions pinned in the [Flutter and Android toolchain file](gradle/android-versions.properties) and [Rust toolchain file](native/network_core/rust-toolchain.toml), along with the target platform's build tools.

```bash
git clone --recursive https://github.com/hejulian2004/ssh_mobile.git
cd ssh_mobile
# If already cloned without --recursive:
# git submodule update --init --recursive
dart pub get --enforce-lockfile
cd apps/ssh_mobile_full
flutter devices
flutter run --no-pub -d <device-id>
```

Optional: run `git config --global submodule.recurse true` once so `git pull`
and branch switches keep the `native/network_core`, `front`, and `relay`
submodules synced to the commits pinned by this repository.

Add a server profile in the app to use SSH, SFTP, or monitoring. Configure a model provider to use AI features. For desktop keyboard & mouse sharing, pair and trust two Windows/macOS computers on the sharing page first.

## Documentation

- [Full App](apps/ssh_mobile_full/README.md), [Device collaboration](packages/features/feature_device_collaboration/README.md), and [build scripts](scripts/README.md)
- [Android toolchain and plugin versions](docs/ANDROID_TOOLCHAIN_VERSIONS.md)
- [Relay deployment](relay/README.md), [admin console](front/README.md), and [Cloud Agent sandbox](apps/agent_sandbox_server/README.md)
- [Module architecture](docs/architecture/MODULE_DEPENDENCY.md), [screen sharing](docs/architecture/WEBRTC_SCREEN_SHARING_ARCHITECTURE.md), and [Cloud Agent architecture](docs/architecture/CLOUD_AGENT_ARCHITECTURE.md)
- [Coverage policy](docs/COVERAGE_POLICY.md) and [release checklist](docs/RELEASE_CHECKLIST.md)

## License

Licensed under the [Apache License, Version 2.0](LICENSE). Copyright and
third-party attribution notices (including the vendored MIT-licensed
`third_party/xterm`) are recorded in [NOTICE](NOTICE). For private security
vulnerability reports, see [SECURITY.md](SECURITY.md).
