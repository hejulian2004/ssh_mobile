part of '../llm_chat_service.dart';

class ToolLoopResult {
  final bool shouldStop;
  final String? stopMessage;
  final bool toolsShouldBeDisabled;
  final AgentFinalOutcome? finalOutcome;
  final PlanExecutionSnapshot? planExecutionSnapshot;

  const ToolLoopResult({
    this.shouldStop = false,
    this.stopMessage,
    this.toolsShouldBeDisabled = false,
    this.finalOutcome,
    this.planExecutionSnapshot,
  });
}

/// Tool calls and the tools the model is allowed to see.
final class ToolLoopCalls {
  const ToolLoopCalls({
    required this.toolCalls,
    required this.visibleToolsByName,
  });

  final List<StreamingToolCall> toolCalls;
  final Map<String, AiTool> visibleToolsByName;
}

/// Plan mode stays separate from the approved execution snapshot.
final class ToolLoopSession {
  const ToolLoopSession({
    required this.planMode,
    required this.language,
    required this.originalUserGoal,
    this.planExecutionSnapshot,
  });

  final bool planMode;
  final AppLanguage language;
  final String originalUserGoal;
  final PlanExecutionSnapshot? planExecutionSnapshot;
}

/// Audit credentials stay separate from the connection settings object.
final class ToolLoopAudit {
  const ToolLoopAudit({
    required this.apiKey,
    required this.auditModel,
    required this.settings,
  });

  final String apiKey;
  final String auditModel;
  final AiConnectionSettings settings;
}

final class ToolLoopReviewers {
  const ToolLoopReviewers({required this.complete, required this.classify});

  final MultiAgentCompletion complete;
  final MultiAgentClassificationCompletion classify;
}

/// Approval, trace, and cancellation stay separate from reviewer callbacks.
final class ToolLoopCallbacks {
  const ToolLoopCallbacks({
    required this.requestToolApproval,
    required this.onTrace,
    required this.cancellationToken,
    required this.reviewers,
  });

  final Future<AiToolApprovalDecision> Function(AiToolApprovalRequest request)?
  requestToolApproval;
  final void Function(LlmTraceEvent event)? onTrace;
  final LlmCancellationToken? cancellationToken;
  final ToolLoopReviewers reviewers;
}

final class ToolLoopFlow {
  const ToolLoopFlow({required this.workingMessages, required this.callbacks});

  final List<Map<String, dynamic>> workingMessages;
  final ToolLoopCallbacks callbacks;
}

final class ToolLoopRequest {
  const ToolLoopRequest({
    required this.calls,
    required this.session,
    required this.audit,
    required this.flow,
  });

  final ToolLoopCalls calls;
  final ToolLoopSession session;
  final ToolLoopAudit audit;
  final ToolLoopFlow flow;
}

class ToolLoopController {
  final LlmChatService chatService;
  final LlmToolBudgetController toolBudget;
  final Map<String, CachedToolResult> readOnlyToolCache;
  final List<LlmToolLedgerEntry> toolLedger;
  final LlmProviderAdapter? provider;

  int cacheHitCount = 0;
  int dedupBlockedCount = 0;
  int approvalCount = 0;
  int approvedCount = 0;

  bool _toolsDisabled = false;
  AgentFinalOutcome? _currentOutcome;

  ToolLoopController({
    required this.chatService,
    required this.toolBudget,
    required this.readOnlyToolCache,
    required this.toolLedger,
    this.provider,
  });

  Future<ToolLoopResult> handleToolCalls(ToolLoopRequest request) async {
    final recorder = _ToolResultRecorder(
      chatService: chatService,
      toolBudget: toolBudget,
      toolLedger: toolLedger,
    );
    final runtime = _ToolLoopRuntime(
      provider:
          provider ?? LlmProviderFactory.fromSettings(request.audit.settings),
      recorder: recorder,
      preflight: _ToolCallPreflight(
        chatService: chatService,
        recorder: recorder,
      ),
      budgetAuditor: _ToolBudgetAuditCoordinator(
        chatService: chatService,
        toolBudget: toolBudget,
        toolLedger: toolLedger,
      ),
    );
    final parallelResult = await _tryHandleParallelReadOnlyToolCalls(
      toolCalls: request.calls.toolCalls,
      visibleToolsByName: request.calls.visibleToolsByName,
      language: request.session.language,
      workingMessages: request.flow.workingMessages,
      activeProvider: runtime.provider,
      onTrace: request.flow.callbacks.onTrace,
      cancellationToken: request.flow.callbacks.cancellationToken,
    );
    if (parallelResult != null) return parallelResult;

    var activeSnapshot = request.session.planExecutionSnapshot;
    for (
      var toolIndex = 0;
      toolIndex < request.calls.toolCalls.length;
      toolIndex++
    ) {
      final step = await _runSerialToolCall(
        request,
        runtime,
        toolIndex,
        activeSnapshot,
      );
      activeSnapshot = step.snapshot;
      final stopped = step.stopped;
      if (stopped != null) return stopped;
    }
    return _finishToolLoop(request, activeSnapshot);
  }

  Future<_SerialToolStep> _runSerialToolCall(
    ToolLoopRequest request,
    _ToolLoopRuntime runtime,
    int toolIndex,
    PlanExecutionSnapshot? activeSnapshot,
  ) async {
    final call = request.calls.toolCalls[toolIndex];
    request.flow.callbacks.cancellationToken?.throwIfCancelled();
    final arguments = chatService._decodeArguments(call.arguments);
    _traceToolRequest(request, call, arguments);
    final tool = request.calls.visibleToolsByName[call.name];
    final redactedArguments = chatService._toolSecretPolicy.redactValue(
      arguments,
    );
    final signature = LlmToolLedgerEntry.buildSignature(
      call.name,
      chatService._mapFromValue(redactedArguments),
    );
    final disposition = runtime.preflight.evaluate(
      call: call,
      tool: tool,
      arguments: arguments,
      redactedArguments: redactedArguments,
      signature: signature,
      planMode: request.session.planMode,
      planSnapshot: activeSnapshot,
      provider: runtime.provider,
      workingMessages: request.flow.workingMessages,
      language: request.session.language,
      onTrace: request.flow.callbacks.onTrace,
    );
    if (disposition != _ToolPreflightDisposition.proceed) {
      if (disposition == _ToolPreflightDisposition.planBlocked) {
        _currentOutcome = AgentFinalOutcome.planExecutionBlocked;
      }
      return _SerialToolStep(snapshot: activeSnapshot);
    }
    if (tool == null) return _SerialToolStep(snapshot: activeSnapshot);

    final budgetAuthorized = await runtime.budgetAuditor.authorizeNext(
      toolCalls: request.calls.toolCalls,
      toolIndex: toolIndex,
      call: call,
      provider: runtime.provider,
      workingMessages: request.flow.workingMessages,
      requestToolApproval: request.flow.callbacks.requestToolApproval,
      onTrace: request.flow.callbacks.onTrace,
      cancellationToken: request.flow.callbacks.cancellationToken,
      settings: request.audit.settings,
      apiKey: request.audit.apiKey,
      auditModel: request.audit.auditModel,
      originalUserGoal: request.session.originalUserGoal,
    );
    if (!budgetAuthorized) {
      return _SerialToolStep(
        snapshot: activeSnapshot,
        stopped: await _rejectToolBudget(request, activeSnapshot),
      );
    }

    final progress = _ToolCallProgress();
    final execution = _ToolExecution(
      call: call,
      tool: tool,
      arguments: arguments,
      signature: signature,
    );
    try {
      _applyLoopGuard(request, execution, progress);
      _applyReadOnlyCache(execution, progress);
      await _resolveToolApproval(request, execution, progress);
      activeSnapshot = await _executeToolIfAllowed(
        request,
        execution,
        progress,
        activeSnapshot,
      );
    } on LlmCancelledException {
      rethrow;
    } catch (error) {
      _failToolExecution(progress, error);
    }

    runtime.recorder.record(
      call: call,
      provider: runtime.provider,
      workingMessages: request.flow.workingMessages,
      signature: signature,
      redactedArguments: redactedArguments,
      result: progress.result,
      outcome: progress.outcome,
      language: request.session.language,
      onTrace: request.flow.callbacks.onTrace,
      index: toolBudget.usedCalls,
      approvalRequired: progress.approvalRequired,
      approved: progress.approvedWrite,
      cacheHit: progress.cacheHit,
      dedupBlocked: progress.dedupBlocked,
      failedOverride: progress.outcome != 'success',
    );
    if (!progress.stopAfterToolResult) {
      return _SerialToolStep(snapshot: activeSnapshot);
    }
    return _SerialToolStep(
      snapshot: activeSnapshot,
      stopped: await _stopAfterTool(request, progress, activeSnapshot),
    );
  }

  Future<ToolLoopResult> _finishToolLoop(
    ToolLoopRequest request,
    PlanExecutionSnapshot? activeSnapshot,
  ) async {
    final finalOutcome = _currentOutcome ?? AgentFinalOutcome.success;
    await _reviewAfterTools(request, finalOutcome, activeSnapshot);
    return ToolLoopResult(
      shouldStop: false,
      toolsShouldBeDisabled: _toolsDisabled,
      finalOutcome: finalOutcome,
      planExecutionSnapshot: activeSnapshot,
    );
  }

  Future<ToolLoopResult> _rejectToolBudget(
    ToolLoopRequest request,
    PlanExecutionSnapshot? activeSnapshot,
  ) async {
    _toolsDisabled = true;
    _currentOutcome = AgentFinalOutcome.budgetAuditRejected;
    await _reviewAfterTools(
      request,
      AgentFinalOutcome.budgetAuditRejected,
      activeSnapshot,
    );
    return ToolLoopResult(
      toolsShouldBeDisabled: true,
      finalOutcome: AgentFinalOutcome.budgetAuditRejected,
      planExecutionSnapshot: activeSnapshot,
    );
  }

  Future<ToolLoopResult> _stopAfterTool(
    ToolLoopRequest request,
    _ToolCallProgress progress,
    PlanExecutionSnapshot? activeSnapshot,
  ) async {
    final finalOutcome = _currentOutcome ?? AgentFinalOutcome.success;
    await _reviewAfterTools(request, finalOutcome, activeSnapshot);
    return ToolLoopResult(
      shouldStop: true,
      stopMessage: progress.stopMessage,
      toolsShouldBeDisabled: _toolsDisabled,
      finalOutcome: finalOutcome,
      planExecutionSnapshot: activeSnapshot,
    );
  }

  Future<void> _reviewAfterTools(
    ToolLoopRequest request,
    AgentFinalOutcome finalOutcome,
    PlanExecutionSnapshot? activeSnapshot,
  ) {
    return _triggerPostToolReview(
      finalOutcome: finalOutcome,
      originalUserGoal: request.session.originalUserGoal,
      workingMessages: request.flow.workingMessages,
      language: request.session.language,
      complete: request.flow.callbacks.reviewers.complete,
      classify: request.flow.callbacks.reviewers.classify,
      onTrace: request.flow.callbacks.onTrace,
      cancellationToken: request.flow.callbacks.cancellationToken,
      settings: request.audit.settings,
      planExecutionSnapshot: activeSnapshot,
    );
  }

  void _traceToolRequest(
    ToolLoopRequest request,
    StreamingToolCall call,
    Map<String, dynamic> arguments,
  ) {
    request.flow.callbacks.onTrace?.call(
      LlmTraceEvent(
        kind: 'tool_request',
        title: 'Tool request: ${call.name}',
        content: chatService._prettyJson({
          'tool': call.name,
          'arguments': chatService._toolSecretPolicy.redactValue(arguments),
        }),
      ),
    );
  }

  void _applyLoopGuard(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
  ) {
    final repeatedStreak = chatService._nextRepeatedSignatureStreak(
      toolLedger,
      execution.signature,
    );
    if (execution.tool.executionMode == AiToolExecutionMode.readOnly &&
        (repeatedStreak >= 3 ||
            chatService._wouldTriggerAlternatingLoop(
              toolLedger,
              execution.signature,
            ))) {
      progress.dedupBlocked = true;
      dedupBlockedCount += 1;
      progress.outcome = 'loop_guard_blocked';
      progress.result = jsonEncode({
        'error':
            'Deterministic loop guard blocked a repeated read-only tool cycle. Summarize the current findings or choose a different next step.',
        'tool': execution.call.name,
      });
      _toolsDisabled = true;
      _currentOutcome = AgentFinalOutcome.loopGuardBlocked;
      request.flow.workingMessages.add({
        'role': 'system',
        'content':
            'The deterministic loop guard blocked repeated tool usage. Stop calling the same read-only tools and finish with the best available answer unless the user gives new instructions.',
      });
    }
  }

  void _applyReadOnlyCache(
    _ToolExecution execution,
    _ToolCallProgress progress,
  ) {
    final cacheEntry = readOnlyToolCache[execution.signature];
    if (progress.dedupBlocked ||
        execution.tool.executionMode != AiToolExecutionMode.readOnly ||
        execution.tool.effectiveCacheTtl <= Duration.zero ||
        cacheEntry == null ||
        cacheEntry.isExpired) {
      return;
    }
    progress.cacheHit = true;
    cacheHitCount += 1;
    progress.outcome = 'cache_hit';
    progress.result = cacheEntry.result;
  }

  Future<void> _resolveToolApproval(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
  ) async {
    if (progress.dedupBlocked || progress.cacheHit) return;
    final approvalRequest = await chatService.toolService.approvalRequestFor(
      execution.call.name,
      execution.arguments,
    );
    progress.approvalRequired = approvalRequest != null;
    if (approvalRequest == null) return;

    approvalCount += 1;
    _traceApproval(request, 'Tool action approval requested', {
      'tool': execution.call.name,
      'status': 'requested',
      'approvalType': approvalRequest.approvalType,
      'server': approvalRequest.connectionName,
      'command': approvalRequest.command,
      'reason': approvalRequest.reason,
    });
    if (request.session.planMode) {
      _blockApprovalInPlanMode(request, execution, progress, approvalRequest);
      return;
    }
    final requestToolApproval = request.flow.callbacks.requestToolApproval;
    if (requestToolApproval == null) {
      _markApprovalUnavailable(progress, approvalRequest);
      return;
    }
    AppLogService.instance.info(
      'AI tool approval requested',
      details:
          'tool=${execution.call.name} connection=${approvalRequest.connectionName} command=${approvalRequest.command}',
    );
    final decision = await requestToolApproval(approvalRequest);
    request.flow.callbacks.cancellationToken?.throwIfCancelled();
    if (!decision.approved) {
      _rejectToolApproval(
        request,
        execution,
        progress,
        _ResolvedToolApproval(approvalRequest, decision),
      );
      return;
    }
    final approvalTargetGuard =
        chatService.toolService is AiToolApprovalTargetGuard
        ? chatService.toolService as AiToolApprovalTargetGuard
        : null;
    if (approvalTargetGuard != null &&
        !await approvalTargetGuard.isApprovalTargetCurrent(approvalRequest)) {
      _markApprovalTargetChanged(request, execution, progress, approvalRequest);
      return;
    }
    _acceptToolApproval(request, execution, progress, approvalRequest);
  }

  void _blockApprovalInPlanMode(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
    AiToolApprovalRequest approvalRequest,
  ) {
    progress.outcome = 'blocked_in_plan_mode';
    _currentOutcome = AgentFinalOutcome.planModeBlocked;
    progress.result = jsonEncode({
      'error':
          'This write operation or state-changing action is blocked because PLAN MODE is active. You must only outline your plan without execution.',
      'command': approvalRequest.command,
    });
    _traceApproval(request, 'Action blocked in Plan Mode', {
      'tool': execution.call.name,
      'status': 'blocked_in_plan_mode',
      'message': 'Action blocked in plan mode',
      'command': approvalRequest.command,
    });
  }

  void _markApprovalUnavailable(
    _ToolCallProgress progress,
    AiToolApprovalRequest approvalRequest,
  ) {
    progress.outcome = 'approval_unavailable';
    _currentOutcome = AgentFinalOutcome.approvalUnavailable;
    progress.result = jsonEncode({
      'error':
          'This tool action requires user approval, but no approval UI is available.',
      'command': approvalRequest.command,
    });
    progress.stopAfterToolResult = true;
    progress.stopMessage =
        '\n\nTool action requires approval, but approval is unavailable. Operation stopped.';
  }

  void _rejectToolApproval(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
    _ResolvedToolApproval resolved,
  ) {
    final approvalRequest = resolved.request;
    final decision = resolved.decision;
    progress.outcome = 'approval_rejected';
    AppLogService.instance.warning(
      'AI tool approval rejected',
      details:
          'tool=${execution.call.name} connection=${approvalRequest.connectionName} abort=${decision.abort}',
    );
    final feedback = decision.feedback?.trim();
    progress.result = jsonEncode({
      'error': 'User rejected the requested tool action.',
      'command': approvalRequest.command,
      if (feedback != null && feedback.isNotEmpty) 'feedback': feedback,
    });
    _traceApproval(request, 'Tool action rejected', {
      'tool': execution.call.name,
      'status': 'rejected',
      'approvalType': approvalRequest.approvalType,
      'server': approvalRequest.connectionName,
      'command': approvalRequest.command,
      'abort': decision.abort,
      if (feedback != null && feedback.isNotEmpty) 'feedback': feedback,
    });
    progress.stopAfterToolResult = decision.abort;
    if (!decision.abort) return;
    progress.stopMessage =
        '\n\nTool action rejected. Operation stopped. You can tell me what to do next.';
    _currentOutcome = AgentFinalOutcome.approvalRejected;
  }

  void _markApprovalTargetChanged(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
    AiToolApprovalRequest approvalRequest,
  ) {
    progress.outcome = 'approval_target_changed';
    progress.result = jsonEncode({
      'error':
          'The server connection changed after approval was requested. Review the current target and approve the action again.',
      'code': 'approval_target_changed',
      'command': approvalRequest.command,
    });
    progress.stopAfterToolResult = true;
    progress.stopMessage =
        '\n\nServer connection changed while approval was open. No action was executed; review the target and approve again.';
    _currentOutcome = AgentFinalOutcome.approvalRejected;
    _traceApproval(request, 'Tool approval target changed', {
      'tool': execution.call.name,
      'status': 'target_changed',
      'approvalType': approvalRequest.approvalType,
      'server': approvalRequest.connectionName,
      'command': approvalRequest.command,
    });
    AppLogService.instance.warning(
      'AI tool approval target changed',
      details:
          'tool=${execution.call.name} connection=${approvalRequest.connectionName}',
    );
  }

  void _acceptToolApproval(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
    AiToolApprovalRequest approvalRequest,
  ) {
    progress.approvedWrite = true;
    progress.approvedRequest = approvalRequest;
    approvedCount += 1;
    _traceApproval(request, 'Tool action approved', {
      'tool': execution.call.name,
      'status': 'approved',
      'approvalType': approvalRequest.approvalType,
      'server': approvalRequest.connectionName,
      'command': approvalRequest.command,
    });
    AppLogService.instance.info(
      'AI tool approval accepted',
      details:
          'tool=${execution.call.name} connection=${approvalRequest.connectionName} command=${approvalRequest.command}',
    );
  }

  void _traceApproval(
    ToolLoopRequest request,
    String title,
    Map<String, dynamic> content,
  ) {
    request.flow.callbacks.onTrace?.call(
      LlmTraceEvent(
        kind: 'approval',
        title: title,
        content: chatService._prettyJson(content),
      ),
    );
  }

  Future<PlanExecutionSnapshot?> _executeToolIfAllowed(
    ToolLoopRequest request,
    _ToolExecution execution,
    _ToolCallProgress progress,
    PlanExecutionSnapshot? activeSnapshot,
  ) async {
    if (progress.dedupBlocked || progress.cacheHit) return activeSnapshot;
    if (!progress.approvedWrite && progress.approvalRequired) {
      return activeSnapshot;
    }
    _tracePlanStepBinding(request, execution, activeSnapshot);
    progress.result = await _invokeApprovedTool(execution, progress);
    request.flow.callbacks.cancellationToken?.throwIfCancelled();
    progress.outcome = chatService._classifyToolResultOutcome(progress.result);
    final snapshot = request.session.planMode
        ? activeSnapshot
        : _snapshotAfterClientTaskTool(
            current: activeSnapshot,
            toolName: execution.call.name,
            arguments: execution.arguments,
            resultJson: progress.result,
            outcome: progress.outcome,
          );
    _tracePlanStepOutcome(request, execution, snapshot, progress);
    _rememberReadOnlyResult(execution, progress);
    return snapshot;
  }

  Future<String> _invokeApprovedTool(
    _ToolExecution execution,
    _ToolCallProgress progress,
  ) {
    final approvalTargetGuard =
        chatService.toolService is AiToolApprovalTargetGuard
        ? chatService.toolService as AiToolApprovalTargetGuard
        : null;
    final approvedRequest = progress.approvedRequest;
    if (progress.approvedWrite &&
        approvedRequest != null &&
        approvalTargetGuard != null) {
      return approvalTargetGuard.executeApproved(
        approvedRequest,
        execution.arguments,
      );
    }
    return chatService.toolService.execute(
      execution.call.name,
      execution.arguments,
      approvedWrite: progress.approvedWrite,
    );
  }

  void _tracePlanStepBinding(
    ToolLoopRequest request,
    _ToolExecution execution,
    PlanExecutionSnapshot? activeSnapshot,
  ) {
    if (request.session.planMode ||
        activeSnapshot == null ||
        activeSnapshot.steps.isEmpty) {
      return;
    }
    final currentStep = activeSnapshot.currentStep;
    if (currentStep == null) return;
    final stepIndex = activeSnapshot.steps.indexWhere(
      (step) => step.id == currentStep.id,
    );
    request.flow.callbacks.onTrace?.call(
      LlmTraceEvent(
        kind: 'plan_step_tool_binding',
        title:
            'Step-Tool Binding: ${currentStep.name} -> ${execution.call.name}',
        content: chatService._prettyJson({
          'taskId': currentStep.id,
          'stepIndex': stepIndex,
          'stepName': currentStep.name,
          'toolName': execution.call.name,
          'connectionId': currentStep.connectionId,
          'commandPreview': chatService._toolSecretPolicy.previewText(
            currentStep.command,
            maxChars: 300,
          ),
          'statusBefore': currentStep.status.name,
        }),
      ),
    );
  }

  void _tracePlanStepOutcome(
    ToolLoopRequest request,
    _ToolExecution execution,
    PlanExecutionSnapshot? activeSnapshot,
    _ToolCallProgress progress,
  ) {
    final outcome = progress.outcome;
    if (request.session.planMode ||
        activeSnapshot == null ||
        activeSnapshot.steps.isEmpty) {
      return;
    }
    final currentStep = activeSnapshot.currentStep;
    if (currentStep == null) return;
    request.flow.callbacks.onTrace?.call(
      LlmTraceEvent(
        kind: 'plan_step_tool_binding',
        title:
            'Step-Tool Outcome: ${currentStep.name} -> ${execution.call.name}',
        content: chatService._prettyJson({
          'taskId': currentStep.id,
          'toolName': execution.call.name,
          'toolOutcome': outcome,
          'resultPreview': chatService._toolSecretPolicy.previewText(
            progress.result,
            maxChars: 300,
          ),
          'suggestedTaskStatus': outcome == 'success' ? 'success' : 'failed',
        }),
      ),
    );
  }

  void _rememberReadOnlyResult(
    _ToolExecution execution,
    _ToolCallProgress progress,
  ) {
    if (execution.tool.executionMode != AiToolExecutionMode.readOnly ||
        execution.tool.effectiveCacheTtl <= Duration.zero) {
      return;
    }
    readOnlyToolCache[execution.signature] = CachedToolResult(
      result: progress.result,
      expiresAt: DateTime.now().add(execution.tool.effectiveCacheTtl),
    );
  }

  void _failToolExecution(_ToolCallProgress progress, Object error) {
    progress.outcome = 'execution_error';
    _currentOutcome = AgentFinalOutcome.toolError;
    progress.result = jsonEncode({
      'error': chatService._toolSecretPolicy.redactText(error.toString()),
    });
  }
}

final class _ToolLoopRuntime {
  const _ToolLoopRuntime({
    required this.provider,
    required this.recorder,
    required this.preflight,
    required this.budgetAuditor,
  });

  final LlmProviderAdapter provider;
  final _ToolResultRecorder recorder;
  final _ToolCallPreflight preflight;
  final _ToolBudgetAuditCoordinator budgetAuditor;
}

final class _ToolCallProgress {
  String result = jsonEncode({'error': 'Tool execution did not complete.'});
  String outcome = 'success';
  bool approvalRequired = false;
  bool approvedWrite = false;
  bool stopAfterToolResult = false;
  bool cacheHit = false;
  bool dedupBlocked = false;
  String? stopMessage;
  AiToolApprovalRequest? approvedRequest;
}

final class _ResolvedToolApproval {
  const _ResolvedToolApproval(this.request, this.decision);

  final AiToolApprovalRequest request;
  final AiToolApprovalDecision decision;
}

final class _ToolExecution {
  const _ToolExecution({
    required this.call,
    required this.tool,
    required this.arguments,
    required this.signature,
  });

  final StreamingToolCall call;
  final AiTool tool;
  final Map<String, dynamic> arguments;
  final String signature;
}

final class _SerialToolStep {
  const _SerialToolStep({required this.snapshot, this.stopped});

  final PlanExecutionSnapshot? snapshot;
  final ToolLoopResult? stopped;
}

class _ParallelReadOnlyCall {
  final StreamingToolCall call;
  final AiTool tool;
  final Map<String, dynamic> arguments;
  final Object? redactedArguments;
  final String signature;

  const _ParallelReadOnlyCall({
    required this.call,
    required this.tool,
    required this.arguments,
    required this.redactedArguments,
    required this.signature,
  });
}

class _ParallelReadOnlyResult {
  final _ParallelReadOnlyCall item;
  final int index;
  final String result;
  final String outcome;
  final bool cacheHit;

  const _ParallelReadOnlyResult({
    required this.item,
    required this.index,
    required this.result,
    required this.outcome,
    this.cacheHit = false,
  });
}
