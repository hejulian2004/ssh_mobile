part of '../llm_chat_service.dart';

extension LlmChatServiceUtils on LlmChatService {
  LlmTraceEvent _toolExposureTrace(
    ToolExposureSelection selection,
    ToolExposureContext context,
  ) {
    final hiddenTools = selection.decisions.where(
      (decision) => !decision.selected,
    );
    var hiddenCount = 0;
    final hiddenReasons = <String, int>{};
    for (final tool in hiddenTools) {
      hiddenCount++;
      for (final reason in tool.blockedBy) {
        hiddenReasons[reason] = (hiddenReasons[reason] ?? 0) + 1;
      }
    }
    return LlmTraceEvent(
      kind: 'tool_exposure',
      title: 'Tool exposure selection',
      content: _prettyJson({
        'requestedCapabilities': selection.requestedCapabilities
            .map((item) => item.name)
            .toList(),
        'selectedTools': selection.tools.map((tool) => tool.name).toList(),
        'hiddenToolsCount': hiddenCount,
        'topHiddenReasons': hiddenReasons,
        'planMode': context.planMode,
        'hasApprovedPlan': context.hasApprovedPlan,
        'hasWebViewSession': context.hasWebViewSession,
        'selectedConnectionIdsCount': context.selectedConnectionIds.length,
      }),
    );
  }

  Future<MultiAgentRunResult?> _coordinateInitialAgents(
    LlmProviderAdapter provider,
    List<Map<String, dynamic>> messages,
    ({AiConnectionSettings settings, String apiKey, String helperModel})
    request,
    ({bool planMode, LlmCancellationToken? cancellationToken}) controls,
  ) {
    final (:settings, :apiKey, :helperModel) = request;
    final (:planMode, :cancellationToken) = controls;

    Future<String> complete(
      List<Map<String, dynamic>> roleMessages, {
      required bool thinkingEnabled,
      required String reasoningEffort,
    }) async {
      final response = await provider.complete(
        LlmProviderRequest(
          baseUrl: settings.baseUrl,
          apiKey: apiKey,
          model: helperModel,
          messages: roleMessages,
          deepSeekThinkingEnabled: thinkingEnabled,
          deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
          openAiReasoningEffort: reasoningEffort,
          cancellationToken: cancellationToken,
          timeoutSeconds: settings.timeoutSeconds,
        ),
      );
      return response.text;
    }

    return multiAgentCoordinator.run(
      MultiAgentRunRequest(
        messages: messages,
        policy: MultiAgentRunPolicy(
          enabled: settings.multiAgentEnabled || planMode,
          maxAgents: planMode ? 5 : settings.multiAgentMaxAgents,
          planMode: planMode,
        ),
        callbacks: MultiAgentRunCallbacks(
          classify: (classificationMessages) => complete(
            classificationMessages,
            thinkingEnabled: false,
            reasoningEffort: 'low',
          ),
          complete: (role, roleMessages, {required thinkingSettings}) =>
              complete(
                roleMessages,
                thinkingEnabled: thinkingSettings.thinkingEnabled,
                reasoningEffort: thinkingSettings.reasoningEffort,
              ),
        ),
        context: MultiAgentRunContext(
          checkCancelled: cancellationToken?.throwIfCancelled,
          language: language,
          prompts: (
            planner: plannerPrompt,
            operator: operatorPrompt,
            explore: explorePrompt,
            reviewer: reviewerPrompt,
            summarizer: summarizerPrompt,
            coordinator: coordinatorPrompt,
          ),
        ),
      ),
    );
  }

  LlmRunStats _modelRoundStats(
    ({String answer, List<Map<String, dynamic>> messages, LlmTokenUsage? usage})
    result,
    ({
      DateTime startedAt,
      int initialTokens,
      int windowTokens,
      bool compressed,
      List<String> selectedTools,
      List<String> memorySources,
    })
    context,
    ({
      ToolLoopController loop,
      LlmToolBudgetController budget,
      int toolCalls,
      int helpers,
    })
    tools,
    AgentLoopGuard guard,
  ) {
    final elapsedMs = DateTime.now()
        .difference(context.startedAt)
        .inMilliseconds;
    final usage = result.usage;
    final promptTokens =
        usage?.promptTokens ??
        LlmChatService.estimateMessagesTokens(result.messages);
    final completionTokens =
        usage?.completionTokens ??
        LlmChatService.estimateTextTokens(result.answer);
    return LlmRunStats(
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: usage?.totalTokens ?? promptTokens + completionTokens,
      elapsedMs: elapsedMs,
      usageFromProvider: usage != null,
      promptCacheHitTokens: usage?.promptCacheHitTokens,
      promptCacheMissTokens: usage?.promptCacheMissTokens,
      reasoningTokens: usage?.reasoningTokens,
      contextTokensBeforeCompression: context.initialTokens,
      contextWindowTokens: context.windowTokens,
      compressed: context.compressed,
      toolCalls: tools.toolCalls,
      cacheHits: tools.loop.cacheHitCount,
      dedupBlockedCalls: tools.loop.dedupBlockedCount,
      helperFanout: tools.helpers,
      auditEscalationLevel: tools.budget.auditCount,
      selectedToolSet: context.selectedTools,
      memorySources: context.memorySources,
      approvalCount: tools.loop.approvalCount,
      approvedCount: tools.loop.approvedCount,
      agentLoopMode: guard.mode,
      modelRoundsUsed: guard.modelRoundsUsed,
      modelRoundLimit: guard.modelRoundLimit,
      loopExtensionCount: guard.loopExtensionCount,
      loopStopReason: guard.loopStopReason,
    );
  }

  Map<String, dynamic> _decodeArguments(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is String && value.trim().isNotEmpty) {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return {};
  }

  Set<String>? _normalizeToolNames(Set<String>? tools) {
    if (tools == null) return null;
    final normalized = <String>{};
    for (final tool in tools) {
      final name = tool.trim().toLowerCase();
      if (name.isNotEmpty) normalized.add(name);
    }
    return normalized;
  }

  String _latestUserGoal(List<Map<String, dynamic>> messages) {
    for (final message in messages.reversed) {
      if (message['role'] != 'user') {
        continue;
      }
      final content = '${message['content'] ?? ''}'.trim();
      if (content.isNotEmpty) {
        return _toolSecretPolicy.previewText(content, maxChars: 1200);
      }
    }
    return 'No explicit user goal provided.';
  }

  Map<String, dynamic> _mapFromValue(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return {for (final entry in value.entries) '${entry.key}': entry.value};
    }
    return const {};
  }

  String _classifyToolResultOutcome(String result) {
    final trimmed = result.trim();
    if (trimmed.isEmpty) {
      return 'empty_result';
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is String && error.trim().isNotEmpty) {
          return 'tool_error';
        }
      }
      return _isMeaningfulToolResultValue(decoded) ? 'success' : 'empty_result';
    } catch (_) {
      return 'success';
    }
  }

  bool _looksLikeEmptyToolResult(String result) {
    final trimmed = result.trim();
    if (trimmed.isEmpty) {
      return true;
    }
    try {
      return !_isMeaningfulToolResultValue(jsonDecode(trimmed));
    } catch (_) {
      return false;
    }
  }

  bool _isMeaningfulToolResultValue(Object? value) {
    if (value == null) {
      return false;
    }
    if (value is String) {
      return value.trim().isNotEmpty;
    }
    if (value is bool) {
      return value;
    }
    if (value is num) {
      return value != 0;
    }
    if (value is List) {
      return value.isNotEmpty && value.any(_isMeaningfulToolResultValue);
    }
    if (value is Map) {
      const ignoredKeys = {
        'execution',
        'limit',
        'returned',
        'truncated',
        'tool',
        'toolName',
        'connectionId',
        'connectionName',
        'serverPlatform',
        'command',
      };
      for (final entry in value.entries) {
        if (ignoredKeys.contains('${entry.key}')) {
          continue;
        }
        if (_isMeaningfulToolResultValue(entry.value)) {
          return true;
        }
      }
      return false;
    }
    return true;
  }

  void _emitReasoningTrace(
    void Function(LlmTraceEvent event)? onTrace,
    String reasoningContent,
  ) {
    final content = reasoningContent.trim();
    if (content.isEmpty) return;
    onTrace?.call(
      LlmTraceEvent(
        kind: 'reasoning',
        title: 'Deep thinking',
        content: content,
      ),
    );
  }

  void _emitBudgetTrace(
    void Function(LlmTraceEvent event)? onTrace, {
    required String title,
    required String content,
  }) {
    onTrace?.call(
      LlmTraceEvent(kind: 'budget', title: title, content: content),
    );
  }

  void _emitToolResultTrace(
    void Function(LlmTraceEvent event)? onTrace,
    String toolName,
    String result, {
    String outcome = 'success',
    bool cacheHit = false,
    bool dedupBlocked = false,
  }) {
    final resultPreview = _toolSecretPolicy.previewText(
      _prettyJsonString(result),
      maxChars: 1600,
    );
    onTrace?.call(
      LlmTraceEvent(
        kind: 'tool_result',
        title: 'Tool result: $toolName',
        content: _prettyJson({
          'tool': toolName,
          'outcome': outcome,
          'cacheHit': cacheHit,
          'dedupBlocked': dedupBlocked,
          'resultPreview': resultPreview,
        }),
      ),
    );
  }

  void _emitPostToolReviewTrace(
    void Function(LlmTraceEvent event)? onTrace,
    MultiAgentTrigger trigger,
    String contextText,
  ) {
    onTrace?.call(
      LlmTraceEvent(
        kind: 'multi_agent_post_tool_review',
        title: 'Post-tool multi-agent review triggered (${trigger.name})',
        content: contextText,
      ),
    );
  }

  String _prettyJsonString(String text) {
    try {
      return _prettyJson(_toolSecretPolicy.redactValue(jsonDecode(text)));
    } catch (_) {
      return _toolSecretPolicy.redactText(text);
    }
  }

  String _prettyJson(Object? value) {
    return const JsonEncoder.withIndent(
      '  ',
    ).convert(_toolSecretPolicy.redactValue(value));
  }

  String _toolContinuationSeparator(String visibleText) {
    if (visibleText.trim().isEmpty) return '';
    if (visibleText.endsWith('\n\n')) return '';
    if (visibleText.endsWith('\n')) return '\n';
    return '\n\n';
  }

  void _assertValidHeaderApiKey(String apiKey) {
    if (apiKey.contains(RegExp(r'[\r\n\t]')) ||
        apiKey.contains('package:flutter/') ||
        apiKey.contains('Failed assertion') ||
        apiKey.contains('docs.flutter.dev/testing/errors')) {
      throw const FormatException(
        'Invalid API key. Please re-enter the provider API key in LLM settings.',
      );
    }
  }

  AgentModelProfile _modelProfileForSettings(
    AiConnectionSettings settings, {
    String? mainModelOverride,
  }) {
    return AgentModelProfile(
      mainModel: mainModelOverride?.trim().isNotEmpty == true
          ? mainModelOverride!.trim()
          : settings.model,
      helperModel: settings.helperModel,
      auditModel: settings.auditModel,
      fallbackPolicy: settings.modelFallbackPolicy,
    );
  }

  int _nextRepeatedSignatureStreak(
    List<LlmToolLedgerEntry> ledger,
    String nextSignature,
  ) {
    var streak = 1;
    for (final entry in ledger.reversed) {
      if (entry.signature != nextSignature) {
        break;
      }
      streak += 1;
    }
    return streak;
  }

  bool _wouldTriggerAlternatingLoop(
    List<LlmToolLedgerEntry> ledger,
    String nextSignature,
  ) {
    if (ledger.length < 3) return false;
    final a = ledger[ledger.length - 3].signature;
    final b = ledger[ledger.length - 2].signature;
    final c = ledger[ledger.length - 1].signature;
    return a == c && a != b && nextSignature == b;
  }
}

/// Bridges one provider request's text callback to the async chat stream.
final class _LlmModelRound {
  _LlmModelRound(this._cancellationToken);

  final LlmCancellationToken? _cancellationToken;
  final _text = StringBuffer();
  final _chunks = StreamController<String>();
  _StreamChatResult? _response;
  Object? _error;
  StackTrace? _stackTrace;

  String get content => _text.toString();
  Stream<String> get chunks => _chunks.stream;

  void addText(String chunk) {
    _cancellationToken?.throwIfCancelled();
    _text.write(chunk);
    _chunks.add(chunk);
  }

  Future<void> pump(
    LlmProviderAdapter provider,
    LlmProviderRequest request,
  ) async {
    try {
      final result = await provider.streamChat(request);
      _response = _StreamChatResult(
        reasoningContent: result.reasoningContent ?? '',
        toolCalls: result.toolCalls
            .map(
              (call) => StreamingToolCall(
                id: call.id,
                name: call.name,
                arguments: call.argumentsJson,
              ),
            )
            .toList(),
        usage: result.usage,
      );
    } catch (error, stackTrace) {
      _error = error;
      _stackTrace = stackTrace;
    } finally {
      await _chunks.close();
    }
  }

  _StreamChatResult finish() {
    final error = _error;
    if (error != null) Error.throwWithStackTrace(error, _stackTrace!);
    _cancellationToken?.throwIfCancelled();
    return _response ??
        (throw StateError('LLM stream ended without a response.'));
  }
}
