> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# android_server_widgets

仅限 Android 的 Flutter 插件，提供原生服务器监控桌面小组件（AppWidget）及其应用私有最新采样缓存。Full App 将既有 `feature_monitoring` 样本转换为本包的 DTO；Jetpack Glance 直接读取缓存并在无 Flutter Engine 的情况下渲染。

## 职责与公共 API

- Dart 入口：`package:android_server_widgets/android_server_widgets.dart`。`MonitoringWidgetSnapshotV1` 规范化指标与时间戳；`MonitoringWidgetServer` 仅含内部连接 ID 与脱敏展示名称。`MonitoringWidgetPlatform` 由 `ssh_mobile/android_server_widgets` 上的 `MethodChannelMonitoringWidgets` 实现。
- 原生入口：`MonitorSnapshotRepository` 读取单台服务器快照与安全目录；`AndroidServerWidgetsPlugin` 将通道绑定至应用私有 DataStore 存储。
- `ServerMonitorWidgetReceiver` 注册标准 Android AppWidget；`WidgetConfigurationActivity` 从安全原生目录选择服务器；`WidgetInstanceRepository` 独立拥有 `appWidgetId → connectionId` 映射；`WidgetStateMapper` 脱离 Android View 格式化四项指标、状态与绝对采样时间。
- `MonitoringWidgetNavigationChannel` 投递有界冷/热启动导航提示；App 导航前会重新核对当前 Connection 目录。
- 仅依赖 Flutter、Android DataStore 与 Kotlin coroutines，不依赖任何 Feature、Connection Repository、SSH 或 Network SDK，也不会启动采样器、服务、定时器、自动连接或运行时。

## 桌面小组件

从系统小组件选择器添加 SSH Mobile 并选择服务器。目录为空时提示打开 SSH Mobile 添加连接。配置页面默认取消，仅在持久化当前实例并请求首次 Glance 刷新成功后返回成功；取消不会改变实例映射。

默认尺寸为横向长条（3×1 格），也适配 2 行高格子或 130dp 方形，并按实际可用 dp 响应布局。每种形态均展示 CPU、内存、网络总吞吐、磁盘总 I/O 与绝对采样时间；大字号下名称可截断，指标始终保持可见。选择器缩略图与首次刷新前布局复用紧凑预览。

底板将 App 液态玻璃材质转译为 RemoteViews：半透明着色底面、顶部高光、底部内阴影、1dp 细边与 20dp 圆角。RemoteViews 无法采样背景，因此无模糊/折射，着色需保证亮壁纸下清晰可读；API 24 以下使用 `drawable/` 纯色底。数值与状态灯遵循告警色阶（<70% 绿色、≥70% 琥珀色、≥95% 珊瑚红，未知值用中性色与空轨道），并始终附带文字状态。文本按扣除边距后的单元格缩放，空间不足时优先隐藏进度条而非指标或采样时间。Glance 容器超过 10 个子节点会被截断，新增行需置于嵌套容器内。

各实例独立选择服务器。删除实例仅移除其映射，不影响监控或其他实例；导入重置会使旧映射失效，已移除服务器显示明确的移除状态。配置与渲染仅读取安全原生缓存。

点击通过私有原生启动 Activity 打开既有 Flutter 客户端，App 路由宿主等待启动就绪后再次核对 ID（不存在则回首页）。Intent 提示永不启动 SSH、监控或远程操作。未配置或对应服务器已被删除的实例会直接打开该实例的服务器选择页，且仅携带自身 Widget ID。

快照写入成功后，原生调度器显式更新对应服务器的 Glance 实例。纯规划器将普通样本重绘合并为至少 15 秒一次；首次写入、状态/名称变更及删除立即重绘。活跃 Glance 组合会订阅安全的快照与实例映射 Flow（同样应用 15 秒节流，不建轮询定时器），并监听字号与深浅色变化以实时重排，销毁时注销回调。

## 快照与存储契约

Schema V1 包含 `connectionId`、`displayName`、`sampledAt`、CPU/内存百分比、网络/磁盘总字节速率、`effectiveIntervalMs` 与 `status`；每台服务器仅保存一条最新快照，无历史库。目录仅存储 ID 与脱敏展示名称，绝不传入或持久化地址、端口、用户名、凭据、令牌、主机密钥或完整配置。

超出 0–100 的百分比与负数/非有限速率转为未知；非法采样时间清空读数。时间戳使用 UTC 毫秒，读取期过期阈值为 `max(60s, 3 × effectiveInterval)`。`notConfigured`、`notStarted`、`waiting`、`active`、`stopped`、`failed`、`stale` 各自独立区分（5 分钟间隔在 15 分钟内保持有效）。

ID 限 128 位 ASCII 字母/数字/连字符/下划线；展示名脱敏后截断至 48 个 Unicode 码点（App 同时剔除已知主机与用户名）。存储最多 100 台服务器、序列化上限 128 KiB，位于 `applicationContext.noBackupFilesDir/server-monitor-snapshots-v1.bin`（不参与 Android 备份）。损坏/不可读数据安全读作无数据；写入失败显式报错，绝不回退内存。实例映射位于独立文件 `server-monitor-widget-instances-v1.bin`（同样排除备份、上限 100 个实例、仅存 ID）。

每个 App 写入方开启原生会话并发送递增序列号，DataStore 事务拒绝旧会话与乱序写入。完整安全目录会裁剪已移除服务器；配置切换与导入重置使缓存失效。

## 生命周期 Owner

`AppRuntime` 拥有 `MonitoringWidgetAdapter`，在释放监控 Module 前取消监听与目录订阅（不会停止监控）。原生通道协程作用域随 Flutter Engine 销毁；应用级单例 DataStore 随进程释放。

## 验证

在本包目录执行：

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub --coverage
dart run ../../../apps/ssh_mobile_full/tool/check_coverage.dart --minimum=90 --file=coverage/lcov.info --source-root=lib --all-sources --include=lib/src/ --details
```

在 `apps/ssh_mobile_full/android` 目录运行宿主原生 Gradle Wrapper（Windows 使用 `./gradlew.bat`）：

```sh
./gradlew :android_server_widgets:verifyWidgetCoverage --no-daemon --console=plain
```

JVM 测试覆盖规范化、解码、序列化、真实 DataStore 持久化、顺序、失效与存储故障，并强制每个纯 Kotlin 源文件 ≥90% 行覆盖率。绑定 Context/生命周期/Glance RemoteViews/Activity 的平台胶水类须通过 Android 真机验收，不纳入 JVM 行覆盖率门禁。Dart 门禁覆盖 `lib/src/` 下全部实现文件。模拟器验收需核验四项真实指标、时间戳、停止/故障迁移与进程重建；JVM fixture 不代表 Redmi K50/HyperOS 或 vivo X100/OriginOS 真机表现。

### 独立 Android Fixture

Full App 的 `test/android/widget_fixture/WidgetInstrumentation.kt` 针对已安装 debug App 与测试 APK 运行（CI 使用 `:app:assembleDebugAndroidTest` 编译）。要求空的专用 fixture 目录，仅写入测试合成数据，不连接真实服务器：

```sh
adb -s <development-emulator> shell am force-stop com.example.ssh_mobile
adb -s <development-emulator> shell am instrument -w com.example.ssh_mobile.test/com.example.ssh_mobile.test.WidgetInstrumentation
```

测试验证 Provider 发现、配置取消/选择、紧凑/扩展/130dp 大字号/271×104dp 长条/夜间渲染、实例隔离/删除、启动 Activity 及已删除服务器跳转选择器，并在外部缓存输出合成截图。若 instrumentation 崩溃，先恢复模拟器字号/夜间设置；支持 `-e cleanupOnly true` 清理固定 fixture，及 `-e restoreBoundaryOnly true` 校验非法恢复边界。真机测试使用独立包名 `com.example.ssh_mobile.widget_test` 并传 `-e preserveSystemConfiguration true`，不修改设备全局显示设置。
