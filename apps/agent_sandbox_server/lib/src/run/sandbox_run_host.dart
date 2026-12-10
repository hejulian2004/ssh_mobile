import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:path/path.dart' as p;

import '../protocol/cloud_agent_frame.dart';
import '../tools/client_tool_proxy.dart';
import '../tools/sandbox_tools.dart';

/// Callback that executes a single agent turn inside the sandbox using the
/// ephemeral in-memory [apiKey] and emits text/trace events via [emitText] and
/// [emitTrace].
typedef SandboxAgentTurnRunner =
    Future<String> Function({
      required String runId,
      required String model,
      required String apiKey,
      required String userRequest,
      required SandboxToolExecutor sandboxTools,
      required ClientToolProxy clientToolProxy,
      required LlmCancellationToken cancellationToken,
      required void Function(String chunk) emitText,
      required void Function(String kind, String title, String content)
      emitTrace,
    });

/// Hosts cloud agent runs inside a single user's Sandbox.
///
/// Guarantees:
/// 1. Every emitted [CloudAgentServerFrame] has a strictly increasing `seq`
///    and is appended to `/workspace/.agent/runs/<runId>.log` for Resume.
/// 2. BYOK `apiKey` is held strictly in memory (never written to disk or logs).
/// 3. If a run resumes after process restart without an in-memory key, it
///    transitions to [AgentRunState.awaitingKey] until `ProvideKey` arrives.
final class SandboxRunHost {
  final String workspaceRoot;
  final SandboxToolExecutor sandboxTools;
  final SandboxAgentTurnRunner turnRunner;
  final Duration awaitingClientTimeout;
  final ToolSecretPolicy secretPolicy;

  final Map<String, _ActiveRun> _activeRuns = {};

  SandboxRunHost({
    required this.workspaceRoot,
    required this.turnRunner,
    SandboxToolExecutor? sandboxTools,
    this.awaitingClientTimeout = const Duration(minutes: 30),
    this.secretPolicy = const ToolSecretPolicy(),
  }) : sandboxTools =
           sandboxTools ?? SandboxToolExecutor(workspaceRoot: workspaceRoot);

  File _runLogFile(String runId) {
    final safeId = runId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File(p.join(workspaceRoot, '.agent', 'runs', '$safeId.log'));
  }

  /// Starts a new run and streams emitted [CloudAgentServerFrame]s.
  /// [apiKey] is stored in RAM only and scrubbed before any disk write.
  Future<void> startRun({
    required String runId,
    required String chatId,
    required String model,
    required String apiKey,
    required String userRequest,
    required bool Function() isClientConnected,
    required void Function(CloudAgentServerFrame frame) onFrame,
  }) async {
    final logFile = _runLogFile(runId);
    await logFile.parent.create(recursive: true);

    final run = _ActiveRun(
      runId: runId,
      chatId: chatId,
      model: model,
      userRequest: userRequest,
      logFile: logFile,
      cancellationToken: LlmCancellationToken(),
      isClientConnected: isClientConnected,
      onFrame: onFrame,
    );
    run.ephemeralApiKey = apiKey;
    _activeRuns[runId] = run;

    late final ClientToolProxy proxy;
    proxy = ClientToolProxy(
      awaitingClientTimeout: awaitingClientTimeout,
      isClientConnected: () => run.isClientConnected(),
      onEmitToolCall: (call) {
        _emitAndAppend(run, 'client_tool_call', call.toJson());
      },
      onStateChanged: (state, detail, deadline) {
        _emitState(run, state, detail: detail, deadline: deadline);
      },
    );
    run.clientToolProxy = proxy;

    if (apiKey.trim().isEmpty) {
      _emitState(
        run,
        AgentRunState.awaitingKey,
        detail: 'Missing ephemeral API key; send ProvideKey to continue.',
      );
      return;
    }

    await _executeRunBody(run, apiKey);
  }

  Future<void> _executeRunBody(_ActiveRun run, String apiKey) async {
    _emitState(run, AgentRunState.running);
    try {
      final answer = await turnRunner(
        runId: run.runId,
        model: run.model,
        apiKey: apiKey,
        userRequest: run.userRequest,
        sandboxTools: sandboxTools,
        clientToolProxy: run.clientToolProxy!,
        cancellationToken: run.cancellationToken,
        emitText: (chunk) {
          _emitAndAppend(run, 'text_delta', {
            'chunk': _scrubKey(chunk, apiKey),
          });
        },
        emitTrace: (kind, title, content) {
          _emitAndAppend(run, 'trace_event', {
            'eventType': kind,
            'title': title,
            'content': _scrubKey(secretPolicy.redactText(content), apiKey),
          });
        },
      );
      _emitState(run, AgentRunState.completed);
      _emitAndAppend(run, 'run_completed', {
        'finalOutcome': 'success',
        'answer': _scrubKey(answer, apiKey),
      });
    } on LlmCancelledException {
      _emitState(run, AgentRunState.cancelled);
      _emitAndAppend(run, 'run_completed', {
        'finalOutcome': 'cancelled',
        'answer': '',
      });
    } catch (e) {
      final safeError = _scrubKey(
        secretPolicy.redactText(e.toString()),
        apiKey,
      );
      _emitState(run, AgentRunState.failed, detail: safeError);
      _emitAndAppend(run, 'run_completed', {
        'finalOutcome': 'failed',
        'errorMessage': safeError,
      });
    } finally {
      // Zero out the ephemeral key reference once the turn finishes.
      run.ephemeralApiKey = null;
    }
  }

  /// Re-supplies an ephemeral BYOK API key for a run paused in `awaiting_key`.
  Future<bool> provideKey(String runId, String apiKey) async {
    final run = _activeRuns[runId];
    if (run == null || apiKey.trim().isEmpty) return false;
    run.ephemeralApiKey = apiKey;
    await _executeRunBody(run, apiKey);
    return true;
  }

  bool deliverClientToolResult(String runId, ClientToolCallbackResult result) {
    final run = _activeRuns[runId];
    return run?.clientToolProxy?.complete(result) ?? false;
  }

  bool cancelRun(String runId) {
    final run = _activeRuns[runId];
    if (run == null) return false;
    run.cancellationToken.cancel();
    return true;
  }

  /// Replays all persisted frames with `seq > lastSeq` for [runId].
  /// If the run existed on disk prior to a restart and is not terminal,
  /// emits an `awaiting_key` state frame so the client can re-supply its BYOK key.
  Future<List<CloudAgentServerFrame>> resumeRun(
    String runId, {
    required int lastSeq,
    void Function(CloudAgentServerFrame frame)? onFrame,
  }) async {
    final logFile = _runLogFile(runId);
    if (!await logFile.exists()) return const [];

    final lines = await logFile.readAsLines();
    final replayed = <CloudAgentServerFrame>[];
    var highestSeq = 0;
    var hasTerminal = false;

    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final frame = CloudAgentServerFrame.fromJson(
        jsonDecode(line) as Map<String, dynamic>,
      );
      if (frame.seq > highestSeq) highestSeq = frame.seq;
      if (frame.kind == 'run_completed') hasTerminal = true;
      if (frame.seq > lastSeq) {
        replayed.add(frame);
        onFrame?.call(frame);
      }
    }

    final active = _activeRuns[runId];
    if (active != null) {
      active.clientToolProxy?.onClientReconnected();
    } else if (!hasTerminal && highestSeq > 0) {
      final awaitingKeyFrame = CloudAgentServerFrame(
        seq: highestSeq + 1,
        runId: runId,
        timestampMs: DateTime.now().toUtc().millisecondsSinceEpoch,
        kind: 'run_state_changed',
        payload: {
          'state': AgentRunState.awaitingKey.value,
          'detail':
              'Sandbox restarted; ephemeral API key required to continue.',
        },
      );
      replayed.add(awaitingKeyFrame);
      onFrame?.call(awaitingKeyFrame);
    }

    return replayed;
  }

  void _emitState(
    _ActiveRun run,
    AgentRunState state, {
    String detail = '',
    DateTime? deadline,
  }) {
    _emitAndAppend(run, 'run_state_changed', {
      'state': state.value,
      'detail': detail,
      if (deadline != null) 'deadlineMs': deadline.millisecondsSinceEpoch,
    });
  }

  void _emitAndAppend(
    _ActiveRun run,
    String kind,
    Map<String, dynamic> payload,
  ) {
    final frame = CloudAgentServerFrame(
      seq: ++run.seq,
      runId: run.runId,
      timestampMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      kind: kind,
      payload: payload,
    );
    run.logFile.writeAsStringSync(
      '${jsonEncode(frame.toJson())}\n',
      mode: FileMode.append,
      flush: true,
    );
    if (run.isClientConnected()) {
      run.onFrame(frame);
    }
  }

  String _scrubKey(String text, String apiKey) {
    if (apiKey.isEmpty) return text;
    return text.replaceAll(apiKey, ToolSecretPolicy.redacted);
  }
}

final class _ActiveRun {
  final String runId;
  final String chatId;
  final String model;
  final String userRequest;
  final File logFile;
  final LlmCancellationToken cancellationToken;
  final bool Function() isClientConnected;
  final void Function(CloudAgentServerFrame frame) onFrame;

  int seq = 0;
  String? ephemeralApiKey;
  ClientToolProxy? clientToolProxy;

  _ActiveRun({
    required this.runId,
    required this.chatId,
    required this.model,
    required this.userRequest,
    required this.logFile,
    required this.cancellationToken,
    required this.isClientConnected,
    required this.onFrame,
  });
}
