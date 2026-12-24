> Last updated: 2026-12-24

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# ai_agent_core

## Cloud Agent V1

The public entry point exports `CloudAgentFrameCodec` and frame types. The wire format uses length prefixing and the [Protobuf definition](../../../protocol/proto/cloud_agent/v1/cloud_agent.proto). Pass `server: true` when decoding server frames; event logs remain JSON. After editing protocol inputs, install `protoc`, `protoc-gen-dart`, and `protoc-gen-go` at the repository root and regenerate both bindings:

```sh
protoc -I protocol/proto/cloud_agent/v1 \
  --dart_out=packages/core/ai_agent_core/lib/src/cloud \
  --go_out=paths=source_relative:relay/internal/agentgw/v1 \
  protocol/proto/cloud_agent/v1/cloud_agent.proto
```

Pure Dart AI Agent core package shared between the Flutter client (`packages/features/feature_ai`) and the Cloud Sandbox Server (`apps/agent_sandbox_server`). Follows [ADR-038](../../../docs/adr/ADR-038-cloud-agent-execution.md).

## Responsibilities

- Owns shared local/cloud Agent execution contracts: `AgentLanguage`, `AgentExecutionTarget`, `AgentRunState`, `AgentTargetSnapshot`, `AgentRunRequest`, `AgentRunControl`, `AgentRunEvent`, and `AgentRunExecutor`.
- Owns pure-Dart LLM runtime and provider abstractions: `LlmCancellationToken`, `LlmTokenUsage`, `LlmApiFormat`, `LlmUrlUtils`, `LlmProviderAdapter`, `LlmProviderRequest`, `LlmProviderResult`, and `encodeBoundedJsonRequest`.
- Owns model profile configuration (`AgentModelProfile`) and the unified redaction policy (`ToolSecretPolicy`).

## Non-goals

- Flutter UI, Drift databases, platform secure storage, concrete SSH/SFTP/device implementations, or network transport.

## Public API

Single public entry point: `package:ai_agent_core/ai_agent_core.dart`. Callers must never import `src/`.

## Dependencies and Lifecycle

- Pure Dart dependencies only: `fixnum`, `http`, `meta`, `protobuf`, and `uuid`. **Must never depend on Flutter, `app_core`, Drift, `ssh_core`, `connection_core`, or any Feature package.**
- Stateless value objects and interfaces; cancellation tokens and execution streams are owned by callers (Route Scope or Sandbox Run Host).

## Validation

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze
dart test
```
