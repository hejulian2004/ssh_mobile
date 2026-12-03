最新更新时间：2026-12-03

# agent_sandbox_server

运行在每用户独立 gVisor（`runsc`）Sandbox 容器内的纯 Dart AOT 服务，负责宿主云端 AI Agent 运行循环、工作区工具执行、事件日志追记/回放以及客户端回调代理。遵循 [ADR-038](../../docs/adr/ADR-038-cloud-agent-execution.md)。

## 职责

- 复用 `ai_agent_core` 的纯 Dart 契约与 `ToolSecretPolicy`。
- 执行 Sandbox 本地工具：`sandbox.shell`、`sandbox.fs.read/write/list`、`web.fetch`（均受 `/workspace` 边界、超时、输出上限与 SSRF/元数据拦截约束）。
- 通过 `ClientToolProxy` 将 SSH/SFTP/设备等客户端工具回调至客户端执行，离线进入 `awaiting_client`，超时 fail closed。
- 将 run 事件（不含任何密钥）按单调 `seq` 追加写入 `/workspace/.agent/runs/<runId>.log`，支持断线 `ResumeRun(lastSeq)` 回放。
- **BYOK API Key 仅存进程内存**，绝不落盘、绝不写日志；重启后进入 `awaiting_key` 等待 `ProvideKey`。

## Public API

`package:agent_sandbox_server/agent_sandbox_server.dart` 与可执行入口 `bin/server.dart`。

## 验证

```text
dart format --output=none --set-exit-if-changed bin lib test
dart analyze
dart test
```
