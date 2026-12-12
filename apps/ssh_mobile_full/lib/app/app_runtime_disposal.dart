part of 'app_runtime.dart';

final class _AppRuntimeDisposeAttempt {
  _AppRuntimeDisposeAttempt(this._observe);

  final void Function(String event) _observe;
  Object? firstError;
  StackTrace? firstStackTrace;

  Future<void> run(String name, FutureOr<void> Function() action) async {
    _observe('$name.start');
    try {
      await action();
    } catch (error, stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    } finally {
      _observe('$name.end');
    }
  }
}

/// Owns ordered App Scope shutdown and failure isolation.
extension _AppRuntimeDisposal on AppRuntime {
  Future<void> _disposeResources() async {
    final attempt = _AppRuntimeDisposeAttempt(_observe);

    // 所有仍可能消费 App Scope 资源的异步初始化必须先完成；这里不能
    // 再调用 ensureBootstrap() 或 Repository.initialize()，否则关闭流程会
    // 在已释放的设置/数据库上重新启动一次初始化。
    await attempt.run('pending-initialization', _awaitPendingInitialization);
    await _disposeFeatureAdapters(attempt);
    await _disposeTelemetryBridges(attempt);
    await _disposeFeatureModules(attempt);
    await _disposeSessionsAndNetwork(attempt);
    await _disposeAppStores(attempt);
    await _disposeLoggerIfOwned(attempt);

    final error = attempt.firstError;
    if (error != null) {
      Error.throwWithStackTrace(
        error,
        attempt.firstStackTrace ?? StackTrace.current,
      );
    }
  }

  Future<void> _disposeFeatureAdapters(
    _AppRuntimeDisposeAttempt attempt,
  ) async {
    // 先解除所有适配器订阅和设置入口，再停止它们背后的 Module。
    await attempt.run('monitoring-widget.dispose', _disposeMonitoringWidget);
    await attempt.run(
      'developer-diagnostics.dispose',
      developerDiagnosticsAdapter.dispose,
    );
    await attempt.run(
      'developer-diagnostics.assert-released',
      developerDiagnosticsAdapter.debugAssertReleased,
    );
    await attempt.run('developer-log.dispose', developerLogAdapter.dispose);
    await attempt.run(
      'developer-settings.dispose',
      developerSettingsAdapter.dispose,
    );
    await attempt.run('bootstrap.dispose', bootstrapCoordinator.dispose);
    await attempt.run('ai-settings.dispose', aiSettingsAdapter.dispose);
    await attempt.run('ai-storage.shutdown', aiStorageAdapter.shutdown);
    await attempt.run('ai-storage.dispose', aiStorageAdapter.dispose);
    await attempt.run(
      'webview-settings.dispose',
      webViewSettingsAdapter.dispose,
    );
    await attempt.run('webview.dispose', webViewService.dispose);
    await attempt.run('mcp-settings.dispose', mcpSettingsAdapter.dispose);
    await attempt.run(
      'lan-share-settings.dispose',
      lanShareSettingsAdapter.dispose,
    );
    await attempt.run('rag-settings.dispose', ragSettingsAdapter.dispose);
    await attempt.run(
      'playbook-settings.dispose',
      playbookSettingsAdapter.dispose,
    );
    await attempt.run(
      'playbook-connection-catalog.dispose',
      playbookConnectionCatalogAdapter.dispose,
    );
  }

  Future<void> _disposeMonitoringWidget() async {
    final adapter = monitoringWidgetAdapter;
    if (adapter == null) return;
    aiStorageAdapter.unregisterOnImportCallback(
      adapter.invalidateConfiguration,
    );
    await adapter.dispose();
  }

  Future<void> _disposeTelemetryBridges(
    _AppRuntimeDisposeAttempt attempt,
  ) async {
    await attempt.run(
      'telemetry-connectivity-monitor.dispose',
      () => telemetryConnectivityMonitor?.dispose() ?? Future<void>.value(),
    );
    await attempt.run(
      'network-telemetry-bridge.dispose',
      () => networkTelemetryBridge?.dispose() ?? Future<void>.value(),
    );
    await attempt.run(
      'crash-telemetry-bridge.dispose',
      () => crashTelemetryBridge?.dispose() ?? Future<void>.value(),
    );
    await attempt.run('telemetry-log-sink.dispose', _disposeTelemetryLogSink);
  }

  Future<void> _disposeTelemetryLogSink() async {
    final sink = telemetryLogSink;
    if (sink == null) return;
    appLogService.removeSink(sink);
    await sink.close();
  }

  Future<void> _disposeFeatureModules(_AppRuntimeDisposeAttempt attempt) async {
    // App Scope Module 先停止对外提供服务，避免释放基础设施时仍有新请求进入。
    if (telemetryClient != null) {
      await attempt.run('telemetry.flush', telemetryClient!.flush);
      await attempt.run('telemetry.dispose', telemetryClient!.dispose);
    }
    await attempt.run('mcp-module.dispose', mcpModule.dispose);
    await attempt.run(
      'mcp-module.assert-disposed',
      () => _debugAssertModuleDisposed(mcpModule),
    );
    await attempt.run('lan-share-module.dispose', lanShareModule.dispose);
    await attempt.run(
      'lan-share-module.assert-disposed',
      () => _debugAssertModuleDisposed(lanShareModule),
    );
    await attempt.run('ai-module.dispose', aiModule.dispose);
    await attempt.run(
      'ai-module.assert-disposed',
      () => _debugAssertModuleDisposed(aiModule),
    );
    await attempt.run('playbook-module.dispose', playbookModule.dispose);
    await attempt.run(
      'playbook-module.assert-disposed',
      () => _debugAssertModuleDisposed(playbookModule),
    );
    await attempt.run('rag-module.dispose', ragModule.dispose);
    await attempt.run(
      'rag-module.assert-disposed',
      () => _debugAssertModuleDisposed(ragModule),
    );
    await attempt.run('monitoring-module.dispose', monitoringModule.dispose);
    await attempt.run(
      'monitoring-module.assert-disposed',
      () => _debugAssertModuleDisposed(monitoringModule),
    );
    await attempt.run(
      'monitoring-service.assert-stopped',
      _assertMonitoringServiceStopped,
    );
  }

  void _assertMonitoringServiceStopped() {
    assert(!monitoringService.isRunning);
  }

  Future<void> _disposeSessionsAndNetwork(
    _AppRuntimeDisposeAttempt attempt,
  ) async {
    // Feature borrowers 已停止后，先释放共享 Facade 的 Session/event 订阅。
    await attempt.run('network-facade.dispose', networkFacade.dispose);

    // Realtime adapter 先取消命令和事件订阅；它只借用 NetworkRuntime。
    await attempt.run('realtime.dispose', realtimeClient.dispose);

    // SFTP 仍是 App Shell 兼容服务，必须在 SSH Manager 释放前停止自己的工作。
    await attempt.run('sftp.dispose', sftpService.dispose);

    // SSH Manager 统一关闭共享 Session Pool、Runtime 和旧 API 兼容资源。
    await attempt.run('ssh.close', sshSessionManager.close);
    await attempt.run(
      'ssh-outbound.dispose',
      sshOutboundNetworkService.dispose,
    );
    await attempt.run('ssh.assert-released', _assertSshReleased);
    await attempt.run(
      'telemetry-trace-registry.dispose',
      _disposeTelemetryTraceRegistry,
    );

    await attempt.run(
      'terminal-metadata.dispose',
      terminalSessionMetadataStore.dispose,
    );

    // SSH/SFTP 停止后再关闭网络 Runtime，避免仍有会话向 native handle 发命令。
    await attempt.run('network.dispose', networkRuntime.dispose);
    await attempt.run(
      'network.assert-native-handles-released',
      _assertNetworkHandlesReleased,
    );
  }

  void _assertSshReleased() {
    assert(() {
      if (sshService.activeSubscriptionCount != 0 ||
          sshService.activeTimerCount != 0 ||
          sshService.leaseCount != 0) {
        throw StateError('SSH resources were not released.');
      }
      return true;
    }());
  }

  void _disposeTelemetryTraceRegistry() {
    telemetryTraceRegistry?.dispose();
  }

  void _assertNetworkHandlesReleased() {
    assert(() {
      if (networkRuntime.diagnostics.nativeHandles != 0) {
        throw StateError('Network native handles were not released.');
      }
      return true;
    }());
  }

  Future<void> _disposeAppStores(_AppRuntimeDisposeAttempt attempt) async {
    // 关闭数据库前不再重试 Repository 初始化；pending barrier 已经等待了
    // 原有首载任务，避免 shutdown 后重新打开 Drift 句柄。
    await attempt.run(
      'shortcut-command.dispose',
      shortcutCommandService.dispose,
    );
    await attempt.run(
      'connection-database.dispose',
      connectionDatabase.dispose,
    );
    await attempt.run('app-settings.dispose', appSettings.dispose);
  }

  Future<void> _disposeLoggerIfOwned(_AppRuntimeDisposeAttempt attempt) async {
    // Logger 必须最后释放，因为上面的资源可能仍需记录关闭失败。
    if (disposeLogger) {
      await attempt.run('app-log.local-drain', appLogService.closeLocalSinks);
      await attempt.run('app-log.dispose', appLogService.dispose);
      await attempt.run('app-log.assert-released', _assertAppLogReleased);
    }
  }

  void _assertAppLogReleased() {
    assert(appLogService.activeTimerCount == 0);
  }

  void _observe(String event) {
    try {
      lifecycleObserver?.call(event);
    } catch (_) {
      // 生命周期观察仅用于诊断/测试，不能改变资源释放结果。
    }
  }

  /// Debug 模式下确认 Module 的生命周期 Owner 已完成资源释放。
  static void _debugAssertModuleDisposed(AppModule module) {
    assert(() {
      if (module.state != ModuleState.disposed) {
        throw StateError('Module ${module.id} was not disposed.');
      }
      return true;
    }());
  }
}
