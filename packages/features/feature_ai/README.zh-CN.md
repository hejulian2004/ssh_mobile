> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# feature_ai

## 聊天依赖与页面参数

`AiChatRuntimeFactory` 与 `AiChatViewModel` 共用 `workspace`（存储、剧本、检索和设置）与 `host`（SSH、SFTP 和监控）。工厂通过 `client` 和 `services` 接收可选适配器，视图模型通过 `overrides` 接收替换实现。依赖的生命周期仍由注入方管理。

`LlmChatScreen.presentation` 传递页面激活状态、设置请求、初始文本和历史面板回调。`LlmSettingsScreen.history` 传递模型和连接历史。

## 聊天展示

普通模式展示回复、目标服务器、任务计划和必要的审批与拦截提示。成功完成的计划默认折叠。
通过 `AiSettingsPort.developerMode` 监听应用的开发者模式，开启后展示上下文用量、
运行摘要、工具轨迹和 Token 统计。切换展示模式不会改变会话内容或审批权限。

有草稿时隐藏快捷任务。长按本地用户消息或悬停可编辑，回复的更多菜单提供重新生成和创建分支。
消息列表标出最近一次上下文切换的位置。云端会话和本地分界前的消息不允许编辑重发或重新生成。
分支沿用来源的执行环境和上下文边界，云端授权仍需重新确认。云端输入 `/plan` 时保留草稿并提示切回本地。

宿主可递增 `LlmChatScreen.settingsRequest`，在 AI 页激活且初始会话加载完成后打开模型设置。
每次请求仅处理一次，离开页面会取消未展示的请求。未配置网关时默认折叠云端设置。

## 云端执行

App 通过 `AiChatRuntimeFactory.cloudGateway` 注入可配置的网关。大模型设置页
可独立保存或清空 HTTPS 地址。聊天页监听网关变化，只借用当前运行流。
授权与会话实例绑定，更换网关后需重新确认。切换环境时
在 `ai.db` 的会话记录中保存 `cloudExecution` 和 `contextStart`，版本 1 升级至 2
后原有会话仍在本地执行。云端只发送当前文本和分界之后已有云端回复的文本对，
排除本地检索、附件、摘要和工具记录。重新登录后重新确认共享范围。

单个已绑定主机指纹的目标可显式启用 `run_command`、`sftp_read_text` 和
`sftp_write_text`。目标由本地快照决定，工具调用须经客户端审批。重新打开会话时
从首帧恢复待完成任务，缺少原始授权的回调会失败。

AI chat、Agent、Skills、LLM provider/runtime 和工具编排 Feature。Package 独占
`ai.db`，并通过 App Shell 注入远程命令、文件传输、监控、Playbook、RAG、MCP
等 Core Capability，不直接依赖其他 Feature 的实现。

## 边界

- `AiModule` 是 AI 数据库、Repository、保护端口和日志端口的生命周期 Owner；
  只有进入 AI 路由或明确发起 AI 请求时才打开 `ai.db`、创建 provider/runtime
  和工具注册表。
- `chat/`、`agent/`、`skills/`、`llm/`、`tools/` 和 `data/` 按业务子域拆分，
  不重新聚合为巨型 `ai_service.dart`。
- Tool round 控制器只保留顺序编排和执行/审批状态；可见性/计划门禁、预算审计以及
  provider message/system hint/ledger/trace 的统一结果折叠由独立 collaborator 持有，
  并行与顺序路径不得再复制不同的结果落账规则。
- 聊天、Agent metrics、trace 和消息敏感字段通过 `DriftAiRepository` 写入
  `ai.db`；加密能力由 App Shell 的 `AiTextProtectionPort` 注入，数据库异常
  不静默回退到内存实现。
- 聊天标题只使用本地化“新对话”与本地时间，不从首条用户 prompt 派生副本。
  Route 释放通过 `AiChatViewModel.close()` 先拒绝待审批、取消 LLM 网络请求并等待
  生成 Future 收敛；关闭后不再发布 UI 状态或追加聊天/metrics 写入。
- AI 只消费 `app_core` 的 Capability Contract 和显式 Port；RAG、Playbook、
  MCP 的实现仍由各自 Feature Module 持有。
- App Shell 只能依赖 `package:feature_ai/feature_ai.dart` 或分类公共出口，
  不得引用 Package 的 `src/` 路径。旧 `ai_chat`、`ai_skills` 和 AI service
  路径仅作为迁移期间的兼容边界。
- 公共入口提供 Skills 路由的纯 metadata；App Shell 只聚合路由描述，AI 页面状态仍由
  Route Scope 持有。

## 验证

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze
flutter test
```

## Package contract

- 职责：提供 AI chat、Agent、Skills、LLM provider/runtime、工具编排和 `ai.db`。
- 不负责：SSH、SFTP、RAG、MCP、WebView、日志或设置的具体 App 实现。
- Public API：`package:feature_ai/feature_ai.dart` 及分类公共出口；不得引用 `src/`。
- 依赖：`ai_agent_core`、`app_core`、`app_ui`、`connection_core`、`feature_playbook`、`ssh_core`、
  Flutter/Provider、Drift 和 AI 直接插件。
- 数据库：`AiModule` 独占 `ai.db`，正文/trace/metrics 等敏感字段写入前加密。
- 历史面板通过 `AiStoragePort` 读取会话摘要，按 ID 加载会话正文。正文搜索
  按批读取并解密正文和上下文列，查询结束后仅保留命中的 ID。
- 多智能体协作通过 `MultiAgentRunRequest` 进入 `MultiAgentCoordinatorAdapter.run`。
  策略、模型回调和语言/提示词/取消上下文分开携带，空提示词字段保留内置角色提示词。
- AI 连接设置的部分写入使用 `AiConnectionSettingsUpdate`。未提供的分区不写；
  分区内的 null 保留原值。助手模型和审核模型用空字符串清除。凭据只在
  `AiCredentialUpdate` 中替换，并用 `clearApiKey` / `clearQuarkApiKey` 显式清除。
- 生命周期与资源 Owner：Module 负责数据库/Repository 并阻止初始化迟到复活；Route
  Scope 负责 AI 页面 ViewModel、生成取消/收敛屏障、Stream、Timer 和 Controller；
  AppRuntime 负责注入的 App Ports。
- 测试命令：`dart format --output=none --set-exit-if-changed lib test`、
  `flutter analyze --no-pub`、`flutter test --no-pub`。
