import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../utils/startup_instrumentation.dart';
import '../services/telemetry/app_crash_telemetry_bridge.dart';
import 'app_runtime.dart';
import 'app_runtime_factory.dart';
import 'macos_single_keychain_vault.dart';
import 'ssh_mobile_app.dart';
import 'startup_branding.dart';

/// 应用启动边界，负责 Flutter 绑定、异常 Zone 和 Runtime 装配。
///
/// 业务 Service 不应回到这里自行创建；所有 App Scope 实例统一由
/// [AppRuntimeFactory] 创建，便于在退出时由 [AppRuntime] 反向释放。
final class AppBootstrap {
  AppBootstrap._();

  /// 启动应用并把未处理的异步异常桥接到应用日志。
  ///
  /// [runtimeFactory] and [startApp] are injectable so startup failure handling
  /// can be exercised without constructing the complete App Scope graph.
  static Future<void> run({
    Future<AppRuntime> Function()? runtimeFactory,
    void Function(Widget app)? startApp,
  }) async {
    AppRuntime? runtime;
    await runZonedGuarded(
      () async {
        WidgetsFlutterBinding.ensureInitialized();
        // 限制图片解码缓存上限（Flutter 默认 1000 张 / 100 MiB），避免剪贴板
        // 图片预览或图标缓存把桌面常驻内存推高。
        PaintingBinding.instance.imageCache
          ..maximumSize = 100
          ..maximumSizeBytes = 24 * 1024 * 1024;
        MacosSingleKeychainVaultPlatform.installIfNeeded();
        StartupInstrumentation.instance.recordMainStart();

        final createRuntime = runtimeFactory ?? AppRuntimeFactory.create;
        // Mount the lightweight shell in this turn, then start composition on
        // the microtask queue without waiting for paint or rasterization. Async I/O
        // can overlap the first frame; CPU-heavy network setup stays on-demand
        // and key/certificate derivation runs in worker isolates.
        final runtimeFuture = Future<AppRuntime>.microtask(createRuntime);
        final shellRuntimeFuture = runtimeFuture
            .then<_AppBootstrapRuntimeResult>(
              _AppBootstrapRuntimeResult.success,
              onError: (Object error, StackTrace _) =>
                  _AppBootstrapRuntimeResult.failure(error),
            );
        StartupInstrumentation.instance.recordRunAppStart();
        (startApp ?? runApp)(
          _AppBootstrapShell(runtimeFuture: shellRuntimeFuture),
        );
        runtime = await runtimeFuture;
      },
      (error, stackTrace) {
        final currentRuntime = runtime;
        if (currentRuntime != null && !currentRuntime.isDisposed) {
          // Keep the existing local App Scope log projection while the
          // structured bridge writes the durable telemetry record below.
          currentRuntime.appLogService.error(
            'Uncaught zone error',
            error: error,
            stackTrace: stackTrace,
          );
          // The bridge awaits durable local insertion before attempting its
          // asynchronous upload. runZonedGuarded itself remains non-blocking.
          unawaited(
            reportUncaughtErrorToRuntime(
              currentRuntime,
              error: error,
              stackTrace: stackTrace,
            ),
          );
        } else {
          // Runtime 尚未创建或已经释放时无法注入 Logger，只保留不含错误、
          // 主机、路径或堆栈内容的启动边界兜底，避免泄漏敏感信息。
          debugPrint('Uncaught zone error before AppRuntime logging');
        }
      },
    );
  }
}

final class _AppBootstrapRuntimeResult {
  const _AppBootstrapRuntimeResult.success(this.runtime) : error = null;

  const _AppBootstrapRuntimeResult.failure(this.error) : runtime = null;

  final AppRuntime? runtime;
  final Object? error;
}

/// Paints a stable Flutter frame while the App Scope is being assembled.
///
/// The Runtime remains the only owner of the production App Shell resources;
/// this widget only holds the pending Future and transfers the completed
/// Runtime to [SshMobileApp]. If the host tears down the shell before Runtime
/// creation finishes, the late Runtime is disposed here so construction cannot
/// leak resources after the widget tree is gone.
final class _AppBootstrapShell extends StatefulWidget {
  const _AppBootstrapShell({required this.runtimeFuture});

  final Future<_AppBootstrapRuntimeResult> runtimeFuture;

  @override
  State<_AppBootstrapShell> createState() => _AppBootstrapShellState();
}

final class _AppBootstrapShellState extends State<_AppBootstrapShell> {
  AppRuntime? _runtime;
  Object? _error;
  bool _startupReady = false;

  void _onStartupReady() {
    if (!mounted || _startupReady) return;
    final probe = StartupInstrumentation.instance;
    probe.recordHomeReady();
    if (probe.enabled) {
      // 单行结构化启动耗时，供设备测量脚本与本地诊断关联冷启动各阶段。
      debugPrint(
        'startup_timings ${jsonEncode(probe.snapshot()['timings_ms'])}',
      );
    }
    setState(() => _startupReady = true);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_resolveRuntime());
  }

  Future<void> _resolveRuntime() async {
    final result = await widget.runtimeFuture;
    if (!mounted) {
      final runtime = result.runtime;
      if (runtime != null) unawaited(runtime.dispose());
      return;
    }
    final error = result.error;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    StartupInstrumentation.instance.recordRuntimeReady();
    setState(() => _runtime = result.runtime);
  }

  @override
  Widget build(BuildContext context) {
    final runtime = _runtime;
    if (_error != null) return const _AppBootstrapFailureScreen();
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        if (runtime != null)
          Offstage(
            offstage: !_startupReady,
            child: TickerMode(
              enabled: _startupReady,
              child: SshMobileApp(
                runtime: runtime,
                onStartupReady: _onStartupReady,
              ),
            ),
          ),
        if (!_startupReady)
          const _AppBootstrapLoadingScreen(
            key: ValueKey<String>('app-bootstrap-loading-surface'),
          ),
      ],
    );
  }
}

/// A deliberately small first-frame surface; it must not depend on App Scope.
final class _AppBootstrapLoadingScreen extends StatelessWidget {
  const _AppBootstrapLoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        key: ValueKey<String>('app-bootstrap-loading'),
        backgroundColor: StartupBranding.background,
        body: StartupBranding(),
      ),
    );
  }
}

/// Keeps a failed bootstrap visible without exposing exception details.
final class _AppBootstrapFailureScreen extends StatelessWidget {
  const _AppBootstrapFailureScreen();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        key: ValueKey<String>('app-bootstrap-failed'),
        backgroundColor: StartupBranding.background,
        body: Center(
          child: Icon(
            Icons.error_outline_rounded,
            color: StartupBranding.failure,
            size: 32,
          ),
        ),
      ),
    );
  }
}
