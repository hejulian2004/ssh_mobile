part of 'app_runtime_factory.dart';

/// Builds logging, persistence, identity, and lightweight App Shell resources.
extension _AppRuntimeFactoryCore on _AppRuntimeFactoryContext {
  Future<void> _prepareCoreResources() async {
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS &&
        connections.database == null) {
      await migrateMacosDocumentsStorage();
    }
    runtimeConnectionDatabase =
        connections.database ?? connection_core.ConnectionDatabase();
    cleanup.add(
      runtimeConnectionDatabase.dispose,
      priority: _CleanupPriority.database,
    );
    runtimeConnectionRepository =
        connections.repository ??
        connection_core.DriftConnectionRepository(
          database: runtimeConnectionDatabase,
        );
    final suppliedCredentials = connections.credentials;
    if (suppliedCredentials != null) {
      runtimeCredentialRepository = suppliedCredentials;
    } else {
      final crypto = AndroidCredentialCrypto();
      // 能力查询是一次原生往返（低端或繁忙设备上可达 1.5s 以上）；这里启动它
      // 但不阻塞后续装配阶段，也不在移交前等待。移交前只 await 上次的落盘结论
      // 播种，因此首屏期间的同步 supportsProtection 判定依旧有已知值可用，本次
      // 启动的权威结论由后台复校收敛后覆盖并回写。操作路径 fail-closed 不变：
      // Core 在不支持时抛 unsupported，从不回退明文。
      credentialCapabilityRevalidation = crypto.initialize().then((_) {
        StartupInstrumentation.instance.recordMark('credential_capability_end');
      });
      credentialCapabilitySeed = crypto.seedCapabilityFromCache().then((_) {
        StartupInstrumentation.instance.recordMark(
          'credential_capability_seeded',
        );
      });
      runtimeCredentialRepository = connection_core.SecureCredentialRepository(
        crypto: crypto,
      );
    }
    runtimeHostKeyRepository = AppRuntimeFactory._resolveHostKeyRepository(
      supplied: connections.hostKeys,
      connectionRepository: runtimeConnectionRepository,
    );
    // Keep identity and native configuration cold until a network action.
    runtimeNetworkIdentityService =
        network.identity ?? NetworkIdentityService();
    final resources = AppNetworkResources(
      nativeRuntime:
          network.runtime ??
          NetworkRuntimeImpl(
            nativeAdapter: SshMobileNativeNetworkAdapter(
              diagnosticDirectory: DiagnosticConfig.fromEnvironment().enabled
                  ? DiagnosticConfig.fromEnvironment().directory.path
                  : null,
              diagnosticRunId: DiagnosticConfig.fromEnvironment().enabled
                  ? DiagnosticConfig.fromEnvironment().runId
                  : null,
            ),
          ),
      initialize: _configureSharedNetwork,
      createRealtimeSession: ({required realtimeId, required peerId}) =>
          runtimeRealtimeClient.createSession(
            realtimeId: realtimeId,
            peerId: peerId,
          ),
    );
    runtimeNetworkRuntime = resources.networkRuntime;
    networkFacade = resources;
    cleanup.add(networkFacade.dispose, priority: _CleanupPriority.realtime);
    cleanup.add(
      runtimeNetworkRuntime.dispose,
      priority: _CleanupPriority.network,
    );
    traceRegistry = TelemetryTraceRegistry();
    cleanup.add(traceRegistry.dispose, priority: _CleanupPriority.adapter);
    runtimeRealtimeBackend = AppRealtimeSessionBackend(
      screenVideo: true,
      networkRuntime: runtimeNetworkRuntime,
      logger: logger,
    );
    runtimeRealtimeClient = RealtimeClientImpl(backend: runtimeRealtimeBackend);
    final endpointBackend = AppRealtimeMediaBackend(
      networkRuntime: runtimeNetworkRuntime,
    );
    runtimeRealtimeMediaBackend = switch (defaultTargetPlatform) {
      TargetPlatform.windows => WindowsRealtimeMediaBackend(
        endpointBackend: endpointBackend,
        platform: const MethodChannelWindowsRealtimeMediaPlatform(),
      ),
      TargetPlatform.macOS => MacosRealtimeMediaBackend(
        endpointBackend: endpointBackend,
        platform: const MethodChannelMacosRealtimeMediaPlatform(),
      ),
      TargetPlatform.android => AndroidRealtimeMediaBackend(
        endpointBackend: endpointBackend,
        platform: const MethodChannelAndroidRealtimeMediaPlatform(),
      ),
      _ => endpointBackend,
    };
    runtimeRealtimeMediaSessionFactory = AppRealtimeMediaSessionFactory(
      backend: runtimeRealtimeMediaBackend,
    );
    cleanup.add(
      runtimeRealtimeClient.dispose,
      priority: _CleanupPriority.realtime,
    );
    bootstrapClient = JsonBootstrapClient(
      executor: const AppSdkRequestExecutor(),
    );
    fullModeInitialization.add(
      start: (_) => runtimeConnectionRepository.initialize(),
      description: 'Connection repository initialization failed',
    );

    // 这些任务原本由 main 并发发起，继续保持不阻塞 runApp 的行为；其
    // Future 由 Runtime 持有并在关闭前等待，避免失败后悬空运行。
    pendingInitialization.add(
      start: (_) => SharedPreferences.getInstance(),
      description: 'SharedPreferences initialization failed',
    );
    pendingInitialization.add(
      start: (_) => DisplayModeService.enableHighRefreshRate(),
      description: 'High refresh-rate setup failed',
    );

    appSettings = _RuntimeSettings();
    cleanup.add(appSettings.dispose, priority: _CleanupPriority.settings);
    webViewService = feature_webview.ClientWebViewService(
      logger: logger,
      networkLoader: feature_webview.ClientWebViewSafeNetworkLoader(
        resolver: const AppWebViewDnsResolver(),
        transport: const AppWebViewPinnedTransport(),
      ),
    );
    cleanup.add(webViewService.dispose, priority: _CleanupPriority.adapter);
    webViewSettingsAdapter = AppWebViewSettingsAdapter(appSettings);
    cleanup.add(
      webViewSettingsAdapter.dispose,
      priority: _CleanupPriority.adapter,
    );
    developerLogAdapter = AppDeveloperLogAdapter(logger);
    cleanup.add(
      developerLogAdapter.dispose,
      priority: _CleanupPriority.adapter,
    );
    developerSettingsAdapter = AppDeveloperSettingsAdapter(appSettings);
    cleanup.add(
      developerSettingsAdapter.dispose,
      priority: _CleanupPriority.adapter,
    );
    terminalMetadataStore = TerminalSessionMetadataStore();
    cleanup.add(
      terminalMetadataStore.dispose,
      priority: _CleanupPriority.metadata,
    );
    bootstrapCoordinator = AppBootstrapCoordinator(appSettings: appSettings);
    cleanup.add(
      bootstrapCoordinator.dispose,
      priority: _CleanupPriority.adapter,
    );
    pendingInitialization.add(
      start: (_) => bootstrapCoordinator.ensureBootstrap(),
      description: 'App bootstrap initialization failed',
    );

    shortcutCommandService = ShortcutCommandService()..init();
    cleanup.add(
      shortcutCommandService.dispose,
      priority: _CleanupPriority.adapter,
    );
  }
}
