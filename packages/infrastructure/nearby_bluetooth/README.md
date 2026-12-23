> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# nearby_bluetooth

Full App platform adapter for explicit foreground discovery. The Dart channel exchanges
bounded opaque GATT descriptors. It owns one generation per engine. Stop or close
releases subscriptions, advertising, scans and pending reads. No persistent storage.
Depends on Flutter and platform BLE APIs. Run flutter analyze and flutter test here,
then check discovery with real Android, Windows, iOS and macOS devices.

Android and Windows additionally expose a separate temporary network channel.
The Full adapter owns the reservation id and filters system interruptions.
Release pending creation on cancellation. Keep credentials in memory only.
The Apple platforms use manual joins and share one CoreBluetooth implementation.

For build flags and the physical-device matrix, see
[Full App](../../../apps/ssh_mobile_full/README.md) and
[ADR-039](../../../docs/adr/ADR-039-nearby-sharing.md).
