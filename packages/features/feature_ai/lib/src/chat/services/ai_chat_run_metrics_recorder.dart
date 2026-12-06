import 'package:feature_ai/src/agent/agent_model_profile.dart';
import 'package:feature_ai/src/domain/ai_compat.dart';

import 'ai_chat_generation_runner.dart';
import 'llm_chat_service.dart';

/// Context captured for one chat run before the provider returns its outcome.
final class AiChatRunMetricsContext {
  const AiChatRunMetricsContext({
    required this.modelProfile,
    required this.model,
    required this.startedAt,
    required this.ragHits,
  });

  final AgentModelProfile modelProfile;
  final String model;
  final DateTime startedAt;
  final int ragHits;
}

class AiChatRunMetricsRecorder {
  final AiStoragePort _storageService;

  const AiChatRunMetricsRecorder(this._storageService);

  static const _emptyStats = LlmRunStats(
    promptTokens: 0,
    completionTokens: 0,
    totalTokens: 0,
    elapsedMs: 0,
    usageFromProvider: false,
    contextTokensBeforeCompression: 0,
    contextWindowTokens: 0,
    compressed: false,
  );

  Future<void> record(
    AiChatRunMetricsContext context,
    AiChatRunResult result, {
    required DateTime finishedAt,
  }) async {
    final successfulRun = result is AiChatRunSuccess ? result : null;
    final reportedStats = successfulRun?.runStats;
    final stats = reportedStats ?? _emptyStats;
    final model = context.model;
    final startedAt = context.startedAt;
    final runId = result.runId.trim();
    final helperModel = context.modelProfile.resolve(AgentModelRole.helper);
    final auditModel = context.modelProfile.resolve(AgentModelRole.audit);

    await _storageService.saveAgentRunMetrics(
      AgentRunMetrics(
        id: runId.isNotEmpty
            ? runId
            : 'run-${startedAt.microsecondsSinceEpoch}',
        startedAt: startedAt,
        finishedAt: finishedAt,
        model: model,
        helperModel: helperModel == model ? '' : helperModel,
        auditModel: auditModel == model ? '' : auditModel,
        promptTokens: stats.promptTokens,
        completionTokens: stats.completionTokens,
        totalTokens: stats.totalTokens,
        elapsedMs:
            reportedStats?.elapsedMs ??
            finishedAt.difference(startedAt).inMilliseconds,
        toolCalls: stats.toolCalls,
        cacheHits: stats.cacheHits,
        dedupBlockedCalls: stats.dedupBlockedCalls,
        ragHits: context.ragHits,
        approvalCount: stats.approvalCount,
        approvedCount: stats.approvedCount,
        auditCount: stats.auditEscalationLevel,
        helperFanout: stats.helperFanout,
        success: successfulRun?.succeeded ?? false,
        selectedToolSet: stats.selectedToolSet,
        memorySources: stats.memorySources,
      ),
    );
  }
}
