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

SSH Mobile is a Flutter SSH and SFTP client for Android, iOS, macOS, Windows, and Web.

## Features

- **SSH terminals** with multiple sessions, jump hosts, password and key authentication, host-key verification, and tmux integration.
- **SFTP file management** with uploads, downloads, previews, editing, and favorite paths.
- **Server monitoring** for performance, ports, processes, and services.
- **AI-assisted operations** with OpenAI-compatible providers, streaming chat, and approval-controlled tools.
- **Device sharing** with encrypted file transfers and screen sharing.

For long-running shell sessions, use tmux on the remote server so work can continue when the client disconnects.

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
and branch switches keep the `native/network_core` submodule synced to the
commit pinned by this repository.

Add a server profile in the app to use SSH, SFTP, or monitoring. Configure a model provider to use AI features.

## Documentation

- [Full App](apps/ssh_mobile_full/README.md) and [build scripts](scripts/README.md)
- [Android toolchain and plugin versions](docs/ANDROID_TOOLCHAIN_VERSIONS.md)
- [Relay deployment](relay/README.md) and [admin console](front/README.md)
- [Module architecture](docs/architecture/MODULE_DEPENDENCY.md) and [screen sharing](docs/architecture/WEBRTC_SCREEN_SHARING_ARCHITECTURE.md)
- [Coverage policy](docs/COVERAGE_POLICY.md) and [release checklist](docs/RELEASE_CHECKLIST.md)

## License

Licensed under the [Apache License, Version 2.0](LICENSE). Copyright and
third-party attribution notices (including the vendored MIT-licensed
`third_party/xterm`) are recorded in [NOTICE](NOTICE). For private security
vulnerability reports, see [SECURITY.md](SECURITY.md).
