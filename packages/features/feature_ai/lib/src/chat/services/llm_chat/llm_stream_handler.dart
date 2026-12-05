part of '../llm_chat_service.dart';

extension LlmChatServiceStreamHandler on LlmChatService {
  Stream<String> _streamImpl(
    List<Map<String, dynamic>> messages,
    ToolExposureContext exposure,
    _LlmTurnOptions options,
    _LlmStreamControls controls,
  ) async* {
    final ToolExposureContext(
      :userRequest,
      :planMode,
      :hasWebViewSession,
      :hasApprovedPlan,
      :selectedConnectionIds,
      :allowedTools,
    ) = exposure;
    final (
      :modelOverride,
      :forceContextCompression,
      :memorySources,
      :approvedPlanMessage,
      :runId,
    ) = options;
    final (:requestToolApproval, :onStats, :onTrace, :cancellationToken) =
        controls;
    final settings =
        _runtimeSettings ?? await storageService.loadAiConnectionSettings();
    final provider = LlmProviderFactory.fromSettings(settings);
    var planExecutionSnapshot = approvedPlanMessage == null
        ? null
        : const PlanExecutionController().snapshot(
            approvedPlanMessage.todoSteps,
          );
    final runStartedAt = DateTime.now();
    final resolvedRunId = runId?.trim().isNotEmpty == true
        ? runId!.trim()
        : const Uuid().v4();
    var finalOutcome = AgentFinalOutcome.success;
    final agentLoopGuard = AgentLoopGuard(mode: settings.agentLoopMode);
    final modelProfile = _modelProfileForSettings(
      settings,
      mainModelOverride: modelOverride,
    );
    final model = modelProfile.resolve(AgentModelRole.main);
    final helperModel = modelProfile.resolve(AgentModelRole.helper);
    final auditModel = modelProfile.resolve(AgentModelRole.audit);
    final apiKey = _runtimeApiKey ?? await storageService.getAiApiKey();
    if (apiKey.isEmpty) {
      AppLogService.instance.warning('LLM request blocked: API key missing');
      throw StateError('API key is not configured.');
    }
    _assertValidHeaderApiKey(apiKey);
    AppLogService.instance.info(
      'LLM chat started',
      details:
          'baseUrl=${settings.baseUrl} model=$model helperModel=$helperModel auditModel=$auditModel userMessages=${messages.length} forceContextCompression=$forceContextCompression planMode=$planMode',
    );
    onTrace?.call(
      LlmTraceEvent(
        kind: 'agent_run_started',
        title: 'Agent run started',
        content: _prettyJson({
          'runId': resolvedRunId,
          'model': model,
          'helperModel': helperModel,
          'auditModel': auditModel,
          'planMode': planMode,
          'selectedConnectionIdsCount': selectedConnectionIds.length,
          'hasWebViewSession': hasWebViewSession,
          'hasApprovedPlan': hasApprovedPlan,
          'messageCount': messages.length,
          'agentLoopMode': agentLoopGuard.mode,
          'modelRoundLimit': agentLoopGuard.modelRoundLimit,
          'startedAt': runStartedAt.toIso8601String(),
        }),
      ),
    );

    var workingMessages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPromptFor(planMode: planMode)},
      ...messages,
    ];
    final estimatedBeforeCompression = LlmChatService.estimateMessagesTokens(
      workingMessages,
    );
    var compressed = false;
    final shouldCompressFromUsageThreshold =
        estimatedBeforeCompression >= settings.contextWindowTokens * 0.9;

    final visibleOutput = StringBuffer();
    var selectedToolSet = <String>[];
    var toolLedger = <LlmToolLedgerEntry>[];
    ToolLoopController? toolLoopController;
    LlmToolBudgetController? toolBudget;
    MultiAgentRunResult? multiAgentResult;

    try {
      if (shouldCompressFromUsageThreshold || forceContextCompression) {
        onTrace?.call(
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
        workingMessages = await _compressWorkingMessages(
          baseUrl: settings.baseUrl,
          apiKey: apiKey,
          model: model,
          messages: messages,
          contextWindowTokens: settings.contextWindowTokens,
          deepSeekThinkingEnabled: settings.deepSeekThinkingEnabled,
          deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
          openAiReasoningEffort: settings.openAiReasoningEffort,
          cancellationToken: cancellationToken,
        );
        compressed = true;
        onTrace?.call(
          LlmTraceEvent(
            kind: 'context_compression_completed',
            title: 'Context compression completed',
            content: _prettyJson({
              'estimatedBeforeCompression': estimatedBeforeCompression,
              'contextWindowTokens': settings.contextWindowTokens,
              'forceContextCompression': forceContextCompression,
              'compressed': compressed,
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
      final availableTools = await toolService.tools();
      final normalizedAllowedTools = _normalizeToolNames(allowedTools);

      final exposureContext = ToolExposureContext(
        userRequest: userRequest,
        planMode: planMode,
        hasWebViewSession: hasWebViewSession,
        hasApprovedPlan: hasApprovedPlan,
        selectedConnectionIds: selectedConnectionIds,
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

      selectedToolSet = visibleTools
          .map((tool) => tool.name)
          .toList(growable: false);
      final visibleToolsByName = {
        for (final tool in visibleTools) tool.name: tool,
      };
      var currentToolDefinitions = visibleTools
          .map((tool) => tool.definitionFor(settings))
          .toList(growable: false);
      final readOnlyToolCache = <String, CachedToolResult>{};
      toolBudget = LlmToolBudgetController(baseBudget: settings.toolCallBudget);
      toolLedger = <LlmToolLedgerEntry>[];
      toolLoopController = ToolLoopController(
        chatService: this,
        toolBudget: toolBudget,
        readOnlyToolCache: readOnlyToolCache,
        toolLedger: toolLedger,
        provider: provider,
      );
      final originalUserGoal = _latestUserGoal(messages);
      if (normalizedAllowedTools == null) {
        AppLogService.instance.info(
          'LLM tool filter skipped',
          details:
              'availableTools=${availableTools.length} filteredTools=${currentToolDefinitions.length} planMode=$planMode',
        );
      } else {
        AppLogService.instance.info(
          'LLM tool definitions filtered',
          details:
              'requestedTools=${normalizedAllowedTools.length} availableTools=${availableTools.length} filteredTools=${currentToolDefinitions.length} planMode=$planMode',
        );
      }

      multiAgentResult = await _coordinateInitialAgents(
        provider,
        workingMessages,
        (settings: settings, apiKey: apiKey, helperModel: helperModel),
        (planMode: planMode, cancellationToken: cancellationToken),
      );
      if (multiAgentResult != null) {
        workingMessages.add({
          'role': 'system',
          'content': multiAgentResult.memoryContent,
        });
        onTrace?.call(
          LlmTraceEvent(
            kind: 'multi_agent',
            title: 'Multi-agent collaboration',
            content: multiAgentResult.traceContent,
          ),
        );

        if (planMode) {
          final outcome = await _validateAndRepairPlanOutput(
            initialText: multiAgentResult.memoryContent,
            language: language,
            settings: settings,
            apiKey: apiKey,
            model: model,
            workingMessages: workingMessages,
            cancellationToken: cancellationToken,
            onTrace: onTrace,
            chatId: _resolveChatId(),
          );

          yield outcome.finalText;
          workingMessages.last['content'] = outcome.finalText;

          final elapsedMs = DateTime.now()
              .difference(runStartedAt)
              .inMilliseconds;
          final promptTokens = LlmChatService.estimateMessagesTokens(
            workingMessages,
          );
          final completionTokens = LlmChatService.estimateTextTokens(
            outcome.finalText,
          );
          onStats?.call(
            LlmRunStats(
              promptTokens: promptTokens,
              completionTokens: completionTokens,
              totalTokens: promptTokens + completionTokens,
              elapsedMs: elapsedMs,
              usageFromProvider: false,
              contextTokensBeforeCompression: estimatedBeforeCompression,
              contextWindowTokens: settings.contextWindowTokens,
              compressed: compressed,
              helperFanout: multiAgentResult.agentCount,
              selectedToolSet: selectedToolSet,
              memorySources: memorySources,
              agentLoopMode: agentLoopGuard.mode,
              modelRoundsUsed: agentLoopGuard.modelRoundsUsed,
              modelRoundLimit: agentLoopGuard.modelRoundLimit,
              loopExtensionCount: agentLoopGuard.loopExtensionCount,
              loopStopReason: agentLoopGuard.loopStopReason,
            ),
          );
          visibleOutput.write(outcome.finalText);
          return;
        }
      }

      while (true) {
        cancellationToken?.throwIfCancelled();
        if (agentLoopGuard.shouldRequestApproval(
          toolsEnabled: currentToolDefinitions.isNotEmpty,
        )) {
          final approved = await _requestAgentLoopRoundApproval(
            guard: agentLoopGuard,
            requestToolApproval: requestToolApproval,
            onTrace: onTrace,
          );
          if (!approved) {
            finalOutcome =
                agentLoopGuard.loopStopReason == 'approval_unavailable'
                ? AgentFinalOutcome.approvalUnavailable
                : AgentFinalOutcome.agentLoopStopped;
            currentToolDefinitions = const [];
            workingMessages.add({
              'role': 'system',
              'content': _agentLoopPausedInstruction(language),
            });
          }
        }
        agentLoopGuard.recordModelRoundStarted();
        final roundNumber = agentLoopGuard.modelRoundsUsed;
        final roundStartedAt = DateTime.now();
        onTrace?.call(
          LlmTraceEvent(
            kind: 'model_round_started',
            title: 'Model round $roundNumber started',
            content: _prettyJson({
              'round': roundNumber,
              'messageCount': workingMessages.length,
              'toolDefinitionsCount': currentToolDefinitions.length,
              'contentChars': visibleOutput.length,
              'agentLoop': agentLoopGuard.toJson(),
            }),
          ),
        );
        final round = _LlmModelRound(cancellationToken);
        unawaited(
          round.pump(
            provider,
            LlmProviderRequest(
              baseUrl: settings.baseUrl,
              apiKey: apiKey,
              model: model,
              messages: workingMessages,
              tools: currentToolDefinitions,
              deepSeekThinkingEnabled: settings.deepSeekThinkingEnabled,
              deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
              openAiReasoningEffort: settings.openAiReasoningEffort,
              cancellationToken: cancellationToken,
              includeTools: currentToolDefinitions.isNotEmpty,
              onTextDelta: round.addText,
              timeoutSeconds: settings.timeoutSeconds,
            ),
          ),
        );

        await for (final chunk in round.chunks) {
          visibleOutput.write(chunk);
          if (!planMode) yield chunk;
        }
        final response = round.finish();
        final content = round.content;
        onTrace?.call(
          LlmTraceEvent(
            kind: 'model_round_completed',
            title: 'Model round $roundNumber completed',
            content: _prettyJson({
              'round': roundNumber,
              'messageCount': workingMessages.length,
              'toolDefinitionsCount': currentToolDefinitions.length,
              'contentChars': content.length,
              'toolCallCount': response.toolCalls.length,
              'agentLoop': agentLoopGuard.toJson(),
              'elapsedMs': DateTime.now()
                  .difference(roundStartedAt)
                  .inMilliseconds,
            }),
          ),
        );
        _emitReasoningTrace(onTrace, response.reasoningContent);

        if (response.toolCalls.isEmpty) {
          var answer = content.trim().isNotEmpty
              ? content
              : (language == AppLanguage.en ? 'Done.' : '已完成。');

          if (planMode) {
            final outcome = await _validateAndRepairPlanOutput(
              initialText: answer,
              language: language,
              settings: settings,
              apiKey: apiKey,
              model: model,
              workingMessages: [
                ...workingMessages,
                {'role': 'assistant', 'content': answer},
              ],
              cancellationToken: cancellationToken,
              onTrace: onTrace,
              chatId: _resolveChatId(),
            );
            answer = outcome.finalText;
            yield answer;
            visibleOutput.clear();
            visibleOutput.write(answer);
          } else {
            if (content.isEmpty) yield answer;
          }
          AppLogService.instance.info(
            'LLM chat completed',
            details: 'rounds=$roundNumber answerChars=${answer.length}',
          );
          onStats?.call(
            _modelRoundStats(
              (
                answer: answer,
                messages: workingMessages,
                usage: response.usage,
              ),
              (
                startedAt: runStartedAt,
                initialTokens: estimatedBeforeCompression,
                windowTokens: settings.contextWindowTokens,
                compressed: compressed,
                selectedTools: selectedToolSet,
                memorySources: memorySources,
              ),
              (
                loop: toolLoopController,
                budget: toolBudget,
                toolCalls: toolLedger.length,
                helpers: multiAgentResult?.agentCount ?? 0,
              ),
              agentLoopGuard,
            ),
          );
          return;
        }

        AppLogService.instance.info(
          'LLM requested tools',
          details:
              'round=$roundNumber tools=${response.toolCalls.map((call) => call.name).join(',')}',
        );
        final assistantToolMessage = provider.buildAssistantToolCallMessage(
          text: content,
          toolCalls: response.toolCalls
              .map(
                (c) => LlmProviderToolCall(
                  id: c.id,
                  name: c.name,
                  argumentsJson: c.arguments,
                ),
              )
              .toList(),
          reasoningContent: response.reasoningContent.trim().isNotEmpty
              ? response.reasoningContent
              : null,
        );
        workingMessages.add(assistantToolMessage);
        final toolLedgerStart = toolLedger.length;
        final loopResult = await toolLoopController.handleToolCalls(
          toolCalls: response.toolCalls,
          visibleToolsByName: visibleToolsByName,
          planMode: planMode,
          language: language,
          apiKey: apiKey,
          auditModel: auditModel,
          originalUserGoal: originalUserGoal,
          workingMessages: workingMessages,
          requestToolApproval: requestToolApproval,
          onTrace: onTrace,
          cancellationToken: cancellationToken,
          settings: settings,
          planExecutionSnapshot: planExecutionSnapshot,
          complete: (role, roleMessages, {required thinkingSettings}) async {
            final response = await provider.complete(
              LlmProviderRequest(
                baseUrl: settings.baseUrl,
                apiKey: apiKey,
                model: helperModel,
                messages: roleMessages,
                deepSeekThinkingEnabled: thinkingSettings.thinkingEnabled,
                deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
                openAiReasoningEffort: thinkingSettings.reasoningEffort,
                cancellationToken: cancellationToken,
                timeoutSeconds: settings.timeoutSeconds,
              ),
            );
            return response.text;
          },
          classify: (classificationMessages) async {
            final response = await provider.complete(
              LlmProviderRequest(
                baseUrl: settings.baseUrl,
                apiKey: apiKey,
                model: helperModel,
                messages: classificationMessages,
                deepSeekThinkingEnabled: false,
                deepSeekReasoningEffort: settings.deepSeekReasoningEffort,
                openAiReasoningEffort: 'low',
                cancellationToken: cancellationToken,
                timeoutSeconds: settings.timeoutSeconds,
              ),
            );
            return response.text;
          },
        );
        planExecutionSnapshot =
            loopResult.planExecutionSnapshot ?? planExecutionSnapshot;
        agentLoopGuard.recordToolRound(
          contentChars: content.length,
          newEntries: toolLedger.sublist(toolLedgerStart),
        );

        finalOutcome = loopResult.finalOutcome ?? AgentFinalOutcome.success;

        if (loopResult.toolsShouldBeDisabled) {
          currentToolDefinitions = const [];
        }

        if (loopResult.shouldStop) {
          if (loopResult.stopMessage != null) {
            yield loopResult.stopMessage!;
          }
          return;
        }
        final separator = _toolContinuationSeparator(visibleOutput.toString());
        if (separator.isNotEmpty) {
          visibleOutput.write(separator);
          yield separator;
        }
      }
    } on LlmCancelledException {
      finalOutcome = AgentFinalOutcome.cancelled;
      rethrow;
    } catch (e) {
      if (finalOutcome == AgentFinalOutcome.success) {
        finalOutcome = AgentFinalOutcome.modelError;
      }
      rethrow;
    } finally {
      final finishedAt = DateTime.now();
      final summary = AgentRunSummary(
        runId: resolvedRunId,
        startedAt: runStartedAt,
        finishedAt: finishedAt,
        model: model,
        helperModel: helperModel,
        auditModel: auditModel,
        planMode: planMode,
        promptTokens: LlmChatService.estimateMessagesTokens(workingMessages),
        completionTokens: LlmChatService.estimateTextTokens(
          visibleOutput.toString(),
        ),
        toolCalls: toolLedger.length,
        cacheHits: toolLoopController?.cacheHitCount ?? 0,
        dedupBlockedCalls: toolLoopController?.dedupBlockedCount ?? 0,
        approvalCount: toolLoopController?.approvalCount ?? 0,
        approvedCount: toolLoopController?.approvedCount ?? 0,
        helperFanout: multiAgentResult?.agentCount ?? 0,
        auditEscalationLevel: toolBudget?.auditCount ?? 0,
        selectedToolSet: selectedToolSet,
        memorySources: memorySources,
        finalOutcome: finalOutcome,
        agentLoopMode: agentLoopGuard.mode,
        modelRoundsUsed: agentLoopGuard.modelRoundsUsed,
        modelRoundLimit: agentLoopGuard.modelRoundLimit,
        loopExtensionCount: agentLoopGuard.loopExtensionCount,
        loopStopReason: agentLoopGuard.loopStopReason,
      );

      onTrace?.call(
        LlmTraceEvent(
          kind: 'agent_run_summary',
          title: 'Agent run summary',
          content: _prettyJson(summary.toJson()),
        ),
      );
    }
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
