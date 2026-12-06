part of '../llm_chat_service.dart';

typedef _LlmTurnOptions = ({
  String? modelOverride,
  bool forceContextCompression,
  List<String> memorySources,
  AiChatMessageRecord? approvedPlanMessage,
  String? runId,
});

typedef _LlmStreamControls = ({
  Future<AiToolApprovalDecision> Function(AiToolApprovalRequest request)?
  requestToolApproval,
  void Function(LlmRunStats stats)? onStats,
  void Function(LlmTraceEvent event)? onTrace,
  LlmCancellationToken? cancellationToken,
});

/// Messages and the optional model override for one provider call.
final class LlmChatPrompt {
  const LlmChatPrompt({required this.messages, this.modelOverride});

  final List<Map<String, dynamic>> messages;
  final String? modelOverride;
}

/// Approval, stats, trace, and cancellation stay separate callbacks.
final class LlmChatCallbacks {
  const LlmChatCallbacks({
    this.requestToolApproval,
    this.onStats,
    this.onTrace,
    this.cancellationToken,
  });

  final Future<AiToolApprovalDecision> Function(AiToolApprovalRequest request)?
  requestToolApproval;
  final void Function(LlmRunStats stats)? onStats;
  final void Function(LlmTraceEvent event)? onTrace;
  final LlmCancellationToken? cancellationToken;
}

/// Run identity and the user-selected scope. Connection ids stay separate
/// from memory source labels.
final class LlmChatRunScope {
  const LlmChatRunScope({
    this.runId,
    this.userRequest = '',
    this.selectedConnectionIds = const {},
    this.memorySources = const [],
  });

  final String? runId;
  final String userRequest;
  final Set<String> selectedConnectionIds;
  final List<String> memorySources;
}

/// Session flags that affect exposure. The approved plan message stays a
/// distinct value from the boolean flag.
final class LlmChatSessionFlags {
  const LlmChatSessionFlags({
    this.hasWebViewSession = false,
    this.hasApprovedPlan = false,
    this.planMode = false,
    this.approvedPlanMessage,
  });

  final bool hasWebViewSession;
  final bool hasApprovedPlan;
  final bool planMode;
  final AiChatMessageRecord? approvedPlanMessage;
}

/// Shared send/stream turn. Stream-only controls are not part of this object.
final class LlmChatTurnRequest {
  const LlmChatTurnRequest({
    required this.prompt,
    this.callbacks = const LlmChatCallbacks(),
    this.scope = const LlmChatRunScope(),
    this.session = const LlmChatSessionFlags(),
  });

  final LlmChatPrompt prompt;
  final LlmChatCallbacks callbacks;
  final LlmChatRunScope scope;
  final LlmChatSessionFlags session;
}

/// Controls that exist only on [LlmClientAdapter.stream].
final class LlmChatStreamControls {
  const LlmChatStreamControls({
    this.allowedTools,
    this.forceContextCompression = false,
  });

  final Set<String>? allowedTools;
  final bool forceContextCompression;
}

final class LlmChatStreamRequest {
  const LlmChatStreamRequest({
    required this.turn,
    this.controls = const LlmChatStreamControls(),
  });

  final LlmChatTurnRequest turn;
  final LlmChatStreamControls controls;
}

final class _LlmProviderEndpoint {
  const _LlmProviderEndpoint({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
  });

  final String baseUrl;
  final String apiKey;
  final String model;
}

final class _LlmReasoningControls {
  const _LlmReasoningControls({
    required this.deepSeekThinkingEnabled,
    required this.deepSeekReasoningEffort,
    required this.openAiReasoningEffort,
  });

  final bool deepSeekThinkingEnabled;
  final String deepSeekReasoningEffort;
  final String openAiReasoningEffort;
}

final class _LlmCompressionLimit {
  const _LlmCompressionLimit({
    required this.contextWindowTokens,
    this.cancellationToken,
  });

  final int contextWindowTokens;
  final LlmCancellationToken? cancellationToken;
}

final class _LlmCompressionRequest {
  const _LlmCompressionRequest({
    required this.endpoint,
    required this.messages,
    required this.reasoning,
    required this.limit,
  });

  final _LlmProviderEndpoint endpoint;
  final List<Map<String, dynamic>> messages;
  final _LlmReasoningControls reasoning;
  final _LlmCompressionLimit limit;
}

final class _LlmSafetyAuditSubject {
  const _LlmSafetyAuditSubject({
    required this.originalUserGoal,
    required this.workingMessages,
    this.cancellationToken,
  });

  final String originalUserGoal;
  final List<Map<String, dynamic>> workingMessages;
  final LlmCancellationToken? cancellationToken;
}

final class _LlmToolUsageSnapshot {
  const _LlmToolUsageSnapshot({
    required this.toolLedger,
    required this.toolBudget,
  });

  final List<LlmToolLedgerEntry> toolLedger;
  final LlmToolBudgetController toolBudget;
}

final class _LlmSafetyAuditRequest {
  const _LlmSafetyAuditRequest({
    required this.endpoint,
    required this.reasoning,
    required this.subject,
    required this.usage,
  });

  final _LlmProviderEndpoint endpoint;
  final _LlmReasoningControls reasoning;
  final _LlmSafetyAuditSubject subject;
  final _LlmToolUsageSnapshot usage;
}

final class _PlanRepairProvider {
  const _PlanRepairProvider({
    required this.settings,
    required this.apiKey,
    required this.model,
  });

  final AiConnectionSettings settings;
  final String apiKey;
  final String model;
}

final class _PlanRepairObserver {
  const _PlanRepairObserver({
    required this.workingMessages,
    required this.cancellationToken,
    required this.onTrace,
    required this.chatId,
  });

  final List<Map<String, dynamic>> workingMessages;
  final LlmCancellationToken? cancellationToken;
  final void Function(LlmTraceEvent event)? onTrace;
  final String? chatId;
}

final class _PlanRepairRequest {
  const _PlanRepairRequest({
    required this.initialText,
    required this.language,
    required this.provider,
    required this.observer,
  });

  final String initialText;
  final AppLanguage language;
  final _PlanRepairProvider provider;
  final _PlanRepairObserver observer;
}

final class _PlanRepairStreamRequest {
  const _PlanRepairStreamRequest({
    required this.provider,
    required this.workingMessages,
    required this.cancellationToken,
  });

  final _PlanRepairProvider provider;
  final List<Map<String, dynamic>> workingMessages;
  final LlmCancellationToken? cancellationToken;
}

class _StreamChatResult {
  final String reasoningContent;
  final List<StreamingToolCall> toolCalls;
  final LlmTokenUsage? usage;

  const _StreamChatResult({
    required this.reasoningContent,
    required this.toolCalls,
    required this.usage,
  });
}

class LlmRunStats {
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int elapsedMs;
  final bool usageFromProvider;
  final int? promptCacheHitTokens;
  final int? promptCacheMissTokens;
  final int? reasoningTokens;
  final int contextTokensBeforeCompression;
  final int contextWindowTokens;
  final bool compressed;
  final int toolCalls;
  final int cacheHits;
  final int dedupBlockedCalls;
  final int helperFanout;
  final int auditEscalationLevel;
  final List<String> selectedToolSet;
  final List<String> memorySources;
  final int approvalCount;
  final int approvedCount;
  final String agentLoopMode;
  final int modelRoundsUsed;
  final int? modelRoundLimit;
  final int loopExtensionCount;
  final String loopStopReason;

  const LlmRunStats({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    required this.elapsedMs,
    required this.usageFromProvider,
    this.promptCacheHitTokens,
    this.promptCacheMissTokens,
    this.reasoningTokens,
    required this.contextTokensBeforeCompression,
    required this.contextWindowTokens,
    required this.compressed,
    this.toolCalls = 0,
    this.cacheHits = 0,
    this.dedupBlockedCalls = 0,
    this.helperFanout = 0,
    this.auditEscalationLevel = 0,
    this.selectedToolSet = const [],
    this.memorySources = const [],
    this.approvalCount = 0,
    this.approvedCount = 0,
    this.agentLoopMode = AiAgentLoopMode.defaultValue,
    this.modelRoundsUsed = 0,
    this.modelRoundLimit,
    this.loopExtensionCount = 0,
    this.loopStopReason = '',
  });
}

class LlmTraceEvent {
  final String kind;
  final String title;
  final String content;

  const LlmTraceEvent({
    required this.kind,
    required this.title,
    required this.content,
  });
}

class LlmToolBudgetController {
  final int baseBudget;
  final int extensionSize;
  int _usedCalls;
  int _currentLimit;
  bool _initialExtensionGranted;
  int _auditCount;

  LlmToolBudgetController({required int baseBudget})
    : baseBudget = AiToolCallBudget.normalize(baseBudget),
      extensionSize = AiToolCallBudget.normalize(baseBudget) ~/ 2,
      _usedCalls = 0,
      _currentLimit = AiToolCallBudget.normalize(baseBudget),
      _initialExtensionGranted = false,
      _auditCount = 0;

  int get usedCalls => _usedCalls;
  int get currentLimit => _currentLimit;
  bool get initialExtensionGranted => _initialExtensionGranted;
  int get auditCount => _auditCount;

  void recordAuditTriggered() {
    _auditCount += 1;
  }

  bool get requiresAuditBeforeNextCall =>
      _initialExtensionGranted && _usedCalls >= _currentLimit;

  LlmToolBudgetCheck checkBeforeToolCall() {
    if (requiresAuditBeforeNextCall) {
      return const LlmToolBudgetCheck.auditRequired();
    }
    return const LlmToolBudgetCheck.allowed();
  }

  bool canAcceptCallsWithoutAudit(int count) {
    if (count <= 0) return true;
    var usedCalls = _usedCalls;
    var currentLimit = _currentLimit;
    var initialExtensionGranted = _initialExtensionGranted;

    for (var i = 0; i < count; i++) {
      if (initialExtensionGranted && usedCalls >= currentLimit) {
        return false;
      }

      usedCalls += 1;
      if (!initialExtensionGranted && usedCalls >= baseBudget) {
        initialExtensionGranted = true;
        currentLimit = baseBudget + extensionSize;
      }
    }

    return true;
  }

  LlmToolBudgetEvent? recordAcceptedToolCall() {
    _usedCalls += 1;
    if (!_initialExtensionGranted && _usedCalls >= baseBudget) {
      _initialExtensionGranted = true;
      final previousLimit = _currentLimit;
      _currentLimit = baseBudget + extensionSize;
      return LlmToolBudgetEvent(
        type: 'auto_extend',
        usedCalls: _usedCalls,
        previousLimit: previousLimit,
        newLimit: _currentLimit,
      );
    }
    return null;
  }

  LlmToolBudgetEvent approveAuditExtension() {
    final previousLimit = _currentLimit;
    _currentLimit += extensionSize;
    return LlmToolBudgetEvent(
      type: 'audit_extend',
      usedCalls: _usedCalls,
      previousLimit: previousLimit,
      newLimit: _currentLimit,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'baseBudget': baseBudget,
      'extensionSize': extensionSize,
      'usedCalls': _usedCalls,
      'currentLimit': _currentLimit,
      'initialExtensionGranted': _initialExtensionGranted,
      'auditCount': _auditCount,
    };
  }
}

class LlmToolBudgetCheck {
  final bool allowToolCall;
  final bool requiresAudit;

  const LlmToolBudgetCheck._({
    required this.allowToolCall,
    required this.requiresAudit,
  });

  const LlmToolBudgetCheck.allowed()
    : this._(allowToolCall: true, requiresAudit: false);

  const LlmToolBudgetCheck.auditRequired()
    : this._(allowToolCall: false, requiresAudit: true);
}

class LlmToolBudgetEvent {
  final String type;
  final int usedCalls;
  final int previousLimit;
  final int newLimit;

  const LlmToolBudgetEvent({
    required this.type,
    required this.usedCalls,
    required this.previousLimit,
    required this.newLimit,
  });

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'usedCalls': usedCalls,
      'previousLimit': previousLimit,
      'newLimit': newLimit,
    };
  }
}

class LlmToolLedgerEntry {
  final int index;
  final String toolName;
  final String signature;
  final String argumentsPreview;
  final String outcome;
  final bool approvalRequired;
  final bool approved;
  final bool failed;
  final bool emptyResult;
  final String resultPreview;
  final bool cacheHit;
  final bool dedupBlocked;
  final int auditEscalationLevel;
  final String quality;

  const LlmToolLedgerEntry({
    required this.index,
    required this.toolName,
    required this.signature,
    required this.argumentsPreview,
    required this.outcome,
    required this.approvalRequired,
    required this.approved,
    required this.failed,
    required this.emptyResult,
    required this.resultPreview,
    this.cacheHit = false,
    this.dedupBlocked = false,
    this.auditEscalationLevel = 0,
    this.quality = 'useful',
  });

  static String buildSignature(
    String toolName,
    Map<String, dynamic> arguments,
  ) {
    final canonical = _canonicalize(arguments);
    return '$toolName:${jsonEncode(canonical)}';
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => '$key').toList()..sort();
      return {for (final key in keys) key: _canonicalize(value[key])};
    }
    if (value is List) {
      return value.map(_canonicalize).toList(growable: false);
    }
    return value;
  }

  Map<String, dynamic> toJson() {
    return {
      'index': index,
      'toolName': toolName,
      'signature': signature,
      'argumentsPreview': argumentsPreview,
      'outcome': outcome,
      'approvalRequired': approvalRequired,
      'approved': approved,
      'failed': failed,
      'emptyResult': emptyResult,
      'resultPreview': resultPreview,
      'cacheHit': cacheHit,
      'dedupBlocked': dedupBlocked,
      'auditEscalationLevel': auditEscalationLevel,
      'quality': quality,
    };
  }
}

class AgentLoopGuard {
  final String mode;
  final int? initialRoundLimit;
  final int extensionSize;
  int _modelRoundsUsed = 0;
  int? _modelRoundLimit;
  int _loopExtensionCount = 0;
  int _noProgressRounds = 0;
  int _invalidToolRounds = 0;
  String _loopStopReason = '';

  AgentLoopGuard({required String mode})
    : mode = AiAgentLoopMode.normalize(mode),
      initialRoundLimit = AiAgentLoopMode.initialRoundLimit(mode),
      extensionSize = AiAgentLoopMode.extensionSize(mode),
      _modelRoundLimit = AiAgentLoopMode.initialRoundLimit(mode);

  int get modelRoundsUsed => _modelRoundsUsed;
  int? get modelRoundLimit => _modelRoundLimit;
  int get loopExtensionCount => _loopExtensionCount;
  int get noProgressRounds => _noProgressRounds;
  int get invalidToolRounds => _invalidToolRounds;
  String get loopStopReason => _loopStopReason;
  bool get isUnlimited => _modelRoundLimit == null;

  void recordModelRoundStarted() {
    _modelRoundsUsed += 1;
  }

  bool shouldRequestApproval({required bool toolsEnabled}) {
    final limit = _modelRoundLimit;
    if (!toolsEnabled || limit == null) return false;
    return _modelRoundsUsed >= limit;
  }

  int approveExtension() {
    final currentLimit = _modelRoundLimit;
    if (currentLimit == null) return _modelRoundsUsed;
    _modelRoundLimit = currentLimit + extensionSize;
    _loopExtensionCount += 1;
    _loopStopReason = '';
    return _modelRoundLimit!;
  }

  void markStopped(String reason) {
    _loopStopReason = reason;
  }

  void recordToolRound({
    required int contentChars,
    required List<LlmToolLedgerEntry> newEntries,
  }) {
    final hasTextProgress = contentChars > 0;
    final hasUsefulToolProgress = newEntries.any(_isUsefulToolResult);
    if (hasTextProgress || hasUsefulToolProgress) {
      _noProgressRounds = 0;
    } else {
      _noProgressRounds += 1;
    }

    if (newEntries.isNotEmpty && newEntries.every(_isInvalidToolResult)) {
      _invalidToolRounds += 1;
    } else if (hasUsefulToolProgress) {
      _invalidToolRounds = 0;
    }
  }

  bool _isUsefulToolResult(LlmToolLedgerEntry entry) {
    if (entry.failed || entry.emptyResult || entry.dedupBlocked) return false;
    return !_invalidOutcomes.contains(entry.outcome);
  }

  bool _isInvalidToolResult(LlmToolLedgerEntry entry) {
    return _invalidOutcomes.contains(entry.outcome) ||
        entry.quality == ToolResultQuality.unsafeBlocked.name;
  }

  static const Set<String> _invalidOutcomes = {
    'tool_not_visible',
    'plan_execution_blocked',
    'loop_guard_blocked',
    'blocked_in_plan_mode',
    'approval_unavailable',
    'approval_rejected',
    'budget_audit_rejected',
    'connection_required',
    'tool_error',
    'empty_result',
  };

  Map<String, dynamic> toJson() {
    return {
      'agentLoopMode': mode,
      'modelRoundsUsed': _modelRoundsUsed,
      'modelRoundLimit': _modelRoundLimit,
      'loopExtensionCount': _loopExtensionCount,
      'noProgressRounds': _noProgressRounds,
      'invalidToolRounds': _invalidToolRounds,
      'loopStopReason': _loopStopReason,
    };
  }
}

class LlmToolUsageSignals {
  final int totalCalls;
  final int failedCalls;
  final int emptyResults;
  final int repeatedSignatureMaxStreak;
  final int alternatingPairMaxLength;
  final bool suspectedLoop;
  final bool likelyNotAdvancing;

  const LlmToolUsageSignals({
    required this.totalCalls,
    required this.failedCalls,
    required this.emptyResults,
    required this.repeatedSignatureMaxStreak,
    required this.alternatingPairMaxLength,
    required this.suspectedLoop,
    required this.likelyNotAdvancing,
  });

  factory LlmToolUsageSignals.fromLedger(List<LlmToolLedgerEntry> ledger) {
    var failedCalls = 0;
    var emptyResults = 0;
    var repeatedSignatureMaxStreak = 0;
    var repeatedSignatureCurrentStreak = 0;
    String? previousSignature;
    final signatures = <String>[];

    for (final entry in ledger) {
      signatures.add(entry.signature);
      if (entry.failed) {
        failedCalls += 1;
      }
      if (entry.emptyResult) {
        emptyResults += 1;
      }
      if (entry.signature == previousSignature) {
        repeatedSignatureCurrentStreak += 1;
      } else {
        repeatedSignatureCurrentStreak = 1;
        previousSignature = entry.signature;
      }
      if (repeatedSignatureCurrentStreak > repeatedSignatureMaxStreak) {
        repeatedSignatureMaxStreak = repeatedSignatureCurrentStreak;
      }
    }

    var alternatingPairMaxLength = 0;
    for (var start = 0; start < signatures.length - 1; start++) {
      final first = signatures[start];
      final second = signatures[start + 1];
      if (first == second) {
        continue;
      }
      var length = 2;
      for (var index = start + 2; index < signatures.length; index++) {
        final expected = signatures[index - 2];
        if (signatures[index] != expected ||
            signatures[index] == signatures[index - 1]) {
          break;
        }
        length += 1;
      }
      if (length > alternatingPairMaxLength) {
        alternatingPairMaxLength = length;
      }
    }

    final suspectedLoop =
        repeatedSignatureMaxStreak >= 3 ||
        alternatingPairMaxLength >= 4 ||
        (failedCalls >= 3 && ledger.length >= 4);
    final likelyNotAdvancing =
        suspectedLoop ||
        emptyResults >= 3 ||
        (failedCalls + emptyResults >= 4 && ledger.length >= 5);

    return LlmToolUsageSignals(
      totalCalls: ledger.length,
      failedCalls: failedCalls,
      emptyResults: emptyResults,
      repeatedSignatureMaxStreak: repeatedSignatureMaxStreak,
      alternatingPairMaxLength: alternatingPairMaxLength,
      suspectedLoop: suspectedLoop,
      likelyNotAdvancing: likelyNotAdvancing,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'totalCalls': totalCalls,
      'failedCalls': failedCalls,
      'emptyResults': emptyResults,
      'repeatedSignatureMaxStreak': repeatedSignatureMaxStreak,
      'alternatingPairMaxLength': alternatingPairMaxLength,
      'suspectedLoop': suspectedLoop,
      'likelyNotAdvancing': likelyNotAdvancing,
    };
  }
}

class LlmToolSafetyAuditResult {
  final bool shouldContinue;
  final String summary;
  final List<String> issues;
  final bool suspectedLoop;
  final bool goalDrift;
  final String recommendedNextAction;

  const LlmToolSafetyAuditResult({
    required this.shouldContinue,
    required this.summary,
    required this.issues,
    required this.suspectedLoop,
    required this.goalDrift,
    required this.recommendedNextAction,
  });

  factory LlmToolSafetyAuditResult.fromJson(Map<String, dynamic> json) {
    final issuesValue = json['issues'];
    final issues = issuesValue is List
        ? issuesValue
              .map((item) => '$item'.trim())
              .where((item) => item.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    return LlmToolSafetyAuditResult(
      shouldContinue: json['shouldContinue'] == true,
      summary: ('${json['summary'] ?? ''}').trim(),
      issues: issues,
      suspectedLoop: json['suspectedLoop'] == true,
      goalDrift: json['goalDrift'] == true,
      recommendedNextAction: ('${json['recommendedNextAction'] ?? ''}').trim(),
    );
  }

  factory LlmToolSafetyAuditResult.blocked({
    required String summary,
    required List<String> issues,
    required bool suspectedLoop,
    required bool goalDrift,
    required String recommendedNextAction,
  }) {
    return LlmToolSafetyAuditResult(
      shouldContinue: false,
      summary: summary,
      issues: issues,
      suspectedLoop: suspectedLoop,
      goalDrift: goalDrift,
      recommendedNextAction: recommendedNextAction,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'shouldContinue': shouldContinue,
      'summary': summary,
      'issues': issues,
      'suspectedLoop': suspectedLoop,
      'goalDrift': goalDrift,
      'recommendedNextAction': recommendedNextAction,
    };
  }
}

class CachedToolResult {
  final String result;
  final DateTime expiresAt;

  const CachedToolResult({required this.result, required this.expiresAt});

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class StreamingToolCall {
  String id;
  String name;
  String arguments;

  StreamingToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });
}

enum AgentFinalOutcome {
  success,
  cancelled,
  modelError,
  toolError,
  approvalRejected,
  planModeBlocked,
  budgetAuditRejected,
  loopGuardBlocked,
  agentLoopStopped,
  approvalUnavailable,
  planExecutionBlocked,
}

class AgentRunSummary {
  final String runId;
  final DateTime startedAt;
  final DateTime finishedAt;
  final String model;
  final String helperModel;
  final String auditModel;
  final bool planMode;
  final int promptTokens;
  final int completionTokens;
  final int toolCalls;
  final int cacheHits;
  final int dedupBlockedCalls;
  final int approvalCount;
  final int approvedCount;
  final int helperFanout;
  final int auditEscalationLevel;
  final List<String> selectedToolSet;
  final List<String> memorySources;
  final AgentFinalOutcome finalOutcome;
  final String agentLoopMode;
  final int modelRoundsUsed;
  final int? modelRoundLimit;
  final int loopExtensionCount;
  final String loopStopReason;

  const AgentRunSummary({
    required this.runId,
    required this.startedAt,
    required this.finishedAt,
    required this.model,
    required this.helperModel,
    required this.auditModel,
    required this.planMode,
    required this.promptTokens,
    required this.completionTokens,
    required this.toolCalls,
    required this.cacheHits,
    required this.dedupBlockedCalls,
    required this.approvalCount,
    required this.approvedCount,
    required this.helperFanout,
    required this.auditEscalationLevel,
    required this.selectedToolSet,
    required this.memorySources,
    required this.finalOutcome,
    this.agentLoopMode = AiAgentLoopMode.defaultValue,
    this.modelRoundsUsed = 0,
    this.modelRoundLimit,
    this.loopExtensionCount = 0,
    this.loopStopReason = '',
  });

  Map<String, dynamic> toJson() {
    return {
      'runId': runId,
      'startedAt': startedAt.toIso8601String(),
      'finishedAt': finishedAt.toIso8601String(),
      'model': model,
      'helperModel': helperModel,
      'auditModel': auditModel,
      'planMode': planMode,
      'promptTokens': promptTokens,
      'completionTokens': completionTokens,
      'toolCalls': toolCalls,
      'cacheHits': cacheHits,
      'dedupBlockedCalls': dedupBlockedCalls,
      'approvalCount': approvalCount,
      'approvedCount': approvedCount,
      'helperFanout': helperFanout,
      'auditEscalationLevel': auditEscalationLevel,
      'selectedToolSet': selectedToolSet,
      'memorySources': memorySources,
      'finalOutcome': finalOutcome.name,
      'agentLoopMode': agentLoopMode,
      'modelRoundsUsed': modelRoundsUsed,
      'modelRoundLimit': modelRoundLimit,
      'loopExtensionCount': loopExtensionCount,
      'loopStopReason': loopStopReason,
    };
  }
}
