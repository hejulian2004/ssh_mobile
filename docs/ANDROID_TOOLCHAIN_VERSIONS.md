> Last updated: 2026-12-11

# Android 工具链与 Flutter 插件版本

[`gradle/android-versions.properties`](../gradle/android-versions.properties)
集中维护 Flutter、随 SDK 分发的 Dart、Gradle、AGP 和 Kotlin 版本。
Android 项目从它读取 AGP 和 Kotlin 版本。Gradle Wrapper 在加载项目配置前启动，
因此各入口的 Wrapper 文件也记录发行包 URL 和官方 SHA-256。
CI 检查 Wrapper、工作流的 Flutter 版本和集中配置是否一致。

根目录的 [`pubspec.lock`](../pubspec.lock) 是整个 Dart Workspace 的插件版本清单。
各成员的 `pubspec.yaml` 声明自身依赖和兼容范围。日常构建从根目录执行
`dart pub get --enforce-lockfile`，再在对应 App 使用 `flutter build … --no-pub`。
独立的 Native SDK 示例保留自己的 [锁文件](../packages/infrastructure/ssh_mobile_network_native/example/pubspec.lock)。

## 更新流程

1. 升级工具链时，更新集中配置、所有第一方 Android Wrapper 和 GitHub Actions 的 Flutter 版本。Gradle 校验和从 [Gradle 发布源](https://services.gradle.org/versions/current) 获取。
2. 升级插件时，在直接依赖它的成员中更新约束，使用 `flutter pub upgrade <包名>` 更新共享锁文件。审查依赖解析结果并将锁文件随改动一同提交。
3. 从仓库根目录运行 `dart run test/tool/android_toolchain_versions_test.dart`，再验证受影响的 Android 构建和功能。

`desktop_drop` 0.8.4 是当前可解析的最高稳定版。0.9.x 要求
`cross_file` 0.4，而当前的 `file_picker` 仍依赖 0.3.x。
`nsd` 和 `share_handler` 保持其最新稳定发行版本，其 Android 插件尚在使用旧的 Kotlin 接入方式。
