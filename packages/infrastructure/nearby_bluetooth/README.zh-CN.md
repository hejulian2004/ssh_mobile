> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# nearby_bluetooth

面向完整客户端的显式前台蓝牙发现平台适配器。Dart 通道交换有界的不透明 GATT 描述符，每个引擎持有一个代次。停止或关闭时会释放订阅、广播、扫描与在途读取。无持久化存储。依赖 Flutter 与平台 BLE API。在本目录运行 `flutter analyze` 与 `flutter test`，并在真实 Android、Windows、iOS 和 macOS 设备上验证发现流程。

Android 与 Windows 额外暴露独立的临时网络通道。完整版适配器持有预约 ID 并过滤系统中断；取消时释放挂起的创建请求；凭据仅保存在内存中。Apple 平台使用手动加入并共享同一套 CoreBluetooth 实现。

编译开关与真机验证矩阵见[完整客户端](../../../apps/ssh_mobile_full/README.zh-CN.md)与 [ADR-039](../../../docs/adr/ADR-039-nearby-sharing.md)。
