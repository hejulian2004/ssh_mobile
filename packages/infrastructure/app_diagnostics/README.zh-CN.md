> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# 本地应用诊断（app_diagnostics）

`app_diagnostics` 是面向 App 组合根与开发工具的基础设施适配器。公共入口为 `package:app_diagnostics/app_diagnostics.dart`。仅依赖 Dart SDK 与 `app_core` 公共日志/脱敏契约；不拥有数据库、网络运行时、Telemetry 上报器、业务状态或 Flutter UI。

`DiagnosticFileSink` 实现 Core 的 `LogSink`。`DiagnosticEnvelope` 保留事件时间与可选 trace/event/error 元数据，使用既有 Core 脱敏器过滤文本与属性后输出。`RotatingLogWriter` 同时供 Full App 现有文本日志使用：单文件 5 MiB、保留 3 份轮转、队列上限 2048 条 / 4 MiB、单条上限 64 KiB。失败/丢弃计数可通过健康快照与结构化 sink sidecar 查看。

`DiagnosticConfig.fromEnvironment` 从 Dart defines 或进程环境变量读取 `SSH_MOBILE_LOG_RUN_ID` 与 `SSH_MOBILE_LOG_DIR`。默认关闭且在 release 模式下禁用。Android 会忽略宿主机输出路径，改写至其私有缓存下的 `agent-observability/<run_id>` 目录。

`AppRuntime` 拥有每个 sink，并在借用方停止后等待 `close()`。Core `AppLoggerImpl` 关闭其 sinks；Full App 在释放旧 logger 前显式排空仅限本地的 sinks。查询与进程管理代码保留在仓库工具中，永不作为运行时依赖。

验证：`dart analyze .`、`flutter test --coverage`。
