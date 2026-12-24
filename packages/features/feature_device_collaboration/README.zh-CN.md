> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# 设备协作（键鼠共享设置页）

桌面端设置路由用于标识控制端与被控端电脑，并配置目标显示器、跨屏边缘位置及快捷键模式。公共入口为 `package:feature_device_collaboration/feature_device_collaboration.dart`。

本 Feature 依赖 Flutter、`app_ui`、`material_ui` 以及 App 注入的端口，不持有数据库或原生句柄。完整客户端负责持久化本机授权，并独立于此路由持有活跃协作会话。对于已授权设备，当 App 启用蓝牙备用时，页面会暴露显式蓝牙配对操作。App 端口负责系统交互并在连接前复核信任状态。路由只接收结果状态，从不接触设备地址或配对码。

在本包目录运行 `flutter analyze --no-pub` 与 `flutter test --no-pub`。
