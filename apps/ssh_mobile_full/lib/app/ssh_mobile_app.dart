import 'dart:async';

import 'package:connection_core/connection_core.dart' as connection_core;
import 'package:feature_connection/feature_connection.dart'
    as feature_connection;
import 'package:feature_ai/feature_ai.dart' as feature_ai;
import 'package:app_core/app_core.dart' as app_core;
import 'package:feature_developer/feature_developer.dart' as feature_developer;
import 'package:feature_lan_share/feature_lan_share.dart' as feature_lan_share;
import 'package:feature_mcp/feature_mcp.dart' as feature_mcp;
import 'package:feature_playbook/feature_playbook.dart' as feature_playbook;
import 'package:feature_rag/feature_rag.dart' as feature_rag;
import 'package:feature_sftp/feature_sftp.dart' as feature_sftp;
import 'package:feature_terminal/feature_terminal.dart';
import 'package:feature_webview/feature_webview.dart' as feature_webview;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:ssh_core/ssh_core.dart';

import '../features/settings/viewmodels/settings_viewmodel.dart';
import '../features/startup/viewmodels/startup_viewmodel.dart';
import 'package:ssh_mobile/features/home/views/home_screen.dart';
import 'package:ssh_mobile/features/startup/views/startup_screen.dart';
import '../services/app_settings.dart';
import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';
import '../services/app_log_service.dart';
import '../utils/startup_instrumentation.dart';
import 'app_runtime.dart';
import 'android_system_documents.dart';
import 'lan_system_notification_host.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart'
    show DesktopInputSharingChannel;
import 'input_sharing_entry.dart';
import 'monitoring_widget_navigation_host.dart';
import 'package:feature_system_admin/feature_system_admin.dart' as system_admin;
import 'system_admin_feature_adapters.dart';
import 'connection_feature_adapters.dart';
import 'lan_share_feature_adapters.dart';
import 'terminal_feature_adapters.dart';
import 'sftp_feature_adapters.dart';
import 'rag_feature_adapters.dart';
import 'screen_share_route_scope.dart';
import 'ssh_outbound_network.dart';
import 'screen_share_background_host.dart';
import 'screen_share_entry_coordinator.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'navigation/app_route_contributions.dart';

part 'ssh_mobile_app_theme.dart';
part 'ssh_mobile_app_routes.dart';

/// App Shell。它只消费由 [AppRuntime] 创建的 App Scope 实例。
class SshMobileApp extends StatefulWidget {
  const SshMobileApp({super.key, this.runtime, this.onStartupReady});

  /// 真实入口始终传入 Runtime；可空仅保留旧的构造型 smoke test 兼容面。
  final AppRuntime? runtime;

  /// Releases the bootstrap overlay once the initial route is ready.
  final VoidCallback? onStartupReady;

  @override
  State<SshMobileApp> createState() => _SshMobileAppState();
}

class _SshMobileAppState extends State<SshMobileApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final ValueNotifier<bool> _startupReady = ValueNotifier(false);

  void _notifyStartupReady() {
    if (!mounted) return;
    _startupReady.value = true;
    unawaited(_inputSharing?.restore());
    widget.onStartupReady?.call();
  }

  AppTerminalSettingsAdapter? _terminalSettingsAdapter;
  AppTerminalShortcutAdapter? _terminalShortcutAdapter;
  AppConnectionRepositoryAdapter? _connectionRepositoryAdapter;
  AppConnectionCredentialAdapter? _connectionCredentialAdapter;
  AppConnectionHostKeyAdapter? _connectionHostKeyAdapter;
  AppConnectionRuntimeAdapter? _connectionRuntimeAdapter;
  AppConnectionVerificationAdapter? _connectionVerificationAdapter;
  ScreenShareEntryCoordinator? _lanScreenShareAdapter;
  AppInputSharingEntry? _inputSharing;
  final AndroidSystemDocuments _androidDocuments = AndroidSystemDocuments();

  @override
  void initState() {
    super.initState();
    // 首帧段观测点：Runtime 已移交、App Shell 开始挂载的时刻。
    StartupInstrumentation.instance.recordMark('app_shell_mounted');
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _runtime.appSettings.addListener(_syncMcpMode);
      _syncMcpMode();
    });
  }

  bool? _lightweight;

  /// The factory has loaded core preferences. Leave the saved MCP opt-in
  /// untouched and use the controller's serialized start/stop transitions.
  void _syncMcpMode() {
    final settings = _runtime.appSettings;
    final lightweight =
        DesktopInputSharingChannel.supported && settings.lightweightMode;
    if (_lightweight == lightweight) return;
    if (_lightweight != null) setState(() {});
    _lightweight = lightweight;
    if (!lightweight && settings.mcpServerEnabled) {
      unawaited(_runtime.mcpServerController.start());
    }
  }

  AppRuntime get _runtime {
    final runtime = widget.runtime;
    if (runtime == null) {
      throw StateError('SshMobileApp requires an AppRuntime to build.');
    }
    return runtime;
  }

  DateTime? _pausedAt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final now = DateTime.now();
      final bgDuration = _pausedAt != null
          ? now.difference(_pausedAt!).inMilliseconds
          : 0;
      _pausedAt = null;
      _runtime.telemetryClient?.onAppForeground();
      unawaited(
        _runtime.telemetryClient?.record(
          event: app_core.TelemetryEvents.appLifecycleForegrounded,
          properties: {'background_duration_ms': bgDuration},
        ),
      );
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_pausedAt == null && state == AppLifecycleState.paused) {
        _pausedAt = DateTime.now();
      }
      _runtime.telemetryClient?.onAppBackground();
      unawaited(
        _runtime.telemetryClient?.record(
          event: app_core.TelemetryEvents.appLifecycleBackgrounded,
          properties: {
            'active_sessions': _runtime.sshService.activeSubscriptionCount,
          },
        ),
      );
      unawaited(_runtime.aiStorageAdapter.flushPendingWrites());
    }
    if (state == AppLifecycleState.detached &&
        _runtime.mcpModule.state == app_core.ModuleState.active) {
      unawaited(_runtime.mcpServerController.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime?.appSettings.removeListener(_syncMcpMode);
    _startupReady.dispose();
    _terminalSettingsAdapter?.dispose();
    _terminalShortcutAdapter?.dispose();
    final runtime = widget.runtime;
    if (runtime != null) {
      unawaited(() async {
        try {
          await _inputSharing?.close();
        } finally {
          try {
            await _lanScreenShareAdapter?.close();
          } finally {
            await runtime.dispose();
          }
        }
      }());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = _runtime;
    if (DesktopInputSharingChannel.supported) {
      _inputSharing ??= AppInputSharingEntry(runtime, _navigatorKey);
    }
    _lanScreenShareAdapter ??= ScreenShareEntryCoordinator(
      runtime: runtime,
      navigatorKey: _navigatorKey,
    );
    final terminalSettings = _terminalSettingsAdapter ??=
        AppTerminalSettingsAdapter(runtime.appSettings);
    final terminalShortcuts = _terminalShortcutAdapter ??=
        AppTerminalShortcutAdapter(runtime.shortcutCommandService);
    final terminalConnections = AppTerminalConnectionAdapter(
      navigatorKey: _navigatorKey,
      connectionRepository: runtime.connectionRepository,
      sshService: runtime.sshService,
    );
    final terminalLogger = AppTerminalLoggerAdapter(runtime.appLogService);
    final lanLogger = AppLanShareLoggerAdapter(runtime.appLogService);
    _connectionRepositoryAdapter ??= AppConnectionRepositoryAdapter(
      primary: runtime.connectionRepository,
    );
    _connectionCredentialAdapter ??= AppConnectionCredentialAdapter(
      primary: runtime.credentialRepository,
    );
    _connectionHostKeyAdapter ??= AppConnectionHostKeyAdapter(
      primary: runtime.hostKeyRepository,
    );
    _connectionRuntimeAdapter ??= AppConnectionRuntimeAdapter(
      sshServiceFactory: () => runtime.sshService,
      sftpServiceFactory: () => runtime.sftpService,
      monitoringServiceFactory: () => runtime.monitoringService,
    );
    _connectionVerificationAdapter ??= AppConnectionVerificationAdapter(
      credentialRepository: runtime.credentialRepository,
      hostKeyRepository: runtime.hostKeyRepository,
      logger: runtime.appLogService,
      connectors: (
        connector: null,
        tcpSocketConnector: (config, {required timeout}) =>
            runtime.sshOutboundNetworkService.connectSocket(
              config,
              timeout: timeout,
              globalMode: runtime.appSettings.sshOutboundNetworkMode,
              globalInterfaceName: runtime.appSettings.sshOutboundInterfaceName,
            ),
      ),
    );
    final full =
        !DesktopInputSharingChannel.supported ||
        !runtime.appSettings.lightweightMode;
    return MultiProvider(
      providers: [
        // Runtime 已经拥有这些实例，.value 防止 Provider 误替它们释放。
        Provider<AppRuntime>.value(value: runtime),
        Provider<feature_connection.ConnectionOutboundNetworkPort>(
          create: (_) => _AppConnectionOutboundNetworkPort(
            runtime.sshOutboundNetworkService,
            runtime.appSettings,
          ),
        ),
        Provider<connection_core.ConnectionRepository>.value(
          value: runtime.connectionRepository,
        ),
        Provider<connection_core.CredentialRepository>.value(
          value: runtime.credentialRepository,
        ),
        Provider<connection_core.HostKeyRepository>.value(
          value: runtime.hostKeyRepository,
        ),
        Provider<SshSessionManager>.value(value: runtime.sshSessionManager),
        ListenableProvider<TerminalSettingsPort>.value(value: terminalSettings),
        ListenableProvider<TerminalShortcutPort>.value(
          value: terminalShortcuts,
        ),
        Provider<TerminalConnectionPort>.value(value: terminalConnections),
        Provider<TerminalLoggerPort>.value(value: terminalLogger),
        ChangeNotifierProvider.value(value: runtime.appLogService),
        ChangeNotifierProvider.value(value: runtime.aiStorageAdapter),
        ChangeNotifierProvider.value(value: runtime.appSettings),
        ChangeNotifierProvider<feature_webview.ClientWebViewService>.value(
          value: runtime.webViewService,
        ),
        ListenableProvider<feature_webview.WebViewSettingsPort>.value(
          value: runtime.webViewSettingsAdapter,
        ),
        ListenableProvider<feature_developer.DeveloperLogPort>.value(
          value: runtime.developerLogPort,
        ),
        ListenableProvider<feature_developer.DeveloperSettingsPort>.value(
          value: runtime.developerSettingsPort,
        ),
        ListenableProvider<feature_developer.DeveloperDiagnosticsPort>.value(
          value: runtime.developerDiagnosticsPort,
        ),
        InheritedProvider<feature_ai.AiStoragePort>.value(
          value: runtime.aiStorageAdapter,
        ),
        ListenableProvider<feature_ai.AiSettingsPort>.value(
          value: runtime.aiSettingsAdapter,
        ),
        Provider<feature_ai.AiSshPort>.value(value: runtime.aiSshAdapter),
        Provider<feature_ai.AiSftpPort>.value(value: runtime.aiSftpAdapter),
        Provider<feature_ai.AiMonitoringPort>.value(
          value: runtime.aiMonitoringAdapter,
        ),
        Provider<feature_ai.AiClientSystemPort>.value(
          value: runtime.aiClientSystemAdapter,
        ),
        Provider<feature_ai.AiHealthPort>.value(value: runtime.aiHealthAdapter),
        Provider<feature_ai.AiWebViewPort>.value(
          value: runtime.aiWebViewAdapter,
        ),
        Provider<feature_ai.AiServerCatalogPort>.value(
          value: runtime.aiServerCatalogAdapter,
        ),
        Provider<feature_ai.AiServerDiagnosticsPort>.value(
          value: runtime.aiServerDiagnosticsAdapter,
        ),
        if (full)
          Provider<feature_ai.AiChatRuntimeFactory>.value(
            value: runtime.aiChatRuntimeFactory,
          ),
        if (full)
          Provider<app_core.RagCapability>.value(
            value: AppAiRagCapabilityAdapter(runtime.ragService),
          ),
        ListenableProvider<feature_lan_share.LanShareSettingsPort>.value(
          value: runtime.lanShareSettingsAdapter,
        ),
        Provider<feature_lan_share.LanShareLoggerPort>.value(value: lanLogger),
        Provider<feature_lan_share.LanShareModule>.value(
          value: runtime.lanShareModule,
        ),
        if (_inputSharing case final input?)
          Provider<feature_lan_share.LanShareInputSharingPort>.value(
            value: input,
          ),
        Provider<feature_lan_share.LanShareScreenSharePort>.value(
          value: _lanScreenShareAdapter!,
        ),
        Provider<feature_sftp.SftpDocumentAccessPort>.value(
          value: _androidDocuments.sftp,
        ),
        Provider<feature_lan_share.LanDocumentAccessPort>.value(
          value: _androidDocuments.lan,
        ),
        ListenableProvider<feature_playbook.PlaybookSettingsPort>.value(
          value: runtime.playbookSettingsAdapter,
        ),
        ListenableProvider<
          feature_playbook.PlaybookConnectionCatalogPort
        >.value(value: runtime.playbookConnectionCatalogAdapter),
        ChangeNotifierProvider.value(value: runtime.bootstrapCoordinator),
        ChangeNotifierProvider.value(value: runtime.shortcutCommandService),
        ChangeNotifierProvider.value(value: runtime.sshService),
        ChangeNotifierProvider.value(value: runtime.sftpService),
        ChangeNotifierProvider.value(value: runtime.monitoringService),
        if (full) ChangeNotifierProvider.value(value: runtime.playbookService),
        if (full)
          ListenableProvider<feature_playbook.PlaybookAutomationPort>.value(
            value: runtime.playbookService,
          ),
        ListenableProvider<feature_rag.RagSettingsPort>.value(
          value: runtime.ragSettingsAdapter,
        ),
        if (full)
          ChangeNotifierProvider<feature_rag.RagService>.value(
            value: runtime.ragService,
          ),
        if (full)
          ListenableProvider<feature_rag.RagCapability>.value(
            value: runtime.ragService,
          ),
        if (full)
          ChangeNotifierProvider<feature_mcp.McpServerController>.value(
            value: runtime.mcpModule.service,
          ),
        ListenableProvider<feature_mcp.McpSettingsPort>.value(
          value: runtime.mcpSettingsAdapter,
        ),
        ChangeNotifierProvider<feature_lan_share.LanReceiverCoordinator>.value(
          value: runtime.lanReceiverCoordinator,
        ),
      ],
      child: Builder(builder: (context) => _buildApp(context)),
    );
  }

  Widget _buildApp(BuildContext context) => _buildAppWithRoutes(context);
}

final class _AppConnectionOutboundNetworkPort
    implements feature_connection.ConnectionOutboundNetworkPort {
  const _AppConnectionOutboundNetworkPort(this._service, this._settings);

  final SshOutboundNetworkService _service;
  final AppSettings _settings;

  /// Enumerate available physical adapters for the connection editor.
  @override
  Future<List<feature_connection.ConnectionOutboundInterface>>
  listPhysicalInterfaces() async {
    final interfaces = await _service.listPhysicalInterfaces();
    final isEnglish = _settings.language == AppLanguage.en;
    return [
      for (final iface in interfaces)
        feature_connection.ConnectionOutboundInterface(
          name: iface.name,
          label: iface.displayLabel(isEnglish: isEnglish),
        ),
    ];
  }
}
