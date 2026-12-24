import 'package:meta/meta.dart';

import '../llm/llm_runtime_types.dart';

/// Language hint carried by pure-Dart Agent contracts without depending on `app_core`.
enum AgentLanguage {
  /// Simplified Chinese prompt and status language.
  zh,

  /// English prompt and status language.
  en,
}

/// Where an AI Agent run is executed.
enum AgentExecutionTarget {
  local('local'),
  cloud('cloud');

  final String value;
  const AgentExecutionTarget(this.value);

  static AgentExecutionTarget fromValue(String? value) {
    if (value == null) return AgentExecutionTarget.local;
    return AgentExecutionTarget.values.firstWhere(
      (e) => e.value == value,
      orElse: () => AgentExecutionTarget.local,
    );
  }
}

/// Observable lifecycle states of an Agent run (aligned with cloud_agent.v1).
enum AgentRunState {
  starting('starting'),
  running('running'),
  awaitingClient('awaiting_client'),
  awaitingKey('awaiting_key'),
  completed('completed'),
  cancelled('cancelled'),
  failed('failed');

  final String value;
  const AgentRunState(this.value);

  bool get isTerminal =>
      this == AgentRunState.completed ||
      this == AgentRunState.cancelled ||
      this == AgentRunState.failed;

  static AgentRunState fromValue(String? value) {
    if (value == null) return AgentRunState.starting;
    return AgentRunState.values.firstWhere(
      (e) => e.value == value,
      orElse: () => AgentRunState.starting,
    );
  }
}

/// Non-secret immutable snapshot of a remote target for approval & routing.
/// Never carries passwords, private keys, or API keys.
@immutable
final class AgentTargetSnapshot {
  final String connectionId;
  final String displayName;
  final String hostFingerprint;
  final String hostLabel;

  const AgentTargetSnapshot({
    required this.connectionId,
    required this.displayName,
    this.hostFingerprint = '',
    this.hostLabel = '',
  });

  Map<String, dynamic> toJson() {
    return {
      'connectionId': connectionId,
      'displayName': displayName,
      'hostFingerprint': hostFingerprint,
      'hostLabel': hostLabel,
    };
  }

  factory AgentTargetSnapshot.fromJson(Map<String, dynamic> json) {
    return AgentTargetSnapshot(
      connectionId: json['connectionId'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      hostFingerprint: json['hostFingerprint'] as String? ?? '',
      hostLabel: json['hostLabel'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AgentTargetSnapshot &&
        other.connectionId == connectionId &&
        other.displayName == displayName &&
        other.hostFingerprint == hostFingerprint &&
        other.hostLabel == hostLabel;
  }

  @override
  int get hashCode =>
      Object.hash(connectionId, displayName, hostFingerprint, hostLabel);
}

/// Approval decision returned by the client for a gated tool invocation.
enum AgentApprovalDecisionKind { approveOnce, approveSession, deny }

@immutable
final class AgentApprovalDecision {
  final AgentApprovalDecisionKind kind;
  final String reason;

  const AgentApprovalDecision({required this.kind, this.reason = ''});

  const AgentApprovalDecision.approveOnce()
    : kind = AgentApprovalDecisionKind.approveOnce,
      reason = '';

  const AgentApprovalDecision.approveSession()
    : kind = AgentApprovalDecisionKind.approveSession,
      reason = '';

  const AgentApprovalDecision.deny([this.reason = ''])
    : kind = AgentApprovalDecisionKind.deny;

  bool get isApproved =>
      kind == AgentApprovalDecisionKind.approveOnce ||
      kind == AgentApprovalDecisionKind.approveSession;
}

/// Immutable request contract for starting a local or cloud Agent run.
@immutable
final class AgentRunRequest {
  final String runId;
  final String chatId;
  final AgentExecutionTarget target;
  final String model;
  final String userRequest;
  final List<Map<String, dynamic>> messagesJson;
  final Set<String>? allowedTools;
  final Set<String> selectedConnectionIds;
  final Map<String, AgentTargetSnapshot> targetSnapshots;
  final List<String> memorySources;
  final bool planMode;
  final bool hasApprovedPlan;
  final bool forceContextCompression;
  final AgentLanguage language;

  AgentRunRequest({
    required this.runId,
    required this.chatId,
    required this.target,
    required this.model,
    required this.userRequest,
    required List<Map<String, dynamic>> messagesJson,
    Set<String>? allowedTools,
    Set<String> selectedConnectionIds = const {},
    Map<String, AgentTargetSnapshot> targetSnapshots = const {},
    List<String> memorySources = const [],
    this.planMode = false,
    this.hasApprovedPlan = false,
    this.forceContextCompression = false,
    this.language = AgentLanguage.zh,
  }) : messagesJson = List<Map<String, dynamic>>.unmodifiable(messagesJson),
       allowedTools = allowedTools == null
           ? null
           : Set<String>.unmodifiable(allowedTools),
       selectedConnectionIds = Set<String>.unmodifiable(selectedConnectionIds),
       targetSnapshots = Map<String, AgentTargetSnapshot>.unmodifiable(
         targetSnapshots,
       ),
       memorySources = List<String>.unmodifiable(memorySources);
}

/// Cancellation and interactive control channel for a single Agent run.
final class AgentRunControl {
  final LlmCancellationToken cancellationToken;

  AgentRunControl({LlmCancellationToken? cancellationToken})
    : cancellationToken = cancellationToken ?? LlmCancellationToken();

  bool get isCancelled => cancellationToken.isCancelled;

  void cancel() => cancellationToken.cancel();
}

/// Streamed events produced by an [AgentRunExecutor].
sealed class AgentRunEvent {
  final String runId;
  final int seq;
  final DateTime timestamp;

  const AgentRunEvent({
    required this.runId,
    required this.seq,
    required this.timestamp,
  });
}

final class AgentTextChunkEvent extends AgentRunEvent {
  final String chunk;

  const AgentTextChunkEvent({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.chunk,
  });
}

final class AgentTraceRunEvent extends AgentRunEvent {
  final String kind;
  final String title;
  final String content;
  final Map<String, dynamic> metadata;

  const AgentTraceRunEvent({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.kind,
    required this.title,
    required this.content,
    this.metadata = const {},
  });
}

final class AgentStateChangedEvent extends AgentRunEvent {
  final AgentRunState state;
  final String detail;
  final DateTime? deadline;

  const AgentStateChangedEvent({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.state,
    this.detail = '',
    this.deadline,
  });
}

final class AgentRunCompletedEvent extends AgentRunEvent {
  final String finalOutcome;
  final String answer;
  final Object? error;
  final Map<String, dynamic>? statsJson;

  const AgentRunCompletedEvent({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.finalOutcome,
    required this.answer,
    this.error,
    this.statsJson,
  });

  bool get succeeded =>
      finalOutcome == 'success' || finalOutcome == 'completed';
}

/// Unified execution boundary implemented by both local and cloud runners.
abstract interface class AgentRunExecutor {
  AgentExecutionTarget get target;

  Stream<AgentRunEvent> run(AgentRunRequest request, AgentRunControl control);
}
