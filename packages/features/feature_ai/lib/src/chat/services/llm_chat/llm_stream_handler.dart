part of '../llm_chat_service.dart';

extension LlmChatServiceStreamHandler on LlmChatService {
  Stream<String> _streamImpl(
    List<Map<String, dynamic>> messages,
    ToolExposureContext exposure,
    _LlmTurnOptions options,
    _LlmStreamControls controls,
  ) async* {
    final session = await _beginStreamSession(
      messages,
      exposure,
      options,
      controls,
    );
    try {
      // await-for surfaces stream errors into this catch. yield* would
      // forward them to the listener and leave finalOutcome as success.
      await for (final chunk in _executePreparedStream(session)) {
        yield chunk;
      }
    } on LlmCancelledException {
      session.progress.run.finalOutcome = AgentFinalOutcome.cancelled;
      rethrow;
    } catch (e) {
      if (session.progress.run.finalOutcome == AgentFinalOutcome.success) {
        session.progress.run.finalOutcome = AgentFinalOutcome.modelError;
      }
      rethrow;
    } finally {
      _emitAgentRunSummary(session);
    }
  }

  Future<_LlmStreamSession> _beginStreamSession(
    List<Map<String, dynamic>> messages,
    ToolExposureContext exposure,
    _LlmTurnOptions options,
    _LlmStreamControls controls,
  ) async {
    final settings =
        _runtimeSettings ?? await storageService.loadAiConnectionSettings();
    final provider = LlmProviderFactory.fromSettings(settings);
    final approvedPlanMessage = options.approvedPlanMessage;
    final runStartedAt = DateTime.now();
    final runId = options.runId;
    final resolvedRunId = runId?.trim().isNotEmpty == true
        ? runId!.trim()
        : const Uuid().v4();
    final modelProfile = _modelProfileForSettings(
      settings,
      mainModelOverride: options.modelOverride,
    );
    final apiKey = _runtimeApiKey ?? await storageService.getAiApiKey();
    if (apiKey.isEmpty) {
      AppLogService.instance.warning('LLM request blocked: API key missing');
      throw StateError('API key is not configured.');
    }
    _assertValidHeaderApiKey(apiKey);
    final models = _LlmResolvedModels(
      main: modelProfile.resolve(AgentModelRole.main),
      helper: modelProfile.resolve(AgentModelRole.helper),
      audit: modelProfile.resolve(AgentModelRole.audit),
    );
    final workingMessages = <Map<String, dynamic>>[
      {
        'role': 'system',
        'content': systemPromptFor(planMode: exposure.planMode),
      },
      ...messages,
    ];
    final session = _LlmStreamSession(
      request: _LlmStreamRequestView(
        messages: messages,
        exposure: exposure,
        options: options,
        controls: controls,
      ),
      endpoint: _LlmStreamEndpoint(
        settings: settings,
        provider: provider,
        apiKey: apiKey,
        models: models,
      ),
      progress: _LlmStreamProgress(
        run: _LlmStreamRunIdentity(
          runId: resolvedRunId,
          startedAt: runStartedAt,
        ),
        output: _LlmStreamOutput(
          workingMessages: workingMessages,
          visibleOutput: StringBuffer(),
          planExecutionSnapshot: approvedPlanMessage == null
              ? null
              : const PlanExecutionController().snapshot(
                  approvedPlanMessage.todoSteps,
                ),
        ),
        compression: _LlmStreamCompression(
          estimatedBefore: LlmChatService.estimateMessagesTokens(
            workingMessages,
          ),
        ),
        guard: AgentLoopGuard(mode: settings.agentLoopMode),
      ),
      tools: _LlmStreamToolState(
        selection: _LlmVisibleToolSelection(),
        ledger: _LlmToolLedgerState(),
      ),
    );
    AppLogService.instance.info(
      'LLM chat started',
      details:
          'baseUrl=${settings.baseUrl} model=${models.main} helperModel=${models.helper} auditModel=${models.audit} userMessages=${messages.length} forceContextCompression=${options.forceContextCompression} planMode=${exposure.planMode}',
    );
    controls.onTrace?.call(
      LlmTraceEvent(
        kind: 'agent_run_started',
        title: 'Agent run started',
        content: _prettyJson({
          'runId': resolvedRunId,
          'model': models.main,
          'helperModel': models.helper,
          'auditModel': models.audit,
          'planMode': exposure.planMode,
          'selectedConnectionIdsCount': exposure.selectedConnectionIds.length,
          'hasWebViewSession': exposure.hasWebViewSession,
          'hasApprovedPlan': exposure.hasApprovedPlan,
          'messageCount': messages.length,
          'agentLoopMode': session.progress.guard.mode,
          'modelRoundLimit': session.progress.guard.modelRoundLimit,
          'startedAt': runStartedAt.toIso8601String(),
        }),
      ),
    );
    return session;
  }

  Stream<String> _executePreparedStream(_LlmStreamSession session) async* {
    await _compressWorkingContext(session);
    await _bindVisibleTools(session);
    yield* _applyMultiAgentMemory(session);
    if (session.progress.run.stopStreaming) return;
    yield* _runModelRounds(session);
  }

  Future<void> _compressWorkingContext(_LlmStreamSession session) async {
    final settings = session.endpoint.settings;
    final options = session.request.options;
    final controls = session.request.controls;
    final messages = session.request.messages;
    final estimatedBeforeCompression =
        session.progress.compression.estimatedBefore;
    final forceContextCompression = options.forceContextCompression;
    final shouldCompressFromUsageThreshold =
        estimatedBeforeCompression >= settings.contextWindowTokens * 0.9;
    if (!(shouldCompressFromUsageThreshold || forceContextCompression)) return;

    controls.onTrace?.call(
      LlmTraceEvent(
        kind: 'context_compression_started',
        title: 'Context compression started',
        content: _prettyJson({
          'estimatedBeforeCompression': estimatedBeforeCompression,
          'contextWindowTokens': settings.contextWindowTokens,
          'forceContextCompression': forceContextCompression,
          'messageCountBefore': messages.length,
        }),
      ),
    );
    final workingMessages = await _compressWorkingMessages(
      _LlmCompressionRequest(
        endpoint: _LlmProviderEndpoint(
          baseUrl: settings.baseUrl,
          apiKey: session.endpoint.apiKey,
          model: session.endpoint.models.main,
        ),
        messages: messages,
        reasoning: _LlmReasoningControls(
          deepSeekThinkingEnabled: settings.deepSeekThinkingEnabled,
          deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
          openAiReasoningEffort: settings.openAiReasoningEffort,
        ),
        limit: _LlmCompressionLimit(
          contextWindowTokens: settings.contextWindowTokens,
          cancellationToken: controls.cancellationToken,
        ),
      ),
    );
    session.progress.output.workingMessages = workingMessages;
    session.progress.compression.compressed = true;
    controls.onTrace?.call(
      LlmTraceEvent(
        kind: 'context_compression_completed',
        title: 'Context compression completed',
        content: _prettyJson({
          'estimatedBeforeCompression': estimatedBeforeCompression,
          'contextWindowTokens': settings.contextWindowTokens,
          'forceContextCompression': forceContextCompression,
          'compressed': true,
          'messageCountBefore': messages.length,
          'messageCountAfter': workingMessages.length,
        }),
      ),
    );
    if (forceContextCompression && !shouldCompressFromUsageThreshold) {
      AppLogService.instance.info(
        'LLM context compression forced',
        details:
            'baseTokens=$estimatedBeforeCompression window=${settings.contextWindowTokens}',
      );
    }
  }

  Future<void> _bindVisibleTools(_LlmStreamSession session) async {
    final exposure = session.request.exposure;
    final settings = session.endpoint.settings;
    final onTrace = session.request.controls.onTrace;
    final availableTools = await toolService.tools();
    final normalizedAllowedTools = _normalizeToolNames(exposure.allowedTools);
    final exposureContext = ToolExposureContext(
      userRequest: exposure.userRequest,
      planMode: exposure.planMode,
      hasWebViewSession: exposure.hasWebViewSession,
      hasApprovedPlan: exposure.hasApprovedPlan,
      selectedConnectionIds: exposure.selectedConnectionIds,
      allowedTools: normalizedAllowedTools,
    );
    final toolSelection = toolExposureRouter.selectTools(
      availableTools,
      context: exposureContext,
    );
    final visibleTools = toolSelection.tools;
    if (onTrace != null) {
      onTrace(_toolExposureTrace(toolSelection, exposureContext));
    }
    final selection = session.tools.selection;
    selection.names = visibleTools
        .map((tool) => tool.name)
        .toList(growable: false);
    selection.byName = {for (final tool in visibleTools) tool.name: tool};
    selection.definitions = visibleTools
        .map((tool) => tool.definitionFor(settings))
        .toList(growable: false);
    selection.originalUserGoal = _latestUserGoal(session.request.messages);
    final ledger = session.tools.ledger;
    ledger.budget = LlmToolBudgetController(
      baseBudget: settings.toolCallBudget,
    );
    session.tools.loop = ToolLoopController(
      chatService: this,
      toolBudget: ledger.budget!,
      readOnlyToolCache: ledger.cache,
      toolLedger: ledger.entries,
      provider: session.endpoint.provider,
    );
    if (normalizedAllowedTools == null) {
      AppLogService.instance.info(
        'LLM tool filter skipped',
        details:
            'availableTools=${availableTools.length} filteredTools=${selection.definitions.length} planMode=${exposure.planMode}',
      );
      return;
    }
    AppLogService.instance.info(
      'LLM tool definitions filtered',
      details:
          'requestedTools=${normalizedAllowedTools.length} availableTools=${availableTools.length} filteredTools=${selection.definitions.length} planMode=${exposure.planMode}',
    );
  }

  Stream<String> _applyMultiAgentMemory(_LlmStreamSession session) async* {
    final settings = session.endpoint.settings;
    final controls = session.request.controls;
    final result = await _coordinateInitialAgents(
      session.endpoint.provider,
      session.progress.output.workingMessages,
      (
        settings: settings,
        apiKey: session.endpoint.apiKey,
        helperModel: session.endpoint.models.helper,
      ),
      (
        planMode: session.request.exposure.planMode,
        cancellationToken: controls.cancellationToken,
      ),
    );
    session.tools.multiAgentResult = result;
    if (result == null) return;

    final output = session.progress.output;
    output.workingMessages.add({
      'role': 'system',
      'content': result.memoryContent,
    });
    controls.onTrace?.call(
      LlmTraceEvent(
        kind: 'multi_agent',
        title: 'Multi-agent collaboration',
        content: result.traceContent,
      ),
    );
    if (!session.request.exposure.planMode) return;

    final outcome = await _validateAndRepairPlanOutput(
      _planRepairRequest(
        session,
        initialText: result.memoryContent,
        workingMessages: output.workingMessages,
      ),
    );
    yield outcome.finalText;
    output.workingMessages.last['content'] = outcome.finalText;
    final elapsedMs = DateTime.now()
        .difference(session.progress.run.startedAt)
        .inMilliseconds;
    final promptTokens = LlmChatService.estimateMessagesTokens(
      output.workingMessages,
    );
    final completionTokens = LlmChatService.estimateTextTokens(
      outcome.finalText,
    );
    controls.onStats?.call(
      LlmRunStats(
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        totalTokens: promptTokens + completionTokens,
        elapsedMs: elapsedMs,
        usageFromProvider: false,
        contextTokensBeforeCompression:
            session.progress.compression.estimatedBefore,
        contextWindowTokens: settings.contextWindowTokens,
        compressed: session.progress.compression.compressed,
        helperFanout: result.agentCount,
        selectedToolSet: session.tools.selection.names,
        memorySources: session.request.options.memorySources,
        agentLoopMode: session.progress.guard.mode,
        modelRoundsUsed: session.progress.guard.modelRoundsUsed,
        modelRoundLimit: session.progress.guard.modelRoundLimit,
        loopExtensionCount: session.progress.guard.loopExtensionCount,
        loopStopReason: session.progress.guard.loopStopReason,
      ),
    );
    output.visibleOutput.write(outcome.finalText);
    session.progress.run.stopStreaming = true;
  }

  Stream<String> _runModelRounds(_LlmStreamSession session) async* {
    final controls = session.request.controls;
    final settings = session.endpoint.settings;
    final provider = session.endpoint.provider;
    final exposure = session.request.exposure;
    final output = session.progress.output;
    final guard = session.progress.guard;
    final cancellationToken = controls.cancellationToken;
    final onTrace = controls.onTrace;

    while (true) {
      cancellationToken?.throwIfCancelled();
      await _pauseAgentLoopIfNeeded(session);
      guard.recordModelRoundStarted();
      final roundNumber = guard.modelRoundsUsed;
      final roundStartedAt = DateTime.now();
      final definitions = session.tools.selection.definitions;
      onTrace?.call(
        LlmTraceEvent(
          kind: 'model_round_started',
          title: 'Model round $roundNumber started',
          content: _prettyJson({
            'round': roundNumber,
            'messageCount': output.workingMessages.length,
            'toolDefinitionsCount': definitions.length,
            'contentChars': output.visibleOutput.length,
            'agentLoop': guard.toJson(),
          }),
        ),
      );
      final round = _LlmModelRound(cancellationToken);
      unawaited(
        round.pump(
          provider,
          LlmProviderRequest(
            baseUrl: settings.baseUrl,
            apiKey: session.endpoint.apiKey,
            model: session.endpoint.models.main,
            messages: output.workingMessages,
            tools: definitions,
            deepSeekThinkingEnabled: settings.deepSeekThinkingEnabled,
            deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
            openAiReasoningEffort: settings.openAiReasoningEffort,
            cancellationToken: cancellationToken,
            includeTools: definitions.isNotEmpty,
            onTextDelta: round.addText,
            timeoutSeconds: settings.timeoutSeconds,
          ),
        ),
      );
      await for (final chunk in round.chunks) {
        output.visibleOutput.write(chunk);
        if (!exposure.planMode) yield chunk;
      }
      final response = round.finish();
      final content = round.content;
      onTrace?.call(
        LlmTraceEvent(
          kind: 'model_round_completed',
          title: 'Model round $roundNumber completed',
          content: _prettyJson({
            'round': roundNumber,
            'messageCount': output.workingMessages.length,
            'toolDefinitionsCount': definitions.length,
            'contentChars': content.length,
            'toolCallCount': response.toolCalls.length,
            'agentLoop': guard.toJson(),
            'elapsedMs': DateTime.now()
                .difference(roundStartedAt)
                .inMilliseconds,
          }),
        ),
      );
      _emitReasoningTrace(onTrace, response.reasoningContent);
      if (response.toolCalls.isEmpty) {
        yield* _finishRoundWithoutTools(
          session,
          content,
          response,
          roundNumber,
        );
        return;
      }
      final continuation = await _continueAfterToolCalls(
        session,
        response,
        content,
        roundNumber,
      );
      if (continuation.shouldStop) {
        if (continuation.stopMessage != null) yield continuation.stopMessage!;
        return;
      }
      final separator = _toolContinuationSeparator(
        output.visibleOutput.toString(),
      );
      if (separator.isNotEmpty) {
        output.visibleOutput.write(separator);
        yield separator;
      }
    }
  }

  Future<void> _pauseAgentLoopIfNeeded(_LlmStreamSession session) async {
    final guard = session.progress.guard;
    final definitions = session.tools.selection.definitions;
    if (!guard.shouldRequestApproval(toolsEnabled: definitions.isNotEmpty)) {
      return;
    }
    final approved = await _requestAgentLoopRoundApproval(
      guard: guard,
      requestToolApproval: session.request.controls.requestToolApproval,
      onTrace: session.request.controls.onTrace,
    );
    if (approved) return;
    session.progress.run.finalOutcome =
        guard.loopStopReason == 'approval_unavailable'
        ? AgentFinalOutcome.approvalUnavailable
        : AgentFinalOutcome.agentLoopStopped;
    session.tools.selection.definitions = const [];
    session.progress.output.workingMessages.add({
      'role': 'system',
      'content': _agentLoopPausedInstruction(language),
    });
  }

  Stream<String> _finishRoundWithoutTools(
    _LlmStreamSession session,
    String content,
    _StreamChatResult response,
    int roundNumber,
  ) async* {
    final settings = session.endpoint.settings;
    final output = session.progress.output;
    var answer = content.trim().isNotEmpty
        ? content
        : (language == AppLanguage.en ? 'Done.' : '已完成。');
    if (session.request.exposure.planMode) {
      final outcome = await _validateAndRepairPlanOutput(
        _planRepairRequest(
          session,
          initialText: answer,
          workingMessages: [
            ...output.workingMessages,
            {'role': 'assistant', 'content': answer},
          ],
        ),
      );
      answer = outcome.finalText;
      yield answer;
      output.visibleOutput.clear();
      output.visibleOutput.write(answer);
    } else if (content.isEmpty) {
      yield answer;
    }
    AppLogService.instance.info(
      'LLM chat completed',
      details: 'rounds=$roundNumber answerChars=${answer.length}',
    );
    session.request.controls.onStats?.call(
      _modelRoundStats(
        (
          answer: answer,
          messages: output.workingMessages,
          usage: response.usage,
        ),
        (
          startedAt: session.progress.run.startedAt,
          initialTokens: session.progress.compression.estimatedBefore,
          windowTokens: settings.contextWindowTokens,
          compressed: session.progress.compression.compressed,
          selectedTools: session.tools.selection.names,
          memorySources: session.request.options.memorySources,
        ),
        (
          loop: session.tools.loop!,
          budget: session.tools.ledger.budget!,
          toolCalls: session.tools.ledger.entries.length,
          helpers: session.tools.multiAgentResult?.agentCount ?? 0,
        ),
        session.progress.guard,
      ),
    );
  }

  Future<_LlmToolContinuation> _continueAfterToolCalls(
    _LlmStreamSession session,
    _StreamChatResult response,
    String content,
    int roundNumber,
  ) async {
    final settings = session.endpoint.settings;
    final provider = session.endpoint.provider;
    final apiKey = session.endpoint.apiKey;
    final controls = session.request.controls;
    final output = session.progress.output;
    final cancellationToken = controls.cancellationToken;
    AppLogService.instance.info(
      'LLM requested tools',
      details:
          'round=$roundNumber tools=${response.toolCalls.map((call) => call.name).join(',')}',
    );
    output.workingMessages.add(
      provider.buildAssistantToolCallMessage(
        text: content,
        toolCalls: response.toolCalls
            .map(
              (call) => LlmProviderToolCall(
                id: call.id,
                name: call.name,
                argumentsJson: call.arguments,
              ),
            )
            .toList(),
        reasoningContent: response.reasoningContent.trim().isNotEmpty
            ? response.reasoningContent
            : null,
      ),
    );
    final ledger = session.tools.ledger;
    final toolLedgerStart = ledger.entries.length;
    final loopResult = await session.tools.loop!.handleToolCalls(
      ToolLoopRequest(
        calls: ToolLoopCalls(
          toolCalls: response.toolCalls,
          visibleToolsByName: session.tools.selection.byName,
        ),
        session: ToolLoopSession(
          planMode: session.request.exposure.planMode,
          language: language,
          originalUserGoal: session.tools.selection.originalUserGoal,
          planExecutionSnapshot: output.planExecutionSnapshot,
        ),
        audit: ToolLoopAudit(
          apiKey: apiKey,
          auditModel: session.endpoint.models.audit,
          settings: settings,
        ),
        flow: ToolLoopFlow(
          workingMessages: output.workingMessages,
          callbacks: ToolLoopCallbacks(
            requestToolApproval: controls.requestToolApproval,
            onTrace: controls.onTrace,
            cancellationToken: cancellationToken,
            reviewers: ToolLoopReviewers(
              complete:
                  (role, roleMessages, {required thinkingSettings}) async {
                    final completion = await provider.complete(
                      LlmProviderRequest(
                        baseUrl: settings.baseUrl,
                        apiKey: apiKey,
                        model: session.endpoint.models.helper,
                        messages: roleMessages,
                        deepSeekThinkingEnabled:
                            thinkingSettings.thinkingEnabled,
                        deepSeekReasoningEffort:
                            settings.deepSeekReasoningEffort,
                        openAiReasoningEffort: thinkingSettings.reasoningEffort,
                        cancellationToken: cancellationToken,
                        timeoutSeconds: settings.timeoutSeconds,
                      ),
                    );
                    return completion.text;
                  },
              classify: (classificationMessages) async {
                final completion = await provider.complete(
                  LlmProviderRequest(
                    baseUrl: settings.baseUrl,
                    apiKey: apiKey,
                    model: session.endpoint.models.helper,
                    messages: classificationMessages,
                    deepSeekThinkingEnabled: false,
                    deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
                    openAiReasoningEffort: 'low',
                    cancellationToken: cancellationToken,
                    timeoutSeconds: settings.timeoutSeconds,
                  ),
                );
                return completion.text;
              },
            ),
          ),
        ),
      ),
    );
    output.planExecutionSnapshot =
        loopResult.planExecutionSnapshot ?? output.planExecutionSnapshot;
    session.progress.guard.recordToolRound(
      contentChars: content.length,
      newEntries: ledger.entries.sublist(toolLedgerStart),
    );
    session.progress.run.finalOutcome =
        loopResult.finalOutcome ?? AgentFinalOutcome.success;
    if (loopResult.toolsShouldBeDisabled) {
      session.tools.selection.definitions = const [];
    }
    return _LlmToolContinuation(
      shouldStop: loopResult.shouldStop,
      stopMessage: loopResult.stopMessage,
    );
  }

  _PlanRepairRequest _planRepairRequest(
    _LlmStreamSession session, {
    required String initialText,
    required List<Map<String, dynamic>> workingMessages,
  }) {
    return _PlanRepairRequest(
      initialText: initialText,
      language: language,
      provider: _PlanRepairProvider(
        settings: session.endpoint.settings,
        apiKey: session.endpoint.apiKey,
        model: session.endpoint.models.main,
      ),
      observer: _PlanRepairObserver(
        workingMessages: workingMessages,
        cancellationToken: session.request.controls.cancellationToken,
        onTrace: session.request.controls.onTrace,
        chatId: _resolveChatId(),
      ),
    );
  }

  void _emitAgentRunSummary(_LlmStreamSession session) {
    final endpoint = session.endpoint;
    final output = session.progress.output;
    final run = session.progress.run;
    final guard = session.progress.guard;
    final loop = session.tools.loop;
    final finishedAt = DateTime.now();
    final summary = AgentRunSummary(
      runId: run.runId,
      startedAt: run.startedAt,
      finishedAt: finishedAt,
      model: endpoint.models.main,
      helperModel: endpoint.models.helper,
      auditModel: endpoint.models.audit,
      planMode: session.request.exposure.planMode,
      promptTokens: LlmChatService.estimateMessagesTokens(
        output.workingMessages,
      ),
      completionTokens: LlmChatService.estimateTextTokens(
        output.visibleOutput.toString(),
      ),
      toolCalls: session.tools.ledger.entries.length,
      cacheHits: loop?.cacheHitCount ?? 0,
      dedupBlockedCalls: loop?.dedupBlockedCount ?? 0,
      approvalCount: loop?.approvalCount ?? 0,
      approvedCount: loop?.approvedCount ?? 0,
      helperFanout: session.tools.multiAgentResult?.agentCount ?? 0,
      auditEscalationLevel: session.tools.ledger.budget?.auditCount ?? 0,
      selectedToolSet: session.tools.selection.names,
      memorySources: session.request.options.memorySources,
      finalOutcome: run.finalOutcome,
      agentLoopMode: guard.mode,
      modelRoundsUsed: guard.modelRoundsUsed,
      modelRoundLimit: guard.modelRoundLimit,
      loopExtensionCount: guard.loopExtensionCount,
      loopStopReason: guard.loopStopReason,
    );
    session.request.controls.onTrace?.call(
      LlmTraceEvent(
        kind: 'agent_run_summary',
        title: 'Agent run summary',
        content: _prettyJson(summary.toJson()),
      ),
    );
  }
}

class _PlanValidationOutcome {
  final String finalText;
  final PlanOutputValidationResult validation;
  final bool repaired;
  final bool repairFailed;

  const _PlanValidationOutcome({
    required this.finalText,
    required this.validation,
    required this.repaired,
    required this.repairFailed,
  });
}

final class _LlmStreamSession {
  _LlmStreamSession({
    required this.request,
    required this.endpoint,
    required this.progress,
    required this.tools,
  });

  final _LlmStreamRequestView request;
  final _LlmStreamEndpoint endpoint;
  final _LlmStreamProgress progress;
  final _LlmStreamToolState tools;
}

final class _LlmStreamRequestView {
  _LlmStreamRequestView({
    required this.messages,
    required this.exposure,
    required this.options,
    required this.controls,
  });

  final List<Map<String, dynamic>> messages;
  final ToolExposureContext exposure;
  final _LlmTurnOptions options;
  final _LlmStreamControls controls;
}

final class _LlmStreamEndpoint {
  _LlmStreamEndpoint({
    required this.settings,
    required this.provider,
    required this.apiKey,
    required this.models,
  });

  final AiConnectionSettings settings;
  final LlmProviderAdapter provider;
  final String apiKey;
  final _LlmResolvedModels models;
}

final class _LlmResolvedModels {
  const _LlmResolvedModels({
    required this.main,
    required this.helper,
    required this.audit,
  });

  final String main;
  final String helper;
  final String audit;
}

final class _LlmStreamProgress {
  _LlmStreamProgress({
    required this.run,
    required this.output,
    required this.compression,
    required this.guard,
  });

  final _LlmStreamRunIdentity run;
  final _LlmStreamOutput output;
  final _LlmStreamCompression compression;
  final AgentLoopGuard guard;
}

final class _LlmStreamRunIdentity {
  _LlmStreamRunIdentity({required this.runId, required this.startedAt});

  final String runId;
  final DateTime startedAt;
  AgentFinalOutcome finalOutcome = AgentFinalOutcome.success;
  bool stopStreaming = false;
}

final class _LlmStreamOutput {
  _LlmStreamOutput({
    required this.workingMessages,
    required this.visibleOutput,
    this.planExecutionSnapshot,
  });

  List<Map<String, dynamic>> workingMessages;
  final StringBuffer visibleOutput;
  PlanExecutionSnapshot? planExecutionSnapshot;
}

final class _LlmStreamCompression {
  _LlmStreamCompression({required this.estimatedBefore});

  final int estimatedBefore;
  bool compressed = false;
}

final class _LlmStreamToolState {
  _LlmStreamToolState({required this.selection, required this.ledger});

  final _LlmVisibleToolSelection selection;
  final _LlmToolLedgerState ledger;
  ToolLoopController? loop;
  MultiAgentRunResult? multiAgentResult;
}

final class _LlmVisibleToolSelection {
  List<String> names = const [];
  List<Map<String, dynamic>> definitions = const [];
  Map<String, AiTool> byName = const {};
  String originalUserGoal = '';
}

final class _LlmToolLedgerState {
  final List<LlmToolLedgerEntry> entries = <LlmToolLedgerEntry>[];
  final Map<String, CachedToolResult> cache = <String, CachedToolResult>{};
  LlmToolBudgetController? budget;
}

final class _LlmToolContinuation {
  const _LlmToolContinuation({required this.shouldStop, this.stopMessage});

  final bool shouldStop;
  final String? stopMessage;
}
