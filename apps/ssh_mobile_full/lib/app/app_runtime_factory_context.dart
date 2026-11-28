part of 'app_runtime_factory.dart';

/// Mutable construction context used while the App Scope graph is assembled.
///
/// Keeping construction state here lets each phase own one coherent slice of the
/// graph while preserving the single cleanup stack and commit barrier.
final class _AppRuntimeFactoryContext {
  _AppRuntimeFactoryContext({
    this.suppliedAppLogService,
    this.connectionDatabase,
    this.connectionRepository,
    this.credentialRepository,
    this.hostKeyRepository,
    this.networkRuntime,
    this.networkIdentityService,
    this.lanShareDatabaseFactory,
    this.aiDatabaseFactory,
    this.playbookDatabaseFactory,
    this.ragDatabaseFactory,
    this.ragCacheStoreFactory,
    this.mcpDatabaseFactory,
    this.lanShareReceiverEnabled,
    required this.disposeLogger,
    required this.startPendingInitialization,
    this.lifecycleObserver,
  });

  final AppLogService? suppliedAppLogService;
  final connection_core.ConnectionDatabase? connectionDatabase;
  final connection_core.ConnectionRepository? connectionRepository;
  final connection_core.CredentialRepository? credentialRepository;
  final connection_core.HostKeyRepository? hostKeyRepository;
  final NetworkRuntime? networkRuntime;
  final NetworkIdentityService? networkIdentityService;
  final feature_lan_share.LanShareDatabaseFactory? lanShareDatabaseFactory;
  final feature_ai.AiModuleDatabaseFactory? aiDatabaseFactory;
  final feature_playbook.PlaybookModuleDatabaseFactory? playbookDatabaseFactory;
  final feature_rag.RagDatabaseFactory? ragDatabaseFactory;
  final feature_rag.RagCacheStoreFactory? ragCacheStoreFactory;
  final feature_mcp.McpModuleDatabaseFactory? mcpDatabaseFactory;
  final bool? lanShareReceiverEnabled;
  final bool disposeLogger;
  final bool startPendingInitialization;
  final void Function(String event)? lifecycleObserver;

  late final AppLogService logger;
  late final _CleanupStack cleanup;
  late final AppRuntimeInitializationOwner pendingInitialization;

  late final connection_core.ConnectionDatabase runtimeConnectionDatabase;
  late final connection_core.ConnectionRepository runtimeConnectionRepository;
  late final connection_core.CredentialRepository runtimeCredentialRepository;
  late final connection_core.HostKeyRepository runtimeHostKeyRepository;
  late final NetworkIdentityService runtimeNetworkIdentityService;
  late final NetworkRuntime runtimeNetworkRuntime;
  late final TelemetryTraceRegistry traceRegistry;
  late final RealtimeClient runtimeRealtimeClient;
  late final AppRealtimeSessionBackend runtimeRealtimeBackend;
  late final RealtimeMediaBackend runtimeRealtimeMediaBackend;
  late final AppRealtimeMediaSessionFactory runtimeRealtimeMediaSessionFactory;
  late final JsonBootstrapClient bootstrapClient;
  late final AppSettings appSettings;
  late final feature_webview.ClientWebViewService webViewService;
  late final AppWebViewSettingsAdapter webViewSettingsAdapter;
  late final AppDeveloperLogAdapter developerLogAdapter;
  late final AppDeveloperSettingsAdapter developerSettingsAdapter;
  late final TerminalSessionMetadataStore terminalMetadataStore;
  late final AppBootstrapCoordinator bootstrapCoordinator;
  late final ShortcutCommandService shortcutCommandService;

  late final AppSshNativeStreamConnector sshNativeStreamConnector;
  late final SshService sshService;
  late final AppTerminalSshSessionManager terminalSshManager;

  late final AppPlaybookSettingsAdapter playbookSettingsAdapter;
  late final AppPlaybookConnectionCatalogAdapter
  playbookConnectionCatalogAdapter;
  late final feature_playbook.PlaybookModule playbookModule;

  late final feature_ai.AiModule aiModule;
  late final AppAiStorageAdapter aiStorageAdapter;
  late final AppRagSettingsAdapter ragSettingsAdapter;
  late final feature_rag.RagModule ragModule;

  late final SftpService sftpService;
  late final monitoring.MonitoringModule monitoringModule;
  late final monitoring.MonitoringService monitoringService;
  MonitoringWidgetAdapter? monitoringWidgetAdapter;
  late final AppAiSettingsAdapter aiSettingsAdapter;
  late final AppAiSshAdapter aiSshAdapter;
  late final AppAiSftpAdapter aiSftpAdapter;
  late final AppAiMonitoringAdapter aiMonitoringAdapter;
  late final AppAiClientSystemAdapter aiClientSystemAdapter;
  late final AppAiHealthAdapter aiHealthAdapter;
  late final AppAiWebViewAdapter aiWebViewAdapter;
  late final AppAiServerCatalogAdapter aiServerCatalogAdapter;
  late final AppAiServerDiagnosticsAdapter aiServerDiagnosticsAdapter;
  late final feature_ai.AiChatRuntimeFactory aiChatRuntimeFactory;

  late final AppMcpSettingsAdapter mcpSettingsAdapter;
  late final feature_mcp.McpModule mcpModule;
  late final AppLanShareSettingsAdapter lanShareSettingsAdapter;
  late final feature_lan_share.LanShareModule lanShareModule;
  late final NetworkFacade networkFacade;

  /// 上次能力结论的落盘播种：移交前 await，毫秒级，使首屏期间的同步
  /// `supportsProtection` 判定有已知值可用。
  Future<void>? credentialCapabilitySeed;

  /// 本次启动的原生能力复校：权威结论，移交后在后台收敛并回写缓存。
  /// 记录在案供装配路径与诊断引用；Future 本身由 crypto 持有，不会被丢弃。
  Future<void>? credentialCapabilityRevalidation;

  late final TelemetryDatabase telemetryDatabase;
  late final TelemetryClient telemetryClient;
  late final NetworkTelemetryBridge networkTelemetryBridge;
  late final TelemetryConnectivityMonitor telemetryConnectivityMonitor;
  late final AppCrashTelemetryBridge crashTelemetryBridge;
  late final TelemetryLogSink telemetryLogSink;
  late final AppDeveloperDiagnosticsAdapter developerDiagnosticsAdapter;

  Future<AppRuntime> create() async {
    logger = suppliedAppLogService ?? AppLogService();
    final diagnostics = DiagnosticFileSink.fromEnvironment('flutter');
    if (diagnostics != null) logger.addLocalSink(diagnostics);
    cleanup = _CleanupStack(observer: lifecycleObserver);
    pendingInitialization = AppRuntimeInitializationOwner(
      onError: (description, error, stackTrace) {
        logger.error(description, error: error, stackTrace: stackTrace);
      },
    );
    if (disposeLogger) {
      cleanup.add(logger.dispose, priority: _CleanupPriority.logger);
      cleanup.add(logger.closeLocalSinks, priority: _CleanupPriority.logger);
    }

    try {
      logger.install();
      logger.info('Application bootstrap started');

      await _prepareCoreResources();
      StartupInstrumentation.instance.recordMark('factory_core_end');
      // Feature database opening and native network setup are independent
      // composition phases. Overlap them after Core is ready so the runtime
      // handoff does not pay both I/O costs serially. Each phase still owns
      // its own resources and the shared cleanup stack remains the rollback
      // barrier if either phase fails.
      await Future.wait<void>([
        _prepareFeatureModules(),
        _prepareNetworkResources(),
      ]);
      StartupInstrumentation.instance.recordMark('factory_parallel_end');
      await _prepareTelemetryResources();
      StartupInstrumentation.instance.recordMark('factory_telemetry_end');
      // 能力查询自 Core 阶段起与 Feature/网络/遥测并行，但移交不再等它的原生
      // 往返：只等上次的落盘结论播种，保证首屏期间的同步 supportsProtection
      // 判定拿到已知值；本次启动的权威结论由后台复校覆盖并回写（Future 由
      // crypto 自身持有，进程存活期间继续收敛），凭据操作路径始终 fail-closed。
      await credentialCapabilitySeed;

      final runtime = _buildRuntime();
      cleanup.commit();
      if (startPendingInitialization) {
        pendingInitialization.start();
      }
      return runtime;
    } catch (error, stackTrace) {
      // Construction failed: cancel and bounded-wait every initializer before
      // releasing the partially-created App Scope graph.
      final initializersSettled = await pendingInitialization.cancelAndWait();
      if (!initializersSettled) {
        try {
          logger.warning(
            'Runtime initializer cancellation reached its bounded wait',
          );
        } catch (_) {
          // The original construction error remains authoritative.
        }
      }
      final cleanupError = await cleanup.dispose();
      if (cleanupError != null) {
        try {
          logger.error(
            'Application bootstrap cleanup failed',
            error: cleanupError.error,
            stackTrace: cleanupError.stackTrace,
          );
        } catch (_) {
          // The original construction error remains authoritative.
        }
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  String? _resolvePeerIdForConfig(connection_core.ConnectionConfig config) {
    final moduleState = lanShareModule.state;
    if (moduleState == ModuleState.registered ||
        moduleState == ModuleState.disposed) {
      return null;
    }
    return lanShareModule.coordinator.peerRegistry.peerIdForHost(config.host);
  }
}
