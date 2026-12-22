import 'dart:async';

import 'package:app_core/app_core.dart';
import 'package:connection_core/connection_core.dart' as connection_core;
import 'package:feature_lan_share/feature_lan_share.dart' as feature_lan_share;
import 'package:feature_ai/feature_ai.dart' as feature_ai;
import 'package:feature_developer/feature_developer.dart' as feature_developer;
import 'package:feature_mcp/feature_mcp.dart' as feature_mcp;
import 'package:feature_monitoring/feature_monitoring.dart' as monitoring;
import 'package:feature_playbook/feature_playbook.dart' as feature_playbook;
import 'package:feature_rag/feature_rag.dart' as feature_rag;
import 'package:feature_webview/feature_webview.dart' as feature_webview;
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:ssh_core/ssh_core.dart';

import 'lan_share_feature_adapters.dart';
import 'monitoring_widget_adapter.dart';
import 'ai_external_capability_adapters.dart';
import 'ai_feature_adapters.dart';
import 'mcp_feature_adapters.dart';
import 'playbook_feature_adapters.dart';
import 'rag_feature_adapters.dart';
import 'webview_feature_adapters.dart';
import 'developer_feature_adapters.dart';
import 'realtime_media_feature_adapters.dart';
import 'ssh_outbound_network.dart';
import '../services/app_bootstrap_coordinator.dart';
import '../services/app_log_service.dart';
import '../services/app_settings.dart';
import '../services/network/network_identity_service.dart';
import '../services/sftp_service.dart';
import '../services/shortcut_command_service.dart';
import '../services/ssh_service.dart';
import '../services/terminal_session_metadata_store.dart';
import '../services/telemetry/network_telemetry_bridge.dart';
import '../services/telemetry/network_telemetry_connectivity.dart';
import '../services/telemetry/app_crash_telemetry_bridge.dart';
import '../services/telemetry/telemetry_span.dart';

part 'app_runtime_disposal.dart';

/// 应用生命周期运行时，持有 App Scope 基础设施与 Feature Module。
final class AppRuntime implements Disposable {
  /// 创建由 AppRuntime 独占的应用级资源集合。
  AppRuntime({
    required ({
      AppLogService appLogService,
      AppSettings appSettings,
      connection_core.ConnectionDatabase connectionDatabase,
      connection_core.ConnectionRepository connectionRepository,
      connection_core.CredentialRepository credentialRepository,
      connection_core.HostKeyRepository hostKeyRepository,
      NetworkIdentityService networkIdentityService,
      NetworkRuntime networkRuntime,
      NetworkFacade networkFacade,
      RealtimeClient realtimeClient,
      AppRealtimeMediaResources realtimeMediaResources,
      AppBootstrapCoordinator bootstrapCoordinator,
    })
    foundation,
    required ({
      ShortcutCommandService shortcutCommandService,
      TerminalSessionMetadataStore terminalSessionMetadataStore,
      SshSessionManager sshSessionManager,
      SshService sshService,
      SshNativeStreamConnector? sshNativeStreamConnector,
      SshOutboundNetworkService sshOutboundNetworkService,
      SftpService sftpService,
      monitoring.MonitoringModule monitoringModule,
      monitoring.MonitoringService monitoringService,
      MonitoringWidgetAdapter? monitoringWidgetAdapter,
      feature_playbook.PlaybookModule Function() playbookModule,
      AppPlaybookSettingsAdapter playbookSettingsAdapter,
      AppPlaybookConnectionCatalogAdapter playbookConnectionCatalogAdapter,
      feature_rag.RagModule Function() ragModule,
      AppRagSettingsAdapter ragSettingsAdapter,
      feature_mcp.McpModule Function() mcpModule,
      AppMcpSettingsAdapter mcpSettingsAdapter,
      feature_lan_share.LanShareModule lanShareModule,
      AppLanShareSettingsAdapter lanShareSettingsAdapter,
      feature_webview.ClientWebViewService webViewService,
      AppWebViewSettingsAdapter webViewSettingsAdapter,
      AppDeveloperLogAdapter developerLogAdapter,
      AppDeveloperSettingsAdapter developerSettingsAdapter,
      AppDeveloperDiagnosticsAdapter developerDiagnosticsAdapter,
    })
    services,
    required ({
      feature_ai.AiModule aiModule,
      AppAiStorageAdapter aiStorageAdapter,
      AppAiSettingsAdapter aiSettingsAdapter,
      AppAiSshAdapter aiSshAdapter,
      AppAiSftpAdapter aiSftpAdapter,
      AppAiMonitoringAdapter aiMonitoringAdapter,
      AppAiClientSystemAdapter aiClientSystemAdapter,
      AppAiHealthAdapter aiHealthAdapter,
      AppAiWebViewAdapter aiWebViewAdapter,
      AppAiServerCatalogAdapter aiServerCatalogAdapter,
      AppAiServerDiagnosticsAdapter aiServerDiagnosticsAdapter,
      feature_ai.AiChatRuntimeFactory Function() aiChatRuntimeFactory,
    })
    ai,
    required ({
      TelemetryClient? telemetryClient,
      TelemetryConnectivityMonitor? telemetryConnectivityMonitor,
      NetworkTelemetryBridge? networkTelemetryBridge,
      AppCrashTelemetryBridge? crashTelemetryBridge,
      TelemetryLogSink? telemetryLogSink,
      TelemetryTraceRegistry? telemetryTraceRegistry,
      Future<void> Function() awaitPendingInitialization,
      void Function(String event)? lifecycleObserver,
      void Function() disposeGateway,
      bool disposeLogger,
    })
    lifecycle,
  }) : appLogService = foundation.appLogService,
       appSettings = foundation.appSettings,
       connectionDatabase = foundation.connectionDatabase,
       connectionRepository = foundation.connectionRepository,
       credentialRepository = foundation.credentialRepository,
       hostKeyRepository = foundation.hostKeyRepository,
       networkIdentityService = foundation.networkIdentityService,
       networkRuntime = foundation.networkRuntime,
       networkFacade = foundation.networkFacade,
       realtimeClient = foundation.realtimeClient,
       realtimeMediaResources = foundation.realtimeMediaResources,
       bootstrapCoordinator = foundation.bootstrapCoordinator,
       shortcutCommandService = services.shortcutCommandService,
       terminalSessionMetadataStore = services.terminalSessionMetadataStore,
       sshSessionManager = services.sshSessionManager,
       sshService = services.sshService,
       sshNativeStreamConnector = services.sshNativeStreamConnector,
       sshOutboundNetworkService = services.sshOutboundNetworkService,
       sftpService = services.sftpService,
       monitoringModule = services.monitoringModule,
       monitoringService = services.monitoringService,
       monitoringWidgetAdapter = services.monitoringWidgetAdapter,
       _playbookModule = services.playbookModule,
       playbookSettingsAdapter = services.playbookSettingsAdapter,
       playbookConnectionCatalogAdapter =
           services.playbookConnectionCatalogAdapter,
       _ragModule = services.ragModule,
       ragSettingsAdapter = services.ragSettingsAdapter,
       _mcpModule = services.mcpModule,
       mcpSettingsAdapter = services.mcpSettingsAdapter,
       lanShareModule = services.lanShareModule,
       lanShareSettingsAdapter = services.lanShareSettingsAdapter,
       webViewService = services.webViewService,
       webViewSettingsAdapter = services.webViewSettingsAdapter,
       developerLogAdapter = services.developerLogAdapter,
       developerSettingsAdapter = services.developerSettingsAdapter,
       developerDiagnosticsAdapter = services.developerDiagnosticsAdapter,
       aiModule = ai.aiModule,
       aiStorageAdapter = ai.aiStorageAdapter,
       aiSettingsAdapter = ai.aiSettingsAdapter,
       aiSshAdapter = ai.aiSshAdapter,
       aiSftpAdapter = ai.aiSftpAdapter,
       aiMonitoringAdapter = ai.aiMonitoringAdapter,
       aiClientSystemAdapter = ai.aiClientSystemAdapter,
       aiHealthAdapter = ai.aiHealthAdapter,
       aiWebViewAdapter = ai.aiWebViewAdapter,
       aiServerCatalogAdapter = ai.aiServerCatalogAdapter,
       aiServerDiagnosticsAdapter = ai.aiServerDiagnosticsAdapter,
       _aiChatRuntimeFactory = ai.aiChatRuntimeFactory,
       telemetryClient = lifecycle.telemetryClient,
       telemetryConnectivityMonitor = lifecycle.telemetryConnectivityMonitor,
       networkTelemetryBridge = lifecycle.networkTelemetryBridge,
       crashTelemetryBridge = lifecycle.crashTelemetryBridge,
       telemetryLogSink = lifecycle.telemetryLogSink,
       telemetryTraceRegistry = lifecycle.telemetryTraceRegistry,
       _awaitPendingInitialization = lifecycle.awaitPendingInitialization,
       lifecycleObserver = lifecycle.lifecycleObserver,
       _disposeGateway = lifecycle.disposeGateway,
       disposeLogger = lifecycle.disposeLogger;

  /// App Scope 唯一的日志实现；当前由 AppLogService 适配 Core Contract。
  final AppLogService appLogService;

  /// 供新模块通过 Core Contract 获取同一个日志 Owner。
  AppLogger get logger => appLogService;

  final AppSettings appSettings;

  /// Connection 模块独立数据库，由 Runtime 创建并在数据库阶段关闭。
  final connection_core.ConnectionDatabase connectionDatabase;

  /// Connection 结构 Repository 的 App Scope 唯一实例。
  final connection_core.ConnectionRepository connectionRepository;

  /// Connection 凭据 Repository 的 App Scope 唯一实例。
  final connection_core.CredentialRepository credentialRepository;

  /// Host Key 信任 Repository 的 App Scope 唯一实例。
  final connection_core.HostKeyRepository hostKeyRepository;

  /// App Scope 唯一的网络运行时；其 native handle 只按 Capability 延迟创建。
  final NetworkRuntime networkRuntime;

  /// App Scope 唯一的 Network V2 身份 Owner。
  ///
  /// Ed25519（native transport）和 X25519（E2E）材料由同一个服务加载并
  /// 缓存；Feature 通过 Port 借用它，不自行生成或持久化本机身份。
  final NetworkIdentityService networkIdentityService;

  /// App Scope Realtime SDK owner; its backend borrows the NetworkRuntime handle.
  final RealtimeClient realtimeClient;

  /// App Shell media adapters borrowing the same NetworkRuntime owner.
  final AppRealtimeMediaResources realtimeMediaResources;

  /// App Scope 唯一业务网络门面；由组合根在 Feature 激活前装配。
  ///
  /// LAN、SSH、Realtime 和 Relay 只借用该门面/底层 Runtime，不能重新
  /// configure、stop 或 dispose native runtime。
  final NetworkFacade networkFacade;

  /// 启动协调器属于 App Shell，负责首帧前后的核心初始化状态。
  final AppBootstrapCoordinator bootstrapCoordinator;
  final ShortcutCommandService shortcutCommandService;

  /// SSH 关闭后排空并释放的 App Scope 偏好/终端元数据 Owner。
  final TerminalSessionMetadataStore terminalSessionMetadataStore;
  // 旧 API 兼容视图；实际 App Scope Owner 由下方的 SshSessionManager 字段表达。
  final SshService sshService;

  /// App Scope 唯一 SSH Manager；旧 [sshService] 是同一实例的兼容类型视图。
  final SshSessionManager sshSessionManager;

  /// App Scope 的 native SSH ReliableStream 连接器；null 表示未启用 native 传输。
  final SshNativeStreamConnector? sshNativeStreamConnector;

  /// App Scope 的 SSH 出站直连与指定物理网卡服务。
  final SshOutboundNetworkService sshOutboundNetworkService;

  final SftpService sftpService;

  /// Monitoring Module 的 App Scope Owner；Module 不在激活时默认轮询。
  final monitoring.MonitoringModule monitoringModule;

  /// Monitoring Module 创建的唯一监控服务实例。
  final monitoring.MonitoringService monitoringService;

  /// Android-only latest-snapshot borrower, released before its monitor.
  final MonitoringWidgetAdapter? monitoringWidgetAdapter;

  /// Playbook Module 的唯一 App Scope Owner。
  feature_playbook.PlaybookModule get playbookModule => _playbookModule();
  final feature_playbook.PlaybookModule Function() _playbookModule;

  /// 供 Playbook Route Scope 使用的设置适配器，不拥有 AppSettings。
  final AppPlaybookSettingsAdapter playbookSettingsAdapter;

  /// 供 Playbook Route Scope 使用的连接目录适配器，不拥有底层 Repository。
  final AppPlaybookConnectionCatalogAdapter playbookConnectionCatalogAdapter;

  /// 旧 Runtime API 兼容视图；实际 Service Owner 是 [playbookModule]。
  feature_playbook.PlaybookService get playbookService =>
      playbookModule.service;

  /// RAG Module 的唯一 App Scope Owner。
  feature_rag.RagModule get ragModule => _ragModule();
  final feature_rag.RagModule Function() _ragModule;

  /// 供 RAG Route Scope 使用的设置适配器，不拥有 AppSettings 或安全存储。
  final AppRagSettingsAdapter ragSettingsAdapter;

  /// 旧 Runtime API 兼容视图；实际 Service Owner 是 [ragModule]。
  feature_rag.RagService get ragService => ragModule.service;

  /// MCP Module 的唯一 App Scope Owner；Module 独占 mcp.db 和 Server。
  feature_mcp.McpModule get mcpModule => _mcpModule();
  final feature_mcp.McpModule Function() _mcpModule;

  /// MCP Module 使用的设置适配器，不拥有 AppSettings。
  final AppMcpSettingsAdapter mcpSettingsAdapter;

  /// 旧 Runtime API 兼容视图；实际 Owner 是 [mcpModule]。
  feature_mcp.McpServerController get mcpServerController => mcpModule.service;

  /// LAN Share Module 的唯一 App Scope Owner。
  final feature_lan_share.LanShareModule lanShareModule;

  /// 由 Runtime 持有的设置适配器；Module 只消费其 Port。
  final AppLanShareSettingsAdapter lanShareSettingsAdapter;

  /// WebView Feature 的 App Scope 会话服务；按聊天 ID 管理 Controller。
  final feature_webview.ClientWebViewService webViewService;

  /// WebView 页面消费的设置 Port，不拥有底层 AppSettings。
  final AppWebViewSettingsAdapter webViewSettingsAdapter;

  /// Developer Feature 的 App Shell Port 适配器；不把旧服务类型泄漏给页面。
  final AppDeveloperLogAdapter developerLogAdapter;
  final AppDeveloperSettingsAdapter developerSettingsAdapter;
  final AppDeveloperDiagnosticsAdapter developerDiagnosticsAdapter;

  /// 供 Provider 注册的开发者日志能力。
  feature_developer.DeveloperLogPort get developerLogPort =>
      developerLogAdapter;

  /// 供 Provider 注册的开发者设置能力。
  feature_developer.DeveloperSettingsPort get developerSettingsPort =>
      developerSettingsAdapter;

  /// 供 Provider 注册的开发者诊断能力。
  feature_developer.DeveloperDiagnosticsPort get developerDiagnosticsPort =>
      developerDiagnosticsAdapter;

  /// Telemetry 客户端运行时（若已启用）。
  final TelemetryClient? telemetryClient;

  /// App Scope owner of the connectivity subscription that triggers recovery.
  final TelemetryConnectivityMonitor? telemetryConnectivityMonitor;

  /// App Scope network telemetry borrower; disposed before its telemetry client.
  final NetworkTelemetryBridge? networkTelemetryBridge;

  /// App Scope owner of the process-global Flutter/platform crash wrappers.
  /// It is disposed before [telemetryClient] so queued reports can finish
  /// their durable SQLite write and asynchronous flush.
  final AppCrashTelemetryBridge? crashTelemetryBridge;

  /// Structured error sink attached to [appLogService] by the composition
  /// root. The sink is independent from the local app-log database and is
  /// closed before the TelemetryClient it borrows.
  final TelemetryLogSink? telemetryLogSink;

  /// App Scope owner for SSH↔network operation trace contexts.
  final TelemetryTraceRegistry? telemetryTraceRegistry;

  /// AI Module 的唯一 App Scope Owner；ai.db 只在首次 AI 使用时打开。
  final feature_ai.AiModule aiModule;

  /// AI Route 使用的 App Shell Port 适配器；它们不拥有底层 App 资源。
  final AppAiStorageAdapter aiStorageAdapter;
  final AppAiSettingsAdapter aiSettingsAdapter;
  final AppAiSshAdapter aiSshAdapter;
  final AppAiSftpAdapter aiSftpAdapter;
  final AppAiMonitoringAdapter aiMonitoringAdapter;
  final AppAiClientSystemAdapter aiClientSystemAdapter;
  final AppAiHealthAdapter aiHealthAdapter;
  final AppAiWebViewAdapter aiWebViewAdapter;
  final AppAiServerCatalogAdapter aiServerCatalogAdapter;
  final AppAiServerDiagnosticsAdapter aiServerDiagnosticsAdapter;

  /// Resolves the chat factory for the current full-mode generation.
  feature_ai.AiChatRuntimeFactory get aiChatRuntimeFactory =>
      _aiChatRuntimeFactory();
  final feature_ai.AiChatRuntimeFactory Function() _aiChatRuntimeFactory;

  /// 旧 API 兼容外观；实际接收器 Owner 是 [lanShareModule]。
  feature_lan_share.LanReceiverCoordinator get lanReceiverCoordinator =>
      lanShareModule.coordinator;

  /// AppRuntimeFactory 追踪的非阻塞首帧初始化屏障。
  ///
  /// 该屏障只等待已经启动的任务，不会在关闭阶段重新调用任何初始化入口。
  final Future<void> Function() _awaitPendingInitialization;

  /// 仅供生命周期回归测试观察 Owner 释放顺序；观察器异常不能改变释放行为。
  final void Function(String event)? lifecycleObserver;

  /// 是否在释放阶段关闭 AppLogService。
  ///
  /// 默认 [true]，保持生产行为（Logger 最后释放）。AppLogService 是全局单例，
  /// dispose 后无法再次使用；回归测试可以关闭该开关，避免销毁跨用例共享的
  /// 单例日志实例。
  final bool disposeLogger;
  final void Function() _disposeGateway;

  Future<void>? _disposeFuture;
  bool _disposed = false;

  /// 当前 Runtime 是否已经开始释放资源。
  bool get isDisposed => _disposed;

  /// 按“适配器 → Module → Realtime → SFTP → SSH → Network → 数据库/设置 → Logger”顺序释放资源。
  ///
  /// 每个资源组即使释放失败也会继续执行后续释放，最后重新抛出第一个
  /// 错误，避免一个异常导致其他连接、Timer 或数据库句柄永久泄漏。
  @override
  Future<void> dispose() {
    final inFlight = _disposeFuture;
    if (inFlight != null) return inFlight;

    _disposed = true;
    _disposeGateway();
    final future = _disposeResources();
    _disposeFuture = future;
    return future;
  }
}
