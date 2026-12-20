part of 'app_runtime_factory.dart';

/// Builds SSH, feature-module, and capability-adapter owners.
extension _AppRuntimeFactoryModules on _AppRuntimeFactoryContext {
  /// 装配分三段，只为缩短冷启动关键路径，不改变任何 Owner 语义与所有权：
  ///
  /// 1. 构造与 `register`：只登记端口，不碰文件系统，先把四个 Feature Module
  ///    的输入全部备齐。
  /// 2. 并行 `initialize` + `activate`：每个 Module 的首次查询要付一次原生
  ///    数据库打开成本（低端或繁忙设备上首次可达 1s 以上），四个 Module 彼此
  ///    独立，串行 await 只会把这些成本逐个相加。
  /// 3. 依赖装配：只有需要已定值 `repository`/`service` 的适配器在这一段读取，
  ///    相对顺序与原来一致。
  ///
  /// 失败语义不变：任一 Module 初始化失败依旧向上抛出，由 `create()` 取消待启动
  /// 任务并按 cleanup 优先级逆序释放；生产数据库打开失败绝不回退内存。
  Future<void> _prepareFeatureModules() async {
    // ---- 1. 构造与端口登记（无 I/O） ----
    sshNativeStreamConnector = AppSshNativeStreamConnector(
      gatewayProvider: () => runtimeNetworkRuntime.openCommandGateway(),
      openerDeviceIdProvider: () async {
        await appSettings.ensureLanIdentity();
        return appSettings.lanDeviceId;
      },
      facadeProvider: () => networkFacade,
      traceRegistry: traceRegistry,
    );
    cleanup.add(
      sshNativeStreamConnector.closeAll,
      priority: _CleanupPriority.ssh,
    );
    sshOutboundNetworkService = SshOutboundNetworkService();
    cleanup.add(
      sshOutboundNetworkService.dispose,
      priority: _CleanupPriority.ssh,
    );

    /// Apply application defaults when resolving the connection route.
    Future<SSHSocket> connectOutboundTcp(
      connection_core.ConnectionConfig config, {
      required Duration timeout,
    }) => sshOutboundNetworkService.connectSocket(
      config,
      timeout: timeout,
      globalMode: appSettings.sshOutboundNetworkMode,
      globalInterfaceName: appSettings.sshOutboundInterfaceName,
    );
    sshService = SshService(
      stores: (
        connectionRepository: runtimeConnectionRepository,
        credentialRepository: runtimeCredentialRepository,
        hostKeyRepository: runtimeHostKeyRepository,
        terminalMetadataStore: terminalMetadataStore,
      ),
      transport: (
        nativeStreamConnector: sshNativeStreamConnector,
        peerIdResolver: _resolvePeerIdForConfig,
        tcpSocketConnector: connectOutboundTcp,
      ),
      environment: (appSettings: appSettings, telemetryClient: null),
    );
    terminalSshManager = AppTerminalSshSessionManager(sshService);
    cleanup.add(terminalSshManager.close, priority: _CleanupPriority.ssh);
    // SSH owns a lazy lifecycle: connection/terminal actions call
    // ensureInitialized() immediately before their first use. Starting the
    // background event bridge and tmux restoration here only adds cold-start
    // work for users who never open an SSH session.
    StartupInstrumentation.instance.recordMark('mod_ssh_ready');

    playbookSettingsAdapter = AppPlaybookSettingsAdapter(appSettings);
    cleanup.add(
      playbookSettingsAdapter.dispose,
      priority: _CleanupPriority.adapter,
    );
    playbookConnectionCatalogAdapter = AppPlaybookConnectionCatalogAdapter(
      runtimeConnectionRepository,
    );
    cleanup.add(
      playbookConnectionCatalogAdapter.dispose,
      priority: _CleanupPriority.adapter,
    );

    aiModule = feature_ai.AiModule(databaseFactory: storage.aiDatabase);
    cleanup.add(aiModule.dispose, priority: _CleanupPriority.module);
    aiStorageAdapter = AppAiStorageAdapter(
      connectionRepository: runtimeConnectionRepository,
      credentialRepository: runtimeCredentialRepository,
      hostKeyRepository: runtimeHostKeyRepository,
      // Playbook 仓库要等 Module 自己初始化完成才存在：这里只登记取法，
      // 首次真正使用时再解析，装配顺序因此不必把 Playbook 排在最前。
      playbookRepository: () => playbookModule.repository,
      aiModule: aiModule,
      terminalMetadataStore: terminalMetadataStore,
    );
    cleanup.add(aiStorageAdapter.dispose, priority: _CleanupPriority.adapter);
    cleanup.add(aiStorageAdapter.shutdown, priority: _CleanupPriority.adapter);
    aiStorageAdapter.registerOnImportCallback(appSettings.init);
    aiStorageAdapter.registerOnImportCallback(shortcutCommandService.init);
    fullModeInitialization.add(
      start: (_) => aiStorageAdapter.init(),
      cancel: aiStorageAdapter.shutdown,
      description: 'AI storage preferences initialization failed',
    );

    ragSettingsAdapter = AppRagSettingsAdapter(appSettings, aiStorageAdapter);
    cleanup.add(ragSettingsAdapter.dispose, priority: _CleanupPriority.adapter);

    sftpService = SftpService(
      repositories: (
        connectionRepository: runtimeConnectionRepository,
        credentialRepository: runtimeCredentialRepository,
        hostKeyRepository: runtimeHostKeyRepository,
      ),
      transport: (
        nativeStreamConnector: sshNativeStreamConnector,
        peerIdResolver: _resolvePeerIdForConfig,
        tcpSocketConnector: (config, {required timeout}) =>
            sshOutboundNetworkService.connectSocket(
              config,
              timeout: timeout,
              globalMode: appSettings.sshOutboundNetworkMode,
              globalInterfaceName: appSettings.sshOutboundInterfaceName,
            ),
      ),
    );
    cleanup.add(sftpService.dispose, priority: _CleanupPriority.sftp);

    monitoringModule = monitoring.MonitoringModule();
    cleanup.add(monitoringModule.dispose, priority: _CleanupPriority.module);
    await monitoringModule.register(
      ModuleContext.fromMap({
        monitoring.MonitoringSshPort: AppMonitoringSshAdapter(sshService),
        monitoring.MonitoringConnectionCatalogPort:
            AppMonitoringConnectionCatalogAdapter(runtimeConnectionRepository),
        monitoring.MonitoringLoggerPort: AppMonitoringLoggerAdapter(logger),
        monitoring.MonitoringBackgroundPort: AppMonitoringBackgroundAdapter(
          appSettings,
        ),
      }),
    );

    mcpSettingsAdapter = AppMcpSettingsAdapter(appSettings);
    cleanup.add(mcpSettingsAdapter.dispose, priority: _CleanupPriority.adapter);

    // Do not open or migrate full-mode databases on a lightweight launch.
    await _registerFullModules(constructing: true);
    await appSettings.ensureCoreLoaded();
    await Future.wait<void>([
      _startModule(monitoringModule, 'mod_monitoring_ready'),
      if (!_lightweightDesktop) _activateFullModules(),
    ]);

    // ---- 3. 依赖已定值 service/repository 的装配 ----
    monitoringService = monitoringModule.service;
    // Directory observation is a public optional capability. Non-Android
    // composition never creates the bridge or subscribes to this stream.
    final catalog = runtimeConnectionRepository;
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        catalog is connection_core.ConnectionCatalogChanges) {
      final adapter = MonitoringWidgetAdapter.createForCurrentPlatform(
        monitoring: monitoringService,
        catalog: (catalog as connection_core.ConnectionCatalogChanges)
            .watchConnections(),
        onError: () =>
            logger.warning('Android widget snapshot synchronization failed'),
      )!;
      monitoringWidgetAdapter = adapter;
      aiStorageAdapter.registerOnImportCallback(
        adapter.invalidateConfiguration,
      );
      cleanup.add(() async {
        aiStorageAdapter.unregisterOnImportCallback(
          adapter.invalidateConfiguration,
        );
        await adapter.dispose();
      }, priority: _CleanupPriority.adapter);
    }
    aiSettingsAdapter = AppAiSettingsAdapter(appSettings);
    cleanup.add(aiSettingsAdapter.dispose, priority: _CleanupPriority.adapter);
    aiSshAdapter = AppAiSshAdapter(sshService);
    aiSftpAdapter = AppAiSftpAdapter(sftpService);
    aiMonitoringAdapter = AppAiMonitoringAdapter(monitoringService);
    aiClientSystemAdapter = AppAiClientSystemAdapter();
    aiHealthAdapter = AppAiHealthAdapter(aiClientSystemAdapter);
    aiWebViewAdapter = AppAiWebViewAdapter(delegate: webViewService);
    aiServerCatalogAdapter = AppAiServerCatalogAdapter(
      connectionRepository: runtimeConnectionRepository,
      credentialRepository: runtimeCredentialRepository,
      hostKeyRepository: runtimeHostKeyRepository,
      ssh: sshService,
      sftp: sftpService,
    );
    aiServerDiagnosticsAdapter = AppAiServerDiagnosticsAdapter(
      connectionRepository: runtimeConnectionRepository,
      ssh: sshService,
    );
    final aiDataProtectionAdapter = AppAiDataProtectionAdapter(
      DataProtectionService.instance,
    );
    final aiLoggerAdapter = AppAiLoggerAdapter(logger);
    await aiModule.register(
      ModuleContext.fromMap({
        feature_ai.AiStoragePort: aiStorageAdapter,
        feature_ai.AiSettingsPort: aiSettingsAdapter,
        feature_ai.AiTextProtectionPort: aiDataProtectionAdapter,
        feature_ai.AiLoggerPort: aiLoggerAdapter,
      }),
    );
    gateway = await AppCloudAgentGateway.load(runtimeNetworkIdentityService);
    cleanup.add(gateway.dispose, priority: _CleanupPriority.adapter);
    if (!_lightweightDesktop) _connectChat();
    StartupInstrumentation.instance.recordMark('mod_ai_ready');
  }

  /// Each fresh generation borrows the existing adapters, never their leases.
  Future<void> _registerFullModules({required bool constructing}) async {
    playbookModule = feature_playbook.PlaybookModule(
      databaseFactory: storage.playbookDatabase,
    );
    if (constructing) {
      cleanup.add(playbookModule.dispose, priority: _CleanupPriority.module);
    }
    await playbookModule.register(
      ModuleContext.fromMap({
        feature_playbook.PlaybookSettingsPort: playbookSettingsAdapter,
        feature_playbook.PlaybookConnectionCatalogPort:
            playbookConnectionCatalogAdapter,
        feature_playbook.PlaybookSshPort: AppPlaybookSshAdapter(sshService),
        feature_playbook.PlaybookLoggerPort: AppPlaybookLoggerAdapter(logger),
        feature_playbook.PlaybookDataProtectionPort:
            AppPlaybookDataProtectionAdapter(DataProtectionService.instance),
      }),
    );
    ragModule = feature_rag.RagModule(
      databaseFactory: storage.ragDatabase,
      cacheStoreFactory: storage.ragCacheStore,
    );
    if (constructing) {
      cleanup.add(ragModule.dispose, priority: _CleanupPriority.module);
    }
    await ragModule.register(
      ModuleContext.fromMap({
        feature_rag.RagSettingsPort: ragSettingsAdapter,
        feature_rag.RagLoggerPort: AppRagLoggerAdapter(logger),
      }),
    );
    mcpModule = feature_mcp.McpModule(databaseFactory: storage.mcpDatabase);
    if (constructing) {
      cleanup.add(mcpModule.dispose, priority: _CleanupPriority.module);
    }
    await mcpModule.register(
      ModuleContext.fromMap({
        feature_mcp.McpSettingsPort: mcpSettingsAdapter,
        feature_mcp.McpLoggerPort: AppMcpLoggerAdapter(logger),
        feature_mcp.McpToolRuntimePort: AppMcpToolRuntimeAdapter(
          // 工具图仍然是惰性的：只有首次 tools/list 或 tools/call 才会解析
          // AiChatRuntimeFactory，装配顺序前移不改变这一点。
          () => AppAiToolExecutorAdapter(
            aiChatRuntimeFactory.createToolService(),
          ),
        ),
      }),
    );
  }

  /// The three independent stores open in parallel before routes can read them.
  Future<void> _activateFullModules() async {
    await Future.wait<void>([
      _startModule(playbookModule, 'mod_playbook_ready'),
      _startModule(ragModule, 'mod_rag_ready'),
      _startModule(mcpModule, 'mod_mcp_ready'),
    ]);
  }

  /// Resolve the current generation of Playbook and RAG services.
  void _connectChat() {
    chat = feature_ai.AiChatRuntimeFactory(
      workspace: (
        storageService: aiStorageAdapter,
        playbookService: playbookModule.service,
        ragService: AppAiRagCapabilityAdapter(ragModule.service),
        appSettings: aiSettingsAdapter,
      ),
      host: (
        sshService: aiSshAdapter,
        sftpService: aiSftpAdapter,
        performanceMonitorService: aiMonitoringAdapter,
      ),
      client: (
        clientSystemToolService: aiClientSystemAdapter,
        clientHealthAdvisor: aiHealthAdapter,
        clientWebViewService: aiWebViewAdapter,
      ),
      services: (
        cloudGateway: gateway,
        traceRepository: null,
        serverCatalogService: aiServerCatalogAdapter,
        serverDiagnosticsService: aiServerDiagnosticsAdapter,
      ),
    );
  }

  /// Opening errors stay visible and never replace persistent stores with RAM.
  Future<void> _enterFullMode() async {
    if (chat != null) return;
    try {
      await _activateFullModules();
      _connectChat();
      developerDiagnosticsAdapter.attachFullMode(
        ragModule.service,
        mcpModule.service,
      );
      if (lifecycle.startPendingInitialization) fullModeInitialization.start();
    } catch (_) {
      await _releaseFullModules();
      rethrow;
    }
  }

  /// A live playbook retains its dependencies until execution is finished.
  Future<void> _leaveFullMode() async {
    if (chat == null) return;
    if (playbookModule.service.isRunning || playbookModule.service.isPaused) {
      await mcpModule.service.stop();
      return;
    }
    await _releaseFullModules();
  }

  /// Shut down tool dispatch before releasing the services its tools borrow.
  Future<void> _releaseFullModules() async {
    developerDiagnosticsAdapter.detachFullMode();
    chat = null;
    try {
      await mcpModule.dispose();
    } finally {
      await Future.wait<void>([playbookModule.dispose(), ragModule.dispose()]);
    }
    await _registerFullModules(constructing: false);
  }

  /// 单个 Module 的 `initialize` + `activate`，完成时记录一条 mark。
  ///
  /// 每个 Module 只在内部串行（激活必须在初始化之后），Module 之间由调用方并行，
  /// 因此首次数据库打开的成本不再互相排队。
  Future<void> _startModule(AppModule module, String mark) async {
    await module.initialize();
    await module.activate();
    StartupInstrumentation.instance.recordMark(mark);
  }
}
