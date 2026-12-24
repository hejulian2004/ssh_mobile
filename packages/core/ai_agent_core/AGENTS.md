最新更新时间：2026-12-24

# ai_agent_core 维护约束

- Scope：客户端与云端 Sandbox 共享的纯 Dart Agent 执行契约、LLM runtime/provider 抽象、模型配置与 `ToolSecretPolicy`。
- 禁止依赖：`package:flutter/*`、`app_core`、`ssh_core`、`connection_core`、`feature_*`、Drift 或任何平台插件（由 `test/architecture_guard_test.dart` 强制守护）。
- 公共 API 只能经由 `package:ai_agent_core/ai_agent_core.dart` 暴露，禁止外部导入 `/src/`。
- 安全约束：
  - `AgentTargetSnapshot` 只保存非敏感目标元数据（id、展示名、主机指纹/标签），严禁包含密码、私钥或 API Key。
  - `ToolSecretPolicy` 的脱敏与阻断规则不得削弱；任何修改须先补失败测试。
  - 单文件不超过 500 行，新生产文件独立单测覆盖率 ≥ 90%。
- 验证命令：`dart format --output=none --set-exit-if-changed lib test`、`dart analyze`、`dart test`。
