import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:path/path.dart' as p;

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
      required List<Map<String, String>> history,
      required Set<String> allowedTools,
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
/// 3. Only pending turns with a safe checkpoint may restart after key loss.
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
    if (runId.isEmpty ||
        runId.length > 128 ||
        runId.contains(RegExp(r'[^A-Za-z0-9._-]'))) {
      throw const FormatException('Invalid run id');
    }

    return File(p.join(workspaceRoot, '.agent', 'runs', '$runId.log'));
  }

  /// Starts a new run and streams emitted [CloudAgentServerFrame]s.
  /// [apiKey] is stored in RAM only and scrubbed before any disk write.
  Future<void> startRun({
    required String runId,
    required String chatId,
    required String model,
    required String apiKey,
    required String userRequest,
    List<Map<String, String>> history = const [],
    Set<String> allowedTools = const {},
    required bool Function() isClientConnected,
    required void Function(CloudAgentServerFrame frame) onFrame,
  }) async {
    final logFile = _runLogFile(runId);
    logFile.parent.createSync(recursive: true);
    logFile.createSync(exclusive: true);
    final run = _attach(
      runId,
      chatId,
      model,
      userRequest,
      history,
      allowedTools,
      logFile,
      isClientConnected,
      onFrame,
    );
    if (apiKey.trim().isEmpty) {
      // Only a turn that has never started is safe to replay from scratch.
      File('${logFile.path}.pending').writeAsStringSync(
        jsonEncode({
          'chatId': chatId,
          'model': model,
          'userRequest': userRequest,
          'history': history,
          'allowedTools': allowedTools.toList(),
        }),
        flush: true,
      );
      _emitState(
        run,
        AgentRunState.awaitingKey,
        detail: 'Missing ephemeral API key; send ProvideKey to continue.',
      );
      return;
    }

    await _executeRunBody(run, apiKey);
  }

  _ActiveRun _attach(
    String runId,
    String chatId,
    String model,
    String userRequest,
    List<Map<String, String>> history,
    Set<String> allowedTools,
    File logFile,
    bool Function() isClientConnected,
    void Function(CloudAgentServerFrame) onFrame,
  ) {
    final run = _ActiveRun(
      runId: runId,
      chatId: chatId,
      model: model,
      userRequest: userRequest,
      history: history,
      allowedTools: allowedTools,
      logFile: logFile,
      cancellationToken: LlmCancellationToken(),
      isClientConnected: isClientConnected,
      onFrame: onFrame,
    );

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

    return run;
  }

  Future<void> _executeRunBody(_ActiveRun run, String apiKey) async {
    run.waiting = false;
    final pending = File('${run.logFile.path}.pending');
    if (pending.existsSync()) pending.deleteSync();
    var pendingText = '';
    void writeText(String chunk) {
      if (chunk.isEmpty) return;
      _emitAndAppend(run, 'text_delta', {'chunk': chunk});
    }

    try {
      _emitState(run, AgentRunState.running);
      final answer = await turnRunner(
        runId: run.runId,
        model: run.model,
        apiKey: apiKey,
        userRequest: run.userRequest,
        history: run.history,
        allowedTools: run.allowedTools,
        sandboxTools: sandboxTools,
        clientToolProxy: run.clientToolProxy!,
        cancellationToken: run.cancellationToken,
        emitText: (chunk) {
          // Hold a possible key prefix across consecutive SSE deltas.
          final clean = _scrubKey(pendingText + chunk, apiKey);
          var suffix = clean.length.clamp(0, apiKey.length - 1);
          while (suffix > 0 && !clean.endsWith(apiKey.substring(0, suffix))) {
            suffix--;
          }
          pendingText = clean.substring(clean.length - suffix);
          writeText(clean.substring(0, clean.length - suffix));
        },
        emitTrace: (kind, title, content) {
          _emitAndAppend(run, 'trace_event', {
            'eventType': kind,
            'title': _scrubKey(title, apiKey),
            'content': _scrubKey(secretPolicy.redactText(content), apiKey),
          });
        },
      );
      run.cancellationToken.throwIfCancelled();
      writeText(pendingText);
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
      _activeRuns.remove(run.runId);
    }
  }

  /// Re-supplies an ephemeral BYOK API key for a run paused in `awaiting_key`.
  Future<bool> provideKey(String runId, String apiKey) async {
    final run = _activeRuns[runId];
    if (run == null || !run.waiting || apiKey.trim().isEmpty) return false;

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
    if (run.waiting) {
      final pending = File('${run.logFile.path}.pending');
      if (pending.existsSync()) pending.deleteSync();
      _emitState(run, AgentRunState.cancelled);
      _emitAndAppend(run, 'run_completed', {'finalOutcome': 'cancelled'});
      _activeRuns.remove(runId);
    }
    return true;
  }

  int get activeCount => _activeRuns.length;
  bool hasRun(String id) => _runLogFile(id).existsSync();

  /// Replays all persisted frames with `seq > lastSeq` for [runId].
  /// Restore pending turns only, to avoid repeating side effects.
  Future<List<CloudAgentServerFrame>> resumeRun(
    String runId, {
    required int lastSeq,
    void Function(CloudAgentServerFrame frame)? onFrame,
    bool Function()? isClientConnected,
  }) async {
    final logFile = _runLogFile(runId);
    if (!logFile.existsSync()) return const [];

    final lines = logFile.readAsLinesSync();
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
    if (active != null && onFrame != null) {
      active.onFrame = onFrame;
      active.isClientConnected = isClientConnected ?? () => true;
      active.clientToolProxy?.onClientReconnected();
    } else if (active == null && !hasTerminal && highestSeq > 0) {
      final pending = File('${logFile.path}.pending');
      if (!pending.existsSync()) {
        // Never rerun an interrupted side effect without a safe checkpoint.
        final failure = CloudAgentServerFrame(
          seq: highestSeq + 1,
          runId: runId,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          kind: 'run_completed',
          payload: const {
            'finalOutcome': 'failed',
            'errorMessage': 'Interrupted without a safe checkpoint.',
          },
        );
        logFile.writeAsStringSync(
          '${jsonEncode(failure.toJson())}\n',
          mode: FileMode.append,
          flush: true,
        );
        replayed.add(failure);
        onFrame?.call(failure);
      } else {
        final data =
            jsonDecode(pending.readAsStringSync()) as Map<String, dynamic>;
        final restored = _attach(
          runId,
          data['chatId'] as String,
          data['model'] as String,
          data['userRequest'] as String,
          [
            for (final m in data['history'] as List? ?? [])
              Map<String, String>.from(m as Map),
          ],
          Set<String>.from(data['allowedTools'] as List? ?? []),
          logFile,
          isClientConnected ?? () => onFrame != null,
          onFrame ?? (_) {},
        );
        restored.seq = highestSeq;
      }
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
  final List<Map<String, String>> history;
  final Set<String> allowedTools;
  final File logFile;
  final LlmCancellationToken cancellationToken;
  bool Function() isClientConnected;
  void Function(CloudAgentServerFrame frame) onFrame;

  int seq = 0;
  bool waiting = true;
  ClientToolProxy? clientToolProxy;

  _ActiveRun({
    required this.runId,
    required this.chatId,
    required this.model,
    required this.userRequest,
    required this.history,
    required this.allowedTools,
    required this.logFile,
    required this.cancellationToken,
    required this.isClientConnected,
    required this.onFrame,
  });
}
