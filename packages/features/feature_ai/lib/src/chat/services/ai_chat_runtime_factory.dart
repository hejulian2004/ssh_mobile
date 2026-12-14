// AI Chat 运行时工厂；集中组装聊天编排器和工具服务，避免页面自行创建跨层依赖。

import 'package:feature_ai/src/tools/ai_tool_service.dart';
import 'package:app_core/app_core.dart' as app_core;
import 'package:feature_playbook/feature_playbook.dart';
import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:feature_ai/src/chat/chat_context_assembler.dart';
import 'package:feature_ai/src/chat/chat_orchestrator.dart';
import 'llm_chat_service.dart';
import 'package:feature_ai/src/chat/operational_memory_retriever.dart';
import 'package:feature_ai/src/skills/skill_index_service.dart';

import '../../domain/cloud_agent_port.dart';

/// Shared workspace dependencies for chat orchestration and view models.
typedef AiWorkspacePorts = ({
  AiStoragePort storageService,
  PlaybookAutomationPort playbookService,
  app_core.RagCapability ragService,
  AppSettings appSettings,
});

/// Shared host dependencies for chat orchestration and view models.
typedef AiHostPorts = ({
  SshService sshService,
  SftpService sftpService,
  PerformanceMonitorService performanceMonitorService,
});

class AiChatRuntimeFactory {
  final CloudAgentGateway? cloudGateway;

  /// 每次读取当前网关的会话，避免持有已释放的旧连接。
  CloudAgentSession? get cloudSession => cloudGateway?.session;
  final Set<String> _consentedChats = {};
  CloudAgentSession? _consentOwner;

  /// 切换网关会话时清除旧的会话授权。
  Set<String> get consentedChats {
    final current = cloudSession;
    if (!identical(current, _consentOwner)) {
      _consentOwner = current;
      _consentedChats.clear();
    }
    return _consentedChats;
  }

  final AiStoragePort storageService;
  final SshService sshService;
  final SftpService sftpService;
  final PerformanceMonitorService performanceMonitorService;
  final PlaybookAutomationPort playbookService;
  final app_core.RagCapability ragService;
  final AppSettings appSettings;
  final AgentTraceRepository? traceRepository;
  final ClientSystemToolAdapter? clientSystemToolService;
  final ClientHealthAdvisorAdapter? clientHealthAdvisor;
  final ClientWebViewAdapter? clientWebViewService;
  final ServerCatalogAdapter? serverCatalogService;
  final ServerDiagnosticsAdapter? serverDiagnosticsService;
  final SkillIndexService _skillIndexService = SkillIndexService();

  AiChatRuntimeFactory({
    required AiWorkspacePorts workspace,
    required AiHostPorts host,
    ({
      ClientSystemToolAdapter? clientSystemToolService,
      ClientHealthAdvisorAdapter? clientHealthAdvisor,
      ClientWebViewAdapter? clientWebViewService,
    })
    client = const (
      clientSystemToolService: null,
      clientHealthAdvisor: null,
      clientWebViewService: null,
    ),
    ({
      CloudAgentGateway? cloudGateway,
      AgentTraceRepository? traceRepository,
      ServerCatalogAdapter? serverCatalogService,
      ServerDiagnosticsAdapter? serverDiagnosticsService,
    })
    services = const (
      cloudGateway: null,
      traceRepository: null,
      serverCatalogService: null,
      serverDiagnosticsService: null,
    ),
  }) : storageService = workspace.storageService,
       playbookService = workspace.playbookService,
       ragService = workspace.ragService,
       appSettings = workspace.appSettings,
       sshService = host.sshService,
       sftpService = host.sftpService,
       performanceMonitorService = host.performanceMonitorService,
       clientSystemToolService = client.clientSystemToolService,
       clientHealthAdvisor = client.clientHealthAdvisor,
       clientWebViewService = client.clientWebViewService,
       cloudGateway = services.cloudGateway,
       traceRepository = services.traceRepository,
       serverCatalogService = services.serverCatalogService,
       serverDiagnosticsService = services.serverDiagnosticsService;

  ChatOrchestrator createOrchestrator() {
    return ChatOrchestrator(
      storageService: storageService,
      contextAssembler: ChatContextAssembler(storageService: storageService),
      memoryRetriever: OperationalMemoryRetriever(
        storageService: storageService,
        ragService: ragService,
        skillIndexService: _skillIndexService,
      ),
    );
  }

  LlmChatService createLlmChatService({
    required AiConnectionSettings settings,
    required String model,
    required String chatId,
    AppLanguage language = AppLanguage.zh,
  }) {
    return LlmChatService(
      storageService: storageService,
      toolService: createToolService(chatId: chatId),
      language: language,
      useCustomPrompts: settings.useCustomPrompts,
      customSystemPrompt: settings.customSystemPrompt,
      customPlannerPrompt: settings.customPlannerPrompt,
      customOperatorPrompt: settings.customOperatorPrompt,
      customExplorePrompt: settings.customExplorePrompt,
      customReviewerPrompt: settings.customReviewerPrompt,
      customSummarizerPrompt: settings.customSummarizerPrompt,
      customCoordinatorPrompt: settings.customCoordinatorPrompt,
    );
  }

  AiToolService createToolService({String? chatId}) {
    return AiToolService(
      storageService: storageService,
      sshService: sshService,
      sftpService: sftpService,
      performanceMonitorToolService: PerformanceMonitorToolService(
        performanceMonitorService,
      ),
      appSettings: appSettings,
      playbookService: playbookService,
      clientSystemToolService: clientSystemToolService,
      clientHealthAdvisor: clientHealthAdvisor,
      clientWebViewService: clientWebViewService,
      serverCatalogService: serverCatalogService,
      serverDiagnosticsService: serverDiagnosticsService,
      clientWebViewSessionId: chatId,
    );
  }
}
