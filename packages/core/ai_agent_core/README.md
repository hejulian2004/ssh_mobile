最新更新时间：2026-12-03

# ai_agent_core

纯 Dart 的 AI Agent 核心包，由 Flutter 客户端（`packages/features/feature_ai`）与云端 Sandbox Server（`apps/agent_sandbox_server`，规划中）共享。遵循 [ADR-038](../../../docs/adr/ADR-038-cloud-agent-execution.md)。

## 职责

- 持有本地与云端共享的 Agent 执行契约：`AgentExecutionTarget`、`AgentRunState`、`AgentTargetSnapshot`、`AgentRunRequest`、`AgentRunControl`、`AgentRunEvent`、`AgentRunExecutor`。
- 持有纯 Dart LLM 运行时与 Provider 抽象：`LlmCancellationToken`、`LlmTokenUsage`、`LlmApiFormat`、`LlmUrlUtils`、`LlmProviderAdapter`、`LlmProviderRequest`、`LlmProviderResult`、`encodeBoundedJsonRequest`。
- 持有模型路由配置 `AgentModelProfile` 与统一安全脱敏策略 `ToolSecretPolicy`。

## 不负责

- Flutter UI、Drift 数据库、平台 Secure Storage、SSH/SFTP/设备具体实现或网络传输。

## Public API

唯一公共入口：`package:ai_agent_core/ai_agent_core.dart`。调用方不得导入 `src/`。

## 依赖与生命周期

- 仅依赖纯 Dart 包：`app_core`、`http`、`meta`、`uuid`；**严禁依赖 Flutter、Drift、`ssh_core`、`connection_core` 或任何 Feature 包**。
- 无状态值对象与接口；取消令牌与执行流生命周期由调用方（Route Scope 或 Sandbox Run Host）持有。

## 验证

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze
dart test
```
