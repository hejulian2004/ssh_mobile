> 最新更新时间：2026-12-27

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# network_native_service

共享 Infrastructure 包，提供 Network Protocol V2 的 `SessionClient` 实现
（`NativeNetworkService`）、`NetworkProtocolV2Codec`、可选的
`NetworkTracePort` 追踪端口，以及支持自定义存储键名的
`KeyedNetworkIdentityService`。

`apps/ssh_mobile_full` 与 `apps/ssh_mobile_input` 共用同一份实现，避免跨 App
复制网络协议适配与密钥派生逻辑。

## 包契约

- 职责：将 App 持有的 `NetworkCommandGateway` 或 `NativeNetworkRuntime` 适配为
  `network_sdk` 的 `NetworkService` 契约，并提供按调用方键名隔离的
  Ed25519/X25519 身份持久化工具。
- 非目标：App 运行时所有权、Feature 业务逻辑、遥测存储、数据库或硬编码存储键名。
- 公共入口：`package:network_native_service/network_native_service.dart`。
- 依赖：`network_sdk`、`network_transport`、`ssh_mobile_network_native`、`uuid`、
  `cryptography`、`flutter_secure_storage`。
- 生命周期：使用 `fromGateway` 时不拥有 `NetworkRuntime` 或 native handle；
  `dispose()` 仅释放自身订阅和待处理命令表。
- 验证命令：`flutter analyze --no-pub`、`flutter test --no-pub`。
