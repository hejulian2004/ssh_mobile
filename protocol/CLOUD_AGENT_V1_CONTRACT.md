> Last updated: 2026-12-03

# Cloud Agent Protocol V1 — Wire Contract

## 1. Status

DRAFT-FROZEN (Phase 0). Governed by [ADR-038](../docs/adr/ADR-038-cloud-agent-execution.md).
Authoritative wire schema: [`protocol/proto/cloud_agent/v1/cloud_agent.proto`](proto/cloud_agent/v1/cloud_agent.proto) (package `cloud_agent.v1`).

This contract is **completely independent** of `relay.v2` (`protocol/RELAY_V2_CONTRACT.md`).
Cloud Agent traffic never traverses the opaque Relay data plane.

## 2. Transport & Frame Envelope

- Route: `GET /v3/agent/ws` over WSS (`agent-gateway` behind Caddy).
- Auth at HTTP upgrade:
  - `Authorization: Bearer <account_access_token>`
  - `X-Device-Id`, `X-Device-Timestamp`, `X-Device-Nonce`, `X-Device-Proof` (Ed25519 signature over `GET\n/v3/agent/ws\n<ts>\n<nonce>`, ±300s skew, replay-protected nonce).
- Binary frame layout: `[u32 big-endian length][protobuf bytes]`.
  - Exactly one protobuf message per WS binary frame.
  - `length` MUST equal `frame.len() - 4`; violations close the socket with `PROTOCOL_ERROR_CODE_MALFORMED_FRAME`.
  - Max single frame size: **1 MiB** (hard cap; oversize closes with `MALFORMED_FRAME`).
  - `version` MUST be `1` (otherwise `PROTOCOL_ERROR_CODE_UNSUPPORTED_VERSION` and close).
  - Unknown `oneof` tags are ignored for forward compatibility.

## 3. Session Handshake & Heartbeat

1. After upgrade and account/device verification, `agent-gateway` calls `sandbox-orchestrator` (`EnsureSandbox(accountId)`) and establishes the internal WS bridge to the user's Sandbox.
2. Server sends `ServerFrame.ready` first with `account_id`, `sandbox_id`, `heartbeat_interval_s` (default `20`), and `awaiting_client_timeout_s` (default `1800`).
3. Client sends `Ping` at `heartbeat_interval_s`; server replies `Pong`. Two missed heartbeats drop the WS connection without cancelling any in-flight Sandbox run.

## 4. Run Lifecycle & Resume

- **Start**: Client sends `ClientFrame(run_id, run_start)`. `run_id` is client-generated UUID (`run-<uuid>`). Duplicate `run_id` for the same account returns `ProtocolError` or attaches via `ResumeRun`.
- **Sequencing**: Every `ServerFrame` belonging to a run carries a strictly increasing `seq` (starting at `1` per run). Sandbox appends each emitted frame (excluding secrets) to `/workspace/.agent/runs/<run_id>.log`.
- **Resume**: On reconnect, client sends `ClientFrame(run_id, resume_run{chat_id, last_seq})`. Sandbox replays all frames with `seq > last_seq` in order, then streams live frames.
- **Cancel**: Client sends `CancelRun`. Sandbox cancels the active LLM request and in-flight tool execution, emits `RunStateChanged(RUN_STATE_CANCELLED)` and `RunCompleted(final_outcome="cancelled")`.

## 5. Client Tool Callback & Approval Semantics

1. When the Sandbox agent invokes a client-owned tool (SSH, SFTP, monitor, device, WebView, Playbook), Sandbox emits `ClientToolCall` with an immutable `TargetBindingSnapshot`.
2. If the client is offline, Sandbox emits `RunStateChanged(RUN_STATE_AWAITING_CLIENT, deadline_ms)` and pauses tool execution until either the client reconnects and answers or `deadline_ms` expires.
3. On timeout, the tool call fails closed (`timeout awaiting client`); the agent never silently skips or auto-approves the action.
4. On the client, `ClientToolBridge` routes `ClientToolCall` through the **same** `AiToolService` visibility gate, immutable snapshot check, interactive user approval, and `ToolSecretPolicy` redaction before sending `ClientToolResult`.
5. For Sandbox-local tools that still require confirmation (e.g. destructive workspace actions), Sandbox emits `ApprovalRequest` and waits for `ApprovalDecision` with the same `awaiting_client` fail-closed rule.

## 6. Ephemeral BYOK Key Handling

- `RunStart.api_key` and `ProvideKey.api_key` are held **in memory only** inside the Sandbox run object.
- `agent-gateway` forwards the frame without logging or persisting payload bodies.
- Sandbox MUST NOT write `api_key` to `/workspace`, `runs/<run_id>.log`, traces, stdout, or stderr.
- If a Sandbox is stopped/restarted while a run is resumable, Sandbox transitions the run to `RUN_STATE_AWAITING_KEY` and waits for `ProvideKey` before issuing further LLM requests.
