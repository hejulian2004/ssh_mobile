> 最新更新时间：2026-12-27

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# Flow Link（`apps/flow_link`）

独立的跨平台桌面键鼠共享应用，支持 macOS、Windows 与 Linux（X11 M1）。复用
LAN Control V2 发现、双向 PIN 配对、TLS 指纹校验、应用层 E2EE 与 Rust
`ssh_net_input_*` C ABI，可与其它 Flow Link 实例以及完整版
`apps/ssh_mobile_full` 互通。

本应用不包含 SSH、终端、连接管理、SFTP、AI、RAG、MCP、监控、WebView、聊天、
文件传输页、Web Share 与屏幕共享。

## 包契约

- 职责：Flow Link 组合根与极简桌面控制台（已配对/附近设备列表、双向 PIN 配对、
  `CollaborationPage`、托盘保活与独立设置）。
- 非目标：SSH、聊天、文件管理器、Web Share、扫码、投屏、AI，或与
  `ssh_mobile_full` 共享安全存储键名。
- 公共入口：`InputAppRuntime` 与应用入口（`lib/main.dart`）。
- 依赖：`app_core`、`app_diagnostics`、`app_ui`、`desktop_input_sharing`、
  `feature_device_collaboration`、`feature_lan_share`、
  `network_native_service`、`network_sdk`、`network_transport`。
- 数据库：`LanShareModule` 独占独立 `lan_share.db`；生产打开失败不回退内存。
- 存储隔离：全部键名使用 `flow_link_*_v1` / `flow_link.*` 前缀，可与完整版并存。
- 生命周期：`InputAppRuntime` 拥有 logger、`NetworkRuntime`、`NetworkFacade`、
  `LanShareModule` 与键鼠协调器；关窗隐藏至托盘，退出时按逆序释放。
- 验证：`flutter pub deps`、`flutter analyze --no-pub`、`flutter test --no-pub`。
