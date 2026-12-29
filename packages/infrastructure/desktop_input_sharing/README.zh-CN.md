> 最新更新时间：2026-12-27

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# desktop_input_sharing

跨平台桌面端键鼠共享 Flutter 插件与 UI 无关的 Dart 运行时，覆盖 macOS、
Windows 与 Linux（X11 M1）。

`apps/ssh_mobile_full` 与 `apps/ssh_mobile_input` 均通过本包公共入口复用同一
套原生实现与协调状态机，并在各自 App Shell 中完成与
`feature_device_collaboration`、`feature_lan_share` 的适配。

## 平台支持

- **macOS**：`CGEventTap` 捕获/注入、多屏拓扑、剪贴板（文本/图片/文件）、延迟
  拖拽文件承诺、蓝牙 RFCOMM 兜底与菜单栏托盘保活（宿主 App 须关闭沙盒）。
- **Windows**：钩子捕获与 `SendInput` 注入、剪贴板、边缘拖拽文件承诺、蓝牙
  RFCOMM 兜底与通过 `TopLevelWindowProcDelegate` 管理的系统托盘保活。
- **Linux（X11 M1）**：`XInput2`/`XTest` 捕获与注入、`XRandR` 多屏枚举、GTK
  剪贴板（文本/图片/文件 URI）、AppIndicator 托盘图标，并预留
  `LinuxInputBackend` 接口供后续扩展 Wayland；M2 补齐 XDND 拖拽与 BlueZ 兜底。

## 包契约

- 职责：原生捕获/注入/剪贴板/拖拽/托盘插件，以及 UI 无关的授权存储、会话协调、
  保活重连、剪贴板同步与有界本地时序日志。
- 非目标：局域网发现、PIN 配对、信任库、UI 页面或任何 Feature 依赖。
- 公共入口：`package:desktop_input_sharing/desktop_input_sharing.dart`。
- 依赖：`app_diagnostics`、`network_transport`、`flutter`、
  `flutter_secure_storage`、`shared_preferences`、`path`、`path_provider`。
- 生命周期：调用方持有 `InputSharingCoordinator` 与
  `DesktopInputSharingClipboard`，并在退出时调用 `close()`。
- 验证命令：`flutter analyze --no-pub`、`flutter test --no-pub`。
