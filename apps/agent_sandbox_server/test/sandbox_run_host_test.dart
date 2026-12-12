import 'dart:io';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';
import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sandbox_run_host_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'streams events, persists seq log for Resume, and never writes BYOK key to disk',
    () async {
      const secretKey = 'sk-ephemeral-secret-key-9999999999';
      final host = SandboxRunHost(
        workspaceRoot: tempDir.path,
        turnRunner:
            ({
              required runId,
              required model,
              required apiKey,
              required userRequest,
              required history,
              required allowedTools,
              required sandboxTools,
              required clientToolProxy,
              required cancellationToken,
              required emitText,
              required emitTrace,
            }) async {
              expect(apiKey, secretKey);
              emitTrace('llm', 'Request', 'Using $secretKey for $model');
              emitText(secretKey.substring(0, 5));
              emitText('${secretKey.substring(5)} echo');
              return 'Answer with accidental $secretKey echo';
            },
      );

      final liveFrames = <CloudAgentServerFrame>[];
      await host.startRun(
        runId: 'run-secret-1',
        chatId: 'chat-1',
        model: 'gpt-5',
        apiKey: secretKey,
        userRequest: 'hi',
        isClientConnected: () => true,
        onFrame: liveFrames.add,
      );

      expect(
        liveFrames.firstWhere((f) => f.kind == 'text_delta').payload['chunk'],
        '${ToolSecretPolicy.redacted} echo',
      );
      expect(liveFrames.length, greaterThanOrEqualTo(4));
      expect(liveFrames.map((f) => f.seq).toList(), [1, 2, 3, 4, 5]);

      // Verify disk event log contains zero occurrences of the BYOK API key.
      final logFile = File(
        p.join(tempDir.path, '.agent', 'runs', 'run-secret-1.log'),
      );
      expect(await logFile.exists(), isTrue);
      final rawLog = await logFile.readAsString();
      expect(rawLog, isNot(contains(secretKey)));
      expect(rawLog, contains(ToolSecretPolicy.redacted));

      // Verify Resume replays strictly seq > lastSeq.
      final replayed = await host.resumeRun('run-secret-1', lastSeq: 3);
      expect(replayed.map((f) => f.seq).toList(), [4, 5]);
    },
  );

  test(
    'transitions to awaiting_client when offline and fails closed on timeout',
    () async {
      var online = false;
      final host = SandboxRunHost(
        workspaceRoot: tempDir.path,
        awaitingClientTimeout: const Duration(milliseconds: 80),
        turnRunner:
            ({
              required runId,
              required model,
              required apiKey,
              required userRequest,
              required history,
              required allowedTools,
              required sandboxTools,
              required clientToolProxy,
              required cancellationToken,
              required emitText,
              required emitTrace,
            }) async {
              final callbackResult = await clientToolProxy.invoke(
                toolName: 'ssh.run_command',
                argumentsJson: '{"command":"uptime"}',
                targetSnapshot: const AgentTargetSnapshot(
                  connectionId: 'conn-1',
                  displayName: 'Prod',
                ),
                cancellationToken: cancellationToken,
              );
              expect(callbackResult.ok, isFalse);
              expect(callbackResult.errorCode, 'AWAITING_CLIENT_TIMEOUT');
              return 'failed-closed';
            },
      );

      final emitted = <CloudAgentServerFrame>[];
      await host.startRun(
        runId: 'run-offline-1',
        chatId: 'chat-1',
        model: 'gpt-5',
        apiKey: 'sk-valid-temp-key-1234567890',
        userRequest: 'run ssh',
        isClientConnected: () => online,
        onFrame: emitted.add,
      );

      // Offline client did not receive live frames, so replay from disk log.
      final replayed = await host.resumeRun('run-offline-1', lastSeq: 0);
      final states = replayed
          .where((f) => f.kind == 'run_state_changed')
          .map((f) => f.payload['state'])
          .toList();
      expect(states, contains(AgentRunState.awaitingClient.value));
    },
  );

  test(
    'emits awaiting_key on restart resume for non-terminal run and resumes via ProvideKey',
    () async {
      final host1 = SandboxRunHost(
        workspaceRoot: tempDir.path,
        turnRunner:
            ({
              required runId,
              required model,
              required apiKey,
              required userRequest,
              required history,
              required allowedTools,
              required sandboxTools,
              required clientToolProxy,
              required cancellationToken,
              required emitText,
              required emitTrace,
            }) async {
              emitText('continued-after-key');
              return 'continued-after-key';
            },
      );

      final frames = <CloudAgentServerFrame>[];
      await host1.startRun(
        runId: 'run-key-1',
        chatId: 'chat-1',
        model: 'gpt-5',
        apiKey: '',
        userRequest: 'hi',
        isClientConnected: () => true,
        onFrame: frames.add,
      );
      expect(frames.last.payload['state'], AgentRunState.awaitingKey.value);

      // Simulate a fresh SandboxRunHost after container restart.
      final restartedHost = SandboxRunHost(
        workspaceRoot: tempDir.path,
        turnRunner: host1.turnRunner,
      );
      final replayed = await restartedHost.resumeRun('run-key-1', lastSeq: 0);
      expect(replayed.last.payload['state'], AgentRunState.awaitingKey.value);

      final restored = <CloudAgentServerFrame>[];
      await restartedHost.resumeRun(
        'run-key-1',
        lastSeq: replayed.last.seq,
        onFrame: restored.add,
      );
      expect(
        await restartedHost.provideKey('run-key-1', 'replacement'),
        isTrue,
      );
      expect(restored.last.kind, 'run_completed');
      expect(restored.first.seq, replayed.last.seq + 1);
      expect(await restartedHost.provideKey('run-key-1', 'duplicate'), isFalse);
      expect(
        (await restartedHost.resumeRun(
          'run-key-1',
          lastSeq: restored.last.seq,
        )),
        isEmpty,
      );
    },
  );

  test('ProvideKey on active run completes execution once', () async {
    final host1 = SandboxRunHost(
      workspaceRoot: tempDir.path,
      turnRunner:
          ({
            required runId,
            required model,
            required apiKey,
            required userRequest,
            required history,
            required allowedTools,
            required sandboxTools,
            required clientToolProxy,
            required cancellationToken,
            required emitText,
            required emitTrace,
          }) async => 'ok',
    );
    final frames = <CloudAgentServerFrame>[];
    await host1.startRun(
      runId: 'run-key-1',
      chatId: 'c',
      model: 'm',
      apiKey: '',
      userRequest: 'hi',
      isClientConnected: () => true,
      onFrame: frames.add,
    );
    final resumed = await host1.provideKey(
      'run-key-1',
      'sk-new-ephemeral-12345678',
    );
    expect(resumed, isTrue);
    expect(frames.last.kind, 'run_completed');
    expect(frames.last.payload['finalOutcome'], 'success');
  });
}
