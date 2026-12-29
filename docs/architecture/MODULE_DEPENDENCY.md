最新更新时间：2026-12-27

# 模块依赖审计

本文件记录当前工作区的依赖审计结果。审计对象是根 `pubspec.yaml` 明确列出的
37 个 workspace 成员，依赖边只统计各 Package `dependencies` 中指向另一个
workspace 成员的直接生产依赖。

## 审计命令

```bash
dart run tool/check_module_dependencies.dart
dart run test/tool/module_dependency_check_test.dart
dart run tool/architecture_check.dart
```

当前结果：依赖审计通过，未发现禁止的层级依赖或循环依赖。成员清单与直接
生产依赖以根 `pubspec.yaml` 和顶部审计命令的当前输出为准。

```mermaid
flowchart TD
  App[App Shell / Composition Root]
  Feature[Feature Packages]
  Core[Core Packages]
  Infra[Infrastructure Packages]
  Native[Native Binding]

  App --> Feature
  App --> Core
  App --> Infra
  Feature --> Core
  Feature --> Infra
  Infra --> Core
  Infra --> Native
```

允许 App Shell 组合 Feature、Core 和 Infrastructure。Feature 可以消费公共
Core Contract 或 Infrastructure Capability；Core/Infrastructure 不得反向引用
Feature。Feature 之间默认禁止直接依赖，当前唯一登记的例外是
`feature_ai -> feature_playbook`，AI 只通过 Playbook 的公开
`PlaybookAutomationPort` 能力边界调用它。

## Package 清单与内部依赖

| 层级 | Package | 内部生产依赖 | 边界说明 |
| --- | --- | --- | --- |
| App | `agent_sandbox_server` | `ai_agent_core`, `app_core` | 运行在独立 gVisor 容器内的纯 Dart AOT 云端 Agent Sandbox 服务；不依赖 Flutter 或其他 App/Feature |
| App | `flow_link` | `app_core`, `app_diagnostics`, `app_ui`, `desktop_input_sharing`, `feature_device_collaboration`, `feature_lan_share`, `network_native_service`, `network_sdk`, `network_transport` | Flow Link 独立键鼠共享桌面应用（macOS、Windows、Linux X11 M1）；复用 `desktop_input_sharing` 与 `network_native_service`，仅限局域网直连与蓝牙兜底，禁用 Relay 与无关 Feature |
| App | `ssh_mobile` | `ai_agent_core`, `android_server_widgets`, `app_core`, `app_diagnostics`, `app_notifications`, `app_ui`, `app_ui_liquid_glass`, `connection_core`, `desktop_input_sharing`, `feature_ai`, `feature_connection`, `feature_developer`, `feature_device_collaboration`, `feature_lan_share`, `feature_mcp`, `feature_monitoring`, `feature_playbook`, `feature_rag`, `feature_screen_share`, `feature_sftp`, `feature_system_admin`, `feature_terminal`, `feature_webview`, `nearby_bluetooth`, `network_native_service`, `network_sdk`, `network_transport`, `realtime_media`, `realtime_media_android`, `realtime_media_windows`, `ssh_core`, `ssh_mobile_network_native` | Full App 组合根，负责注入 App Scope 与 Feature Route；screen-share 由 App Shell 组合 `feature_lan_share` 的窄 Port 与 `feature_screen_share` 的业务状态；监控 Widget 由 App 将现有样本与最小安全目录注入原生存储 |
| App | `ssh_mobile_ssh` | `app_core`, `app_diagnostics`, `app_ui`, `connection_core`, `feature_connection`, `feature_terminal`, `ssh_core` | 直接 TCP SSH 组合根；不创建 NetworkRuntime |
| App | `ssh_mobile_network` | `app_core`, `app_diagnostics`, `app_notifications`, `app_ui`, `feature_lan_share`, `network_sdk`, `network_transport` | 网络传输页组合根；加载 LAN Share；不创建 NetworkFacade，不加载 SSH Feature |
| App | `ssh_mobile_terminal` | `app_core`, `app_diagnostics`, `app_ui`, `connection_core`, `feature_terminal`, `network_transport`, `ssh_core` | Terminal-only 组合根；不加载 Connection editor Feature |
| Core | `ai_agent_core` | `app_core` | 纯 Dart Agent 执行契约与 LLM 运行时，由 `feature_ai` 与 `agent_sandbox_server` 共享 |
| Core | `app_core` | 无 | 生命周期、日志和公共能力契约 |
| Core | `app_ui` | 无 | 共享主题、响应式指标和通用 UI |
| Core | `app_ui_liquid_glass` | `app_ui` | 可选液态玻璃视觉皮肤，通过 `AppSurfaceStyle` 接缝替换表面层，不改变交互结构 |
| Core | `connection_core` | `app_core` | Connection 模型、Repository、数据库和凭据契约 |
| Feature | `feature_ai` | `ai_agent_core`, `app_core`, `app_ui`, `connection_core`, `feature_playbook`, `ssh_core` | AI 通过公开 Playbook Automation Capability 调用 Playbook，并共享 `ai_agent_core` 纯 Dart 契约 |
| Feature | `feature_connection` | `app_core`, `app_ui`, `connection_core` | Connection 编辑器和路由状态 |
| Feature | `feature_developer` | `app_core`, `app_ui` | Developer Log、诊断和浮动面板 |
| Feature | `feature_device_collaboration` | `app_ui` | 键鼠共享的布局、快捷键模式和授权页；局域网信任、授权存储、原生输入和网络生命周期留在各自 Owner |
| Feature | `feature_lan_share` | `app_core`, `app_ui`, `network_sdk` | LAN Control V2 只消费公共 Network SDK 契约；App Shell 把 `NetworkRuntime` 收成 `LanShareNetworkRuntimePort` 后注入。Feature 不创建 native socket/FFI/runtime，也不依赖 `network_transport` |
| Feature | `feature_screen_share` | `network_sdk` | 只拥有 consent/business state、source metadata 和 opaque media port；Realtime session、provisional binding、native media、route 和 presenter 由 App/platform owner 管理 |
| Feature | `feature_mcp` | `app_core`, `app_ui` | MCP 服务、审批和活动记录 |
| Feature | `feature_monitoring` | `app_core`, `connection_core`, `ssh_core` | 监控业务代码不依赖共享 UI；展示由调用方组合 |
| Feature | `feature_playbook` | `app_core`, `app_ui`, `connection_core`, `ssh_core` | Playbook 执行、审批和运行记录 |
| Feature | `feature_rag` | `app_core`, `app_ui` | RAG 检索、元数据和有界缓存 |
| Feature | `feature_sftp` | `app_core`, `app_ui`, `ssh_core` | SFTP 路由、路径记录和 SSH 能力 |
| Feature | `feature_system_admin` | `app_core`, `app_ui`, `connection_core`, `ssh_core` | 系统管理路由和管理命令 |
| Feature | `feature_terminal` | `app_core`, `app_ui`, `ssh_core` | Terminal UI、路由状态和历史记录 |
| Feature | `feature_webview` | `app_core`, `app_ui` | WebView 会话与安全策略 |
| Infrastructure | `app_diagnostics` | `app_core` | 本地结构化诊断输出；只依赖 app_core 公开契约，Feature 不导入该包 |
| Infrastructure | `app_notifications` | 无 | Android 与 Windows 系统通知适配；不依赖 Feature，不保存聊天正文或文件路径 |
| Infrastructure | `android_server_widgets` | 无 | Android-only Flutter Plugin；Glance 读取安全目录、最新快照与独立实例映射；原生配置/点击只输出导航提示，不依赖 Feature、Connection Repository 或 SSH/Network SDK |
| Infrastructure | `desktop_input_sharing` | `app_diagnostics`, `network_transport` | 跨平台桌面键鼠共享插件（macOS、Windows、Linux X11 M1）及 UI 无关协调、保活、剪贴板同步与本地日志运行时；不依赖任何 Feature |
| Infrastructure | `network_native_service` | `network_sdk`, `network_transport`, `ssh_mobile_network_native` | 共享 Network Protocol V2 `NativeNetworkService`、编解码器、可选 `NetworkTracePort` 与参数化 `KeyedNetworkIdentityService` |
| Infrastructure | `network_transport` | `app_core`, `ssh_mobile_network_native` | App Scope 网络门面和 Native handle 适配器 |
| Infrastructure | `nearby_bluetooth` | 无 | Full App 按需注入前台 BLE 发现和临时热点，Feature 只依赖自己的可选 Port |
| Infrastructure | `network_sdk` | 无 | Flutter 层 Bootstrap、鉴权 API、Session、事件流客户端及注入式 JSON 适配 |
| Infrastructure | `realtime_media` | 无 | 不透明屏幕媒体端点的 Dart 生命周期契约；不拥有 Runtime、采集、编解码或渲染实现 |
| Infrastructure | `realtime_media_android` | `realtime_media` | Android MediaProjection、MediaCodec 和 SurfaceTexture 的平台适配；Dart 只看见 `realtime_media` 契约 |
| Infrastructure | `realtime_media_windows` | `realtime_media` | Windows 采集/编解码/渲染的平台适配边界；native owner 实现仍由平台插件负责 |
| Infrastructure | `ssh_core` | `app_core`, `connection_core` | SSH Session、Pool、Client 和 Host Key 契约 |
| Infrastructure | `ssh_mobile_network_native` | 无 | Dart/FFI Native 网络绑定 |

## 规则与后续维护

- `business-forward-dependency`：Feature 的 workspace 生产依赖必须落在
  `businessDomainForwardDependencies`，且不得依赖 `dartssh2` 或
  `ssh_mobile_network_native`。同一层可以扇出到多个已登记模块，不能跳到下一层实现。
- `feature-to-feature`：Feature 依赖另一 Feature 必须命中
  `architectureAllowlist`，并说明公共 Contract/Capability 边界。
- `lower-layer-to-feature`：Core 或 Infrastructure 依赖 Feature 时失败。
- `dependency-cycle`：任意 workspace 内部生产依赖环时失败。
- `cross-package-src`：跨 Package 导入 `/src/` 由
  `tool/architecture_check.dart` 单独守卫，本工具不重复解析源码。
- Step 32 还清理了两条经过源码审计确认未使用的 manifest 边：
  `feature_monitoring -> app_ui` 和
  `ssh_mobile_terminal -> feature_connection`。

PR74 的依赖边仍是 App Shell → LAN/Screen-share Feature；LAN 不得反向依赖
`feature_screen_share`。LAN 的 screen-share secondary action、incoming trust
capability 和 App coordinator 通过公开 `LanShareScreenSharePort` 组合。

新增或移动 Package 时，必须先更新根 workspace，再运行本文件顶部的三个命令；
如果新增 Feature 之间的公共能力，优先新增 Core/Capability 边界，只有经过架构
评审后才能加入 Allowlist。

## Local diagnostics dependency

App composition roots and development tools depend on app_diagnostics (Infrastructure), which depends only on public app_core contracts. Features keep their existing AppLogger injection and do not import the output package. No runtime depends on query tools or Skill files.
