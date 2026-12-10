import '../data/models/ai_settings_models.dart';
import '../llm/provider/llm_api_format.dart';

/// AI 连接设置的部分写入协议。
///
/// 存储实现只接收这一份更新对象。未提供的分区不落盘。分区内的 null
/// 保留已存储的值。助手模型和审核模型用空字符串清除；凭据用
/// [AiCredentialUpdate.clearApiKey] 和 [AiCredentialUpdate.clearQuarkApiKey]
/// 显式清除，省略凭据分区或传入 null 密钥都不会删除已保存的密钥。
final class AiConnectionSettingsUpdate {
  const AiConnectionSettingsUpdate({
    this.model,
    this.search,
    this.prompts,
    this.limits,
    this.credentials,
  });

  /// 用一份完整的非机密设置快照构造更新。不携带 API Key。
  factory AiConnectionSettingsUpdate.fromSettings(
    AiConnectionSettings settings,
  ) {
    return AiConnectionSettingsUpdate(
      model: AiModelSettingsUpdate(
        baseUrl: settings.baseUrl,
        model: settings.model,
        helperModel: settings.helperModel,
        auditModel: settings.auditModel,
        modelFallbackPolicy: settings.modelFallbackPolicy,
        contextWindowTokens: settings.contextWindowTokens,
        timeoutSeconds: settings.timeoutSeconds,
        deepSeekThinkingEnabled: settings.deepSeekThinkingEnabled,
        deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
        openAiReasoningEffort: settings.openAiReasoningEffort,
        apiFormat: settings.apiFormat,
      ),
      search: AiSearchSettingsUpdate(
        webSearchEnabled: settings.webSearchEnabled,
        webSearchMaxResults: settings.webSearchMaxResults,
        webSearchEngine: settings.webSearchEngine,
        quarkSearchEndpoint: settings.quarkSearchEndpoint,
      ),
      prompts: AiPromptSettingsUpdate(
        useCustomPrompts: settings.useCustomPrompts,
        customSystemPrompt: settings.customSystemPrompt,
        customPlannerPrompt: settings.customPlannerPrompt,
        customOperatorPrompt: settings.customOperatorPrompt,
        customExplorePrompt: settings.customExplorePrompt,
        customReviewerPrompt: settings.customReviewerPrompt,
        customSummarizerPrompt: settings.customSummarizerPrompt,
        customCoordinatorPrompt: settings.customCoordinatorPrompt,
      ),
      limits: AiLimitSettingsUpdate(
        multiAgentEnabled: settings.multiAgentEnabled,
        postToolReviewEnabled: settings.postToolReviewEnabled,
        multiAgentMaxAgents: settings.multiAgentMaxAgents,
        toolCallBudget: settings.toolCallBudget,
        agentLoopMode: settings.agentLoopMode,
        maxImageSizeBytes: settings.maxImageSizeBytes,
        maxFileSizeBytes: settings.maxFileSizeBytes,
      ),
    );
  }

  final AiModelSettingsUpdate? model;
  final AiSearchSettingsUpdate? search;
  final AiPromptSettingsUpdate? prompts;
  final AiLimitSettingsUpdate? limits;
  final AiCredentialUpdate? credentials;
}

/// 模型、上下文和接口格式的部分更新。
final class AiModelSettingsUpdate {
  const AiModelSettingsUpdate({
    required this.baseUrl,
    required this.model,
    this.helperModel,
    this.auditModel,
    this.modelFallbackPolicy,
    this.contextWindowTokens,
    this.timeoutSeconds,
    this.deepSeekThinkingEnabled,
    this.deepSeekReasoningEffort,
    this.openAiReasoningEffort,
    this.apiFormat,
  });

  final String baseUrl;
  final String model;

  /// null 保留原值，空字符串清除。
  final String? helperModel;

  /// null 保留原值，空字符串清除。
  final String? auditModel;
  final String? modelFallbackPolicy;
  final int? contextWindowTokens;
  final int? timeoutSeconds;
  final bool? deepSeekThinkingEnabled;
  final String? deepSeekReasoningEffort;
  final String? openAiReasoningEffort;
  final LlmApiFormat? apiFormat;
}

/// 网页搜索的部分更新。null 字段保留原值；null 的夸克地址不改已存地址。
final class AiSearchSettingsUpdate {
  const AiSearchSettingsUpdate({
    this.webSearchEnabled,
    this.webSearchMaxResults,
    this.webSearchEngine,
    this.quarkSearchEndpoint,
  });

  final bool? webSearchEnabled;
  final int? webSearchMaxResults;
  final String? webSearchEngine;
  final String? quarkSearchEndpoint;
}

/// 自定义提示词的部分更新。null 字段不写，空字符串会写空提示词。
final class AiPromptSettingsUpdate {
  const AiPromptSettingsUpdate({
    this.useCustomPrompts,
    this.customSystemPrompt,
    this.customPlannerPrompt,
    this.customOperatorPrompt,
    this.customExplorePrompt,
    this.customReviewerPrompt,
    this.customSummarizerPrompt,
    this.customCoordinatorPrompt,
  });

  final bool? useCustomPrompts;
  final String? customSystemPrompt;
  final String? customPlannerPrompt;
  final String? customOperatorPrompt;
  final String? customExplorePrompt;
  final String? customReviewerPrompt;
  final String? customSummarizerPrompt;
  final String? customCoordinatorPrompt;
}

/// 代理循环和上传限额的部分更新。null 字段保留原值。
final class AiLimitSettingsUpdate {
  const AiLimitSettingsUpdate({
    this.multiAgentEnabled,
    this.postToolReviewEnabled,
    this.multiAgentMaxAgents,
    this.toolCallBudget,
    this.agentLoopMode,
    this.maxImageSizeBytes,
    this.maxFileSizeBytes,
  });

  final bool? multiAgentEnabled;
  final bool? postToolReviewEnabled;
  final int? multiAgentMaxAgents;
  final int? toolCallBudget;
  final String? agentLoopMode;
  final int? maxImageSizeBytes;
  final int? maxFileSizeBytes;
}

/// 机密字段的部分更新。null 密钥表示不修改；清除必须显式打开对应标志。
/// 夸克密钥的空字符串也会清除。
final class AiCredentialUpdate {
  const AiCredentialUpdate({
    this.apiKey,
    this.selectedApiKeyId,
    this.clearApiKey = false,
    this.quarkApiKey,
    this.clearQuarkApiKey = false,
  });

  final String? apiKey;
  final String? selectedApiKeyId;
  final bool clearApiKey;
  final String? quarkApiKey;
  final bool clearQuarkApiKey;
}
