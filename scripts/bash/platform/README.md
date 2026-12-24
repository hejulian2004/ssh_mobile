> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# Bash platform scripts

This mirrored category is reserved for platform-specific Bash tasks. Current
Windows toolchain and MSI packaging scripts live under `powershell/platform/`.

- `sync_and_debug_desktop.sh`: syncs local macOS changes to a remote Windows
  checkout over SSH+Git (default `vcc-h`, `D:\coding\ssh_mobile`), builds macOS
  and Windows desktop apps in parallel, and optionally launches them or probes
  cross-subnet connectivity (`--launch`, `--probe`).
