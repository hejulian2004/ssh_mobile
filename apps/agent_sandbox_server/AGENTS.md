最新更新时间：2026-12-03

# agent_sandbox_server 维护约束

- Scope：Sandbox 内 Agent 运行时、协议帧编解码、工作区工具与客户端回调代理。
- 禁止依赖 Flutter 或客户端 Feature 包；仅依赖 `ai_agent_core`、`app_core` 及纯 Dart 包。
- 安全红线：
  - BYOK `apiKey` 只能驻留内存，严禁写入 `/workspace`、事件日志、stdout/stderr 或错误消息。
  - `sandbox.fs.*` 必须解析 canonical path 并拒绝越出 `/workspace` 或命中 `ToolSecretPolicy.isSuspiciousPath`。
  - `web.fetch` 必须阻断 loopback、RFC1918、链路本地与云元数据地址（`169.254.169.254` 等）。
  - 客户端离线时工具回调与审批必须进入 `awaiting_client` 并超时 fail closed，绝不静默跳过。
- 验证命令：`dart format --output=none --set-exit-if-changed bin lib test`、`dart analyze`、`dart test`。
