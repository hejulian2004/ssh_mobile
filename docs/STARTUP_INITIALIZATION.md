> 最新更新时间：2026-12-23

# 应用启动按需初始化架构 (On-demand Startup Initialization Architecture)

## 概述
为了大幅提升应用冷启动速度，降低 CPU/内存占用并减少未访问功能引起的后台 I/O 和网络开销，应用采用了**按需初始化架构（On-demand Initialization Architecture）**。

## 架构要点

### 1. 核心 Bootstrap (`AppBootstrapCoordinator`)
- `main()` 仅委托给 `AppBootstrap.run()`；`AppRuntimeFactory` 创建唯一的 App Scope 服务，`AppRuntime` 负责其生命周期，并发起 `AppBootstrapCoordinator.ensureBootstrap()`。
- `AppBootstrapCoordinator` 仅装载核心偏好（语言、主题、色板、SFTP 限制等）；Feature/Module Repository 按各自 Owner 惰性初始化，不再由统一存储门面承载。
- MCP Token 生成与平台设备名获取仍按具体功能触发；Network V2 的 App-owned
  `NetworkIdentityBundle` 由 AppRuntime composition root 的 `AppNetworkResources`
  在首次网络动作时加载/创建，并 single-flight 配置共享 `NetworkRuntime`/`NetworkFacade`；
  启动和事件订阅不触发密钥或原生句柄创建，LAN/SSH/Realtime 仍共享唯一 Owner。
- `AppBootstrap` 先挂载不依赖 Runtime 的轻量首帧壳，再异步等待完整
  `AppRuntimeFactory` 装配；Runtime 提交后在启动壳下挂载 `SshMobileApp`。这样数据库、Secure
  Storage、native capability 和 Telemetry 的启动 I/O 不会让 Android 原生 LaunchTheme
  长时间停留在黑屏；装配失败只显示不泄漏异常细节的启动失败态。
- 生产路径同步挂载轻量启动壳，再在后续 microtask 开始 Runtime 装配，不等待
  首帧 post-frame 或 rasterization；必要的异步 I/O 与首帧绘制重叠。同步重计算
  不应进入装配入口：网络能力按需初始化，密钥和 TLS 证书生成使用工作 isolate。
  启动壳显示应用标识与单个加载动画，不依赖 Runtime。
- Network Identity 的 Ed25519/X25519 安全存储读取并行执行，两个读取全部收敛后才
  在工作 isolate 派生密钥，再回平台 isolate 持久化；缓存、single-flight、读取失败
  重试和畸形密钥 fail-closed 保持不变。TLS 首次证书生成也使用工作 isolate。
- Android 已持久化 `powerGuideSeen` 时直接显示首页，不再为跳过电源引导等待一次
  post-frame 检查；首次引导仍保留系统状态查询与超时处理，查询期间也显示应用标识，
  避免 Runtime 交接后再次只显示转圈。
- 启动壳的同一个 Logo/动画保留到 `StartupScreen` 确认首页或电源引导就绪后才移除；
  Runtime 交接期间通过稳定的 Widget key 保留动画状态。准备中的 App 使用 Offstage
  隐藏并暂停其 Ticker，继续异步加载和电源状态查询，不显示或运行第二段加载动画。
- 启动页始终使用白底浅色 SVG Logo，不受用户深色主题影响；Logo 保持正方形和
  等比缩放，适配安全区、小窗口、横屏与大字号。Android 原生启动页同步白底，
  Android 12 的系统图标掩码额外保留内边距。

### 2. ConnectionViewModel 与 SshService 解耦 (`ConnectionRuntimeActions`)
- `ConnectionViewModel` 构造函数仅依赖 `ConnectionRepository`。
- `SshService`、`SftpService`、`PerformanceMonitorService` 改为通过 `ConnectionRuntimeActions` 惰性工厂访问。
- `SshService` 构造函数保持轻量，不直接启动后台事件监听与 tmux 会话恢复；通过 `ensureInitialized()` 按需初始化。

### 3. Feature Scope 隔离
- `SystemAdminFeatureScope` 在页面路由层级为模块提供局部 ViewModel 作用域。
- `SftpViewModel` 自 2026-08-03 起由应用根提供（SFTP 页、编辑/查看路由与设置路由共享一个稳定实例）；页面级 `SftpFeatureScope` 已移除。
- 根级 `MultiProvider` 不再放置未访问页面的重型 ViewModel。
- 移除了 Home 页切换时 SFTP 对 `SystemAdminViewModel` 的跨模块强行读取。

### 4. LAN 后台接收器分离 (`LanReceiverCoordinator`)
- `LanReceiverCoordinator` 管理全局 HTTPS 接收端口、mDNS 广播及配对邀请处理。
  Full App 在首次进入快传页面时激活接收，之后保持 App Scope 接收生命周期。
  全局配对宿主仅订阅事件，不主动初始化；遥测通过 `ensureRelayEnrollment()` 独立
  检查持久化 enrollment，不创建接收器、网络密钥或 TLS。
- Coordinator 只借用 AppRuntime 按需配置的共享 NetworkFacade；激活、停用和重新激活
  只改变 LAN HTTP/Discovery/Transfer 资源与订阅，不 start/stop/reconfigure native
  NetworkRuntime。显式 unpair 才触发 `removePeer`，网络离线不会删除 Trust。
- `LanShareFeatureScope` 按需取得 Coordinator 持有的唯一共享 `LanShareViewModel`，主页面、全局配对路由与聊天路由复用同一底层运行时，不会重复绑定端口。
- `LanShareViewModel` 仅在用户进入 LAN Share 页面或收到配对邀请时创建，主动扫描与历史记录数据库 watch 不进入核心启动路径。

### 5. MCP 工具图惰性构造 (`LazyAiToolExecutor`)
- `McpServerController` 在已启用模式下自动监听端口，但注入 `LazyAiToolExecutor` 代理。
- 首次收到 `tools/list` 或 `tools/call` JSON-RPC 请求时，才首次触发全量 `AiToolService` 依赖图及底层服务的构造。

### 6. 条件生命周期与导入刷新
- 移除首帧后固定 900ms 的全局后台服务预热 Timer。
- 规范配置导入（Import）回调，等待所有已注册系统的异步刷新完成后才返回。

### 7. Runtime initializer Owner 与失败回滚
- `AppRuntimeInitializationOwner` 先惰性登记非阻塞 initializer，只在完整 Runtime
  所有权提交后统一启动；构造中途失败不会留下访问待释放数据库的后台任务。
- Owner 为已启动任务提供 cancellation signal，逆序调用可取消 initializer，并以
  3 秒屏障等待收敛；超时后关闭诊断入口，迟到错误不得访问已经释放的 Logger。
- 正常 `AppRuntime.dispose()` 仍先等待已提交 initializer，再按 Adapter → Module →
  Realtime → SFTP → SSH → Network → Database → Logger 逆序释放。
- Feature 数据库装配与 LAN Module 注册在 Core 完成后并行执行，原生网络配置移到
  首次网络动作；共享 Facade 订阅和原生句柄分阶段释放，SSH
  后台事件桥和 tmux 恢复不再登记为启动 initializer，而由首次 SSH/Terminal 使用触发。
- Feature 模块装配在 App 侧分「构造与端口登记 → 四个 Module 并行
  `initialize`+`activate` → 依赖已定值 `service`/`repository` 的适配器装配」三段：
  模块之间彼此独立，串行 await 只会把各自的成本逐个相加。
  `AppAiStorageAdapter` 因此借用既有的惰性注入形状取 Playbook 仓库（`Function()`），
  否则 RAG 的端口登记会被 Playbook 的初始化排在前面。
- 移交前等待的地板是 Feature 数据库的首次打开，成本归属已用一次性设备探针量清
  （探针已删除，结论保留）：PathProvider 平台通道 ~10ms、主 isolate 的 sqlite3
  载入 + 内存库迁移 ~30ms，都不是嫌疑；贵的是 drift_flutter `driftDatabase()`
  默认走的 `NativeDatabase.createBackgroundConnection` —— 它给**每个库**都
  `Isolate.spawn` 一个专属 worker isolate，首次派生加 IPC 握手在健康重启后的
  模拟器上让四个库并行打开合计仍要 ~730ms 且同时收敛（说明它们串行在同一份共享
  资源上），而同一套迁移改用同 isolate 的 `NativeDatabase` 打开实测接近 0ms。
  因此继续压 Dart 侧首帧只有两条路：把启动路径上的库换成同 isolate 执行器，
  或把模块 `initialize` 整体移出移交之前；单纯调整 App 侧顺序已经压不动了。
- 已选第一条：启动路径上的五个库（connection、playbook、mcp、lan_share、rag）在
  Android 上改由各 Owner 自己的 `openXDatabaseExecutor` 同 isolate 打开；非 Android
  分支、文件名与存储位置都不变，各 Owner 的 `*_database_executor_test.dart` 锁住
  「不派生 worker」和「仍然打开同名文件」两条不变量。实测移交前的库阶段
  ~830ms → ~65ms，`runtime_ready` 833ms → 283ms（刚重启的模拟器）。RAG 也纳入：
  它只存元数据（正文与向量不入库），向量相似度计算本来就在 UI isolate，后台
  isolate 只换来冷启动多等约 1 秒。
- 换完执行器之后，移交前的阶段在干净模拟器上只剩 ~46ms，与 SharedPreferences 一次
  读取（~50ms）同量级；此时启动剩余耗时是 CPU 与真实帧工作，而不是等待，再压要动的
  是遥测链路的触发时机（移到首帧之后）和 home 树本身的构建，不是装配顺序。
- 试过并在实测后撤回的做法：在 `AppBootstrap.run()` 挂载外壳之前预热
  `SharedPreferences.getInstance()`（插件内部 memoized，可让 `AppSettings`、遥测设置
  和凭据能力播种共用同一个 Future）。干净模拟器上 `runtime_ready` 59→63ms、
  `home_ready` 666→787ms，全在噪声内：健康设备的偏好设置读取本身只要 ~50ms，并且
  已经在 Core 阶段与模块波次并行，提前 8ms 发起不改变总量；慢设备的prefs 成本是
  倍数级膨胀，提前几十毫秒也追不回来。没有可测收益就不留这段代码，结论记在这里。
- 移交之后到首帧就绪之间的实测分解（干净模拟器，中位）：`runtime_ready` 60 →
  `app_shell_mounted` 63 → `startup_gates_met` 72 → `home_ready` 680。这 608ms **不是
  home 树构建**：把电池优化豁免那次通道调用摘出关键路径后，`home_ready` 是 92ms
  （home 树本身只花 ~20ms）。也就是说首帧在等的是一次
  `BackgroundServiceManager.isIgnoringBatteryOptimizations()` 冷调用（Dart 侧一次
  `invokeMethod`，Kotlin 侧两行 `PowerManager.isIgnoringBatteryOptimizations`），在这台
  API 37 x86_64 模拟器上稳定 ~600ms。
- 同一时刻并行的 `DeviceInfoBuildMetadataProvider.load()` 也要 ~565ms（同样是一次冷
  通道调用），但它不在关键路径上：把它整段跳过，`home_ready` 纹丝不动（680 → 763，
  在噪声内）。所以遥测元数据不值得为启动再优化，除非它自己那 565ms 影响别的东西。
- `powerGuideSeen` 没有任何写入调用点（`StartupViewModel.markPowerGuideSeen()` 在 App
  内无借用方，电源指导的「继续」按钮走 `enterAppForThisLaunch()`，只影响本次运行），
  所以这条通道每次冷启都会打，即使结果是「已豁免、指导根本不显示」。
- 已按「缓存上次结论 + 每次启动后台复校」把它移出首帧关键路径（与 Android 凭据能力
  同一模式）：`AppSettings` 存 `power_exemption_exempt`（仅在原生确实答复时写入，
  超时/异常保留上一次结论），`StartupViewModel.powerStatusChecked` 接受该缓存结论，
  `shouldShowPowerGuide` 在本次查询返回前按缓存预判。语义边界：首次安装无缓存时行为
  与改动前逐字一致（阻塞等原生答复，失败按未豁免显示引导）；复校每次启动照跑
  （`schedulePowerGuideCheck` 的守卫看的是「本次是否真的查过」，不是首屏判定）；
  系统设置翻成未豁免时，引导在下一次启动出现（首帧已经交出，`StartupScreen` 已卸载）；
  翻成已豁免时，正在显示的引导会当场让位给首页——两个方向都不会把保护状态放宽。
  实测 `home_ready` 680ms → 92ms。
- Telemetry connectivity recovery 也在 Runtime 提交后后台启动，不阻塞首帧或 Runtime
  交接。

## 冷启动测量

- 本轮优化后的稳态（同一台 API 37 x86_64 模拟器、同一 profile 构建、
  `scripts/powershell/perf/android_cold_start_benchmark.ps1 -Iterations 5` 实测中位）：

  | 阶段 | 会话起点 | 稳态 |
  | --- | --- | --- |
  | `factory_parallel_end`（Feature 数据库 ∥ 网络） | 831ms | 49ms |
  | `runtime_ready` | 833ms | 64ms |
  | `home_ready` | 1246ms | **90ms** |
  | `am_total`（系统侧，含进程启动，非 Dart 侧） | — | 2202ms |

  首装首启（无豁免结论缓存）`home_ready` 会回到 ~790ms 量级，因为按设计仍要阻塞等
  一次原生答复；从第二次启动起进入上表数字。

- `StartupInstrumentation` 的计时原点在 `AppBootstrap.run` 固定为一次；后续阶段重复
  调用 `recordMainStart()` 不会重置基准。阶段键：`main_start`(0)、`run_app_start`
  （启动壳挂载）、`core_ready`（核心偏好加载完成）、`runtime_ready`（`AppRuntime`
  装配完成并移交启动壳）、`home_ready`（首页或电源引导首帧布局完成、启动壳移除）。
  `recordMark()` 另记录装配细分：`credential_capability_end`（Android 凭据能力查询
  完成；查询自 Core 阶段起与 Feature/网络/遥测并行，**移交不再等它**，移交等的
  是上次结论播种完成的 `credential_capability_seeded`）、`factory_core_end`
  （Core 资源阶段完成）、`mod_ssh_ready`/`mod_playbook_ready`/`mod_rag_ready`/
  `mod_monitoring_ready`/`mod_mcp_ready`/`mod_lan_ready`/`mod_ai_ready`（各 Feature
  Module 端口登记与 `initialize`+`activate` 完成的时刻，用于归因首次数据库打开
  落在谁头上）、`factory_parallel_end`（Feature 数据库 ∥ 网络资源阶段完成）、
  `factory_telemetry_end`
  （遥测接线阶段完成）、`telemetry_metadata_end` / `telemetry_enrollment_end` /
   `telemetry_client_end`（移交后遥测装配任务的构建元数据、Relay enrollment、
   真实客户端挂载完成，均晚于 `runtime_ready`）。首帧段另有三个观测点：
   `app_shell_mounted`（`SshMobileApp` 首次 `initState`，即 Runtime 交接落地）、
   `startup_gates_met`（`StartupScreen` 首次满足存储/设置就绪门，此后只剩电源状态与
   home 构建）、`power_status_end`（电池优化豁免原生通道返回；只在 `powerGuideSeen`
   为 false 时存在该键）。
- Debug/Profile 构建在启动壳移除时通过 `debugPrint` 输出单行
  `startup_timings {json}`，供设备测量脚本从 logcat 解析并与系统 `Displayed`
  时刻关联；Release 构建不输出。回归入口为
  `apps/ssh_mobile_full/test/app/app_bootstrap_startup_timing_test.dart`。
- 安装重装会重置 dexopt 编译状态；对比 `speed-profile` 等已编译态时用基准脚本的
  `-SkipInstall`。裸 `gradlew :app:assembleRelease` 不经过 flutter 工具、Dart
  构建模式错配，不能代表真实 release。
- 长时间运行的模拟器会整体漂移：同一份代码在连用数天后的 `Displayed` 可以是同期
  新启动模拟器的近 2 倍，且单次抖动达 ±300ms（迭代中位数仍受影响）。跨天绝对值
  不可直接比较；A/B 必须同会话、同条件（都重装或都不重装）、同迭代数，优先比较
  阶段之间的相对耗时，结论存疑时先重启设备再复测。同一次重启还会改变一次性成本：
  进程内首次 `Isolate.run` 在刚重启时 ~50ms，反复启停后测到 237ms 与 1052ms，
  所以「某一步变慢」先怀疑设备状态而不是代码。

- Android 冷启动基线入口：原生 Windows PowerShell 7 下运行
  `scripts/powershell/perf/android_cold_start_benchmark.ps1`（默认连接唯一在线设备，
  默认 profile 构建；本地网络受限时可加 `-UseAliyunMaven` 启用仓库内置 Maven 镜像
  开关）。口径为“launcher 点击（近似 T0 = Displayed 时刻 − Displayed 时长）→
  启动壳移除（首页或电源引导就绪）”，输出 JSON/CSV 记录设备、构建模式、
  commit、逐次数据（含完整 `startup_timings`）与中位数。
- 测量是进程冷启动（force-stop 后重启），不清空文件系统缓存；对比优化前后必须使用
  同一设备、同一构建模式、相同迭代数与应用数据状态（是否已过电源引导）。

### Baseline Profile（现状）

- 生成入口：`scripts/powershell/perf/generate_baseline_profile.ps1` 在设备上多次
  冷启动后，用 `pm dump-profiles`（无需 root，API 33+）导出 ART 热路径规则，写入
  `apps/ssh_mobile_full/android/app/src/main/generate/baselineProfiles/`
  （脚本运行时产出的 AGP 打包输入目录，默认不入库，用于产出 `assets/dexopt/baseline.prof`）。
- 已知缺口（2026-11-27）：当前 AGP 产出的二进制 profile 魔数版本为 1.0.0，被
  Android 16（API 37）安装期以 "no valid profile" 拒绝，基线档案尚不生效；
  动态 profile 天花板测量（`cmd package compile -m speed-profile -f <pkg>`）显示
  Java 侧在本模拟器无可见收益，启动地板在引擎固定成本。上游工具链能产出平台接受
  的版本后再复测。
