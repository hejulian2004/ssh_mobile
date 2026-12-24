> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# agent_sandbox_server

Pure Dart AOT service running inside a per-user gVisor (`runsc`) Sandbox container, hosting the Cloud Agent execution loop, workspace tool execution, append-only/replayable event logs, and client callback proxying. Follows [ADR-038](../../docs/adr/ADR-038-cloud-agent-execution.md).

## Integration Test Deployment

The steps below apply only to isolated test environments. Use a dedicated compute node and database, and avoid granting the gateway or Relay processes access to the Docker socket. Inject all keys, DSNs, and tokens from your deployment secret manager.

1. Prepare Linux Docker, gVisor `runsc`, and an isolated egress network `SANDBOX_EGRESS_NETWORK` on the compute node. Restrict container-to-container, private-network, and metadata access at the network layer, and configure volume quotas at the storage layer. The driver does not create firewalls or storage quotas itself.
2. Build the image from the repository root with `docker build -f apps/agent_sandbox_server/docker/Dockerfile -t ssh-mobile/agent-sandbox:latest .`. From `relay`, build `go build ./cmd/sandbox-orchestrator`. Set `SANDBOX_PROVIDER_BASE_URL` (HTTPS model API base URL) and `ORCHESTRATOR_INTERNAL_TOKEN` for the orchestrator. It listens on `127.0.0.1:8092` by default; place a private HTTPS proxy in front of `/internal/sandboxes` and its subpaths with WebSocket upgrade support.
3. Configure a dedicated MySQL database `agent_control` for the gateway with a restricted account and pass the DSN in `AGENT_MYSQL_DSN`. Configure independent `AGENT_TOKEN_SECRET`, `AGENT_INTERNAL_TOKEN`, `ORCHESTRATOR_URL`, and `ORCHESTRATOR_INTERNAL_TOKEN`. The gateway creates tables on startup and exits on failure.
4. Overlay `docker compose -f compose.yaml -f compose.agent.yaml up -d` onto an existing Compose stack. Caddy proxies `/v3/agent/*` to the gateway. The admin console accesses management APIs behind the Admin session and same-origin checks. The [Full App](../ssh_mobile_full/README.md) uses the corresponding public HTTPS origin.
5. Verify registration, device binding, streaming output, cancellation, and disconnect replay with a test account. Switch back to local mode and confirm no further cloud requests are sent. Use a second account to verify workspace volume and run-ID isolation.

## Current Runtime Scope

- Supports OpenAI Chat Completions streaming text and up to eight sequential tool calls. Models may invoke only enabled workspace directory listing plus client-side SSH commands and SFTP text read/write. Shell, workspace file read/write, and web fetch remain closed to models.
- Events append with monotonically increasing sequence numbers to the workspace volume. API keys remain in memory only. Pending runs waiting for a key can recover; runs interrupted mid-execution without a safe checkpoint fail explicitly to prevent replaying side-effecting tools.
- Control-plane retention policy and the container index currently live in orchestrator memory; automatic deletion defaults to off after restart. Changing an existing container's egress mode requires reconfiguring network isolation and recreating the container on the compute node.
- Before production rollout, verify actual network isolation, volume quotas, database durability, run recovery, and load capacity.

## Public API

`package:agent_sandbox_server/agent_sandbox_server.dart` and executable entry point `bin/server.dart`.

## Validation

```text
dart format --output=none --set-exit-if-changed bin lib test
dart analyze
dart test
```
