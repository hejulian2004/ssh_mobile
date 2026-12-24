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

/// Identifying metadata for a single local or cloud Agent run.
@immutable
final class AgentRunIdentity {
  /// Unique identifier generated for this run.
  final String runId;

  /// Chat conversation identifier owning the run.
  final String chatId;

  /// Execution target (`local` or `cloud`).
  final AgentExecutionTarget target;

  /// Model identifier selected for the run.
  final String model;

  /// Creates an immutable identity descriptor for an Agent run.
  const AgentRunIdentity({
    required this.runId,
    required this.chatId,
    required this.target,
    required this.model,
  });
}

/// Prompt content, conversation history, and language hint for an Agent run.
@immutable
final class AgentRunPrompt {
  /// Latest user prompt text.
  final String userRequest;

  /// Unmodifiable JSON-serialized message history.
  final List<Map<String, dynamic>> messagesJson;

  /// Language hint for system prompts and status text.
  final AgentLanguage language;

  /// Creates an immutable prompt bundle with an unmodifiable history list.
  AgentRunPrompt({
    required this.userRequest,
    required List<Map<String, dynamic>> messagesJson,
    this.language = AgentLanguage.zh,
  }) : messagesJson = List<Map<String, dynamic>>.unmodifiable(messagesJson);
}

/// Tool, target connection, snapshot, and memory scope authorized for a run.
@immutable
final class AgentRunScope {
  /// Optional allowlist of tool names; `null` leaves policy unrestricted.
  final Set<String>? allowedTools;

  /// Connection identifiers selected by the user.
  final Set<String> selectedConnectionIds;

  /// Immutable non-secret metadata snapshots keyed by connection ID.
  final Map<String, AgentTargetSnapshot> targetSnapshots;

  /// Memory source identifiers included in context assembly.
  final List<String> memorySources;

  /// Creates an immutable authorization scope with unmodifiable collections.
  AgentRunScope({
    Set<String>? allowedTools,
    Set<String> selectedConnectionIds = const {},
    Map<String, AgentTargetSnapshot> targetSnapshots = const {},
    List<String> memorySources = const [],
  }) : allowedTools = allowedTools == null
           ? null
           : Set<String>.unmodifiable(allowedTools),
       selectedConnectionIds = Set<String>.unmodifiable(selectedConnectionIds),
       targetSnapshots = Map<String, AgentTargetSnapshot>.unmodifiable(
         targetSnapshots,
       ),
       memorySources = List<String>.unmodifiable(memorySources);
}

/// Execution mode flags controlling planning and context compression behavior.
@immutable
final class AgentRunOptions {
  /// Whether the run should operate in planning mode.
  final bool planMode;

  /// Whether an approved plan already exists for this run.
  final bool hasApprovedPlan;

  /// Whether context compression must run before the provider call.
  final bool forceContextCompression;

  /// Creates execution mode flags for an Agent run.
  const AgentRunOptions({
    this.planMode = false,
    this.hasApprovedPlan = false,
    this.forceContextCompression = false,
  });
}

/// Immutable request contract for starting a local or cloud Agent run.
@immutable
final class AgentRunRequest {
  /// Run identifiers and target model metadata.
  final AgentRunIdentity identity;

  /// User request, conversation history, and language hint.
  final AgentRunPrompt prompt;

  /// Authorized tool, connection, snapshot, and memory scope.
  final AgentRunScope scope;

  /// Execution flags for planning and compression.
  final AgentRunOptions options;

  /// Creates an immutable Agent run request grouped into cohesive value objects.
  AgentRunRequest({
    required this.identity,
    required this.prompt,
    AgentRunScope? scope,
    this.options = const AgentRunOptions(),
  }) : scope = scope ?? AgentRunScope();

  /// Unique identifier generated for this run.
  String get runId => identity.runId;

  /// Chat conversation identifier owning the run.
  String get chatId => identity.chatId;

  /// Execution target (`local` or `cloud`).
  AgentExecutionTarget get target => identity.target;

  /// Model identifier selected for the run.
  String get model => identity.model;

  /// Latest user prompt text.
  String get userRequest => prompt.userRequest;

  /// Unmodifiable JSON-serialized message history.
  List<Map<String, dynamic>> get messagesJson => prompt.messagesJson;

  /// Language hint for system prompts and status text.
  AgentLanguage get language => prompt.language;

  /// Optional allowlist of tool names.
  Set<String>? get allowedTools => scope.allowedTools;

  /// Connection identifiers selected by the user.
  Set<String> get selectedConnectionIds => scope.selectedConnectionIds;

  /// Immutable non-secret metadata snapshots keyed by connection ID.
  Map<String, AgentTargetSnapshot> get targetSnapshots => scope.targetSnapshots;

  /// Memory source identifiers included in context assembly.
  List<String> get memorySources => scope.memorySources;

  /// Whether the run should operate in planning mode.
  bool get planMode => options.planMode;

  /// Whether an approved plan already exists for this run.
  bool get hasApprovedPlan => options.hasApprovedPlan;

  /// Whether context compression must run before the provider call.
  bool get forceContextCompression => options.forceContextCompression;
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
