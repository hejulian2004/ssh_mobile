> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_screen_share

This package provides the business-facing screen-share consent state machine.
It consumes typed `network_sdk` consent metadata and an injected opaque media
port. Native capture, H.264, WebRTC endpoints, GPU surfaces and textures stay
owned by the App/platform adapters.

The package is intentionally usable before a platform owner is available: a
request can remain pending, and all platform failures become a terminal typed
Feature state without a byte or native handle crossing the boundary.

Annotation is a separate in-memory model. The receiver draws; a sender-only
session only displays peer marks. A closed transport disables the pen and
clears marks without ending consent. Coordinates are normalized to the capture
frame and are not logged or stored.

## PR74 product flow

The App Shell enters this Feature from a trusted LAN peer action or the global
incoming-request host. The Feature receives typed consent metadata, pure
`ScreenShareSourceOption` metadata when source selection is needed, and an
opaque `ScreenShareMediaPort`. It does not create or claim a `RealtimeSession`;
the App Shell owns session/route lifecycle and native provisional-offer claim.

The sender sends `REQUEST` before transport `Connected`, and starts capture only
after remote `ACCEPT`, native readiness, and the current generation all match.
The receiver seeds the exact original `REQUEST` once after a successful native
claim, sends `ACCEPT` immediately, and starts viewing only after the same media
gate. `compareScreenShareIntents` is the public pure comparator used by App
arbitration; the Feature controller still owns consent construction, revisions,
freshness, and business state.
Replies cap their deadline at both the original request expiry and the local
protocol lifetime limit. Small allowed clock skew cannot make an acceptance,
rejection or cancellation exceed the SDK's lifetime limit; expired actions and
oversized requests remain invalid.

Request expiry limits pending consent only. A timely acceptance cancels that
timer, including while native media readiness or system recording consent is
pending. Active sharing ends through stop/cancel, transport loss, or media
failure. A later CANCEL carries a fresh bounded action lifetime with the same
operation/session identity and the next author revision. Duplicate readiness
values do not invalidate an in-flight media start; a genuine readiness change
still compensates stale completion.
Fatal media failures retain the local failed state, stop the borrowed active
media operation, and send a fresh CANCEL to end the peer's viewer/capture.
Repeated terminal events do not send another action or resurrect the operation.

Media readiness changes invalidate in-flight media work without invalidating
a pending consent result. Cancellation, expiry, and replacement still prevent
a late acceptance from starting a stale viewer.
