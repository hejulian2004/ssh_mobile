import 'dart:async';

import 'package:feature_terminal/feature_terminal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_core/ssh_core.dart';

import '../../../fakes/terminal_test_fakes.dart';

void main() {
  testWidgets('large output yields between frames and preserves ANSI state', (
    tester,
  ) async {
    final output = StreamController<String>.broadcast(sync: true);
    final now = DateTime(2026);
    final terminal = FakeTerminalCapability(
      sessions: [
        SshTerminalSession(
          id: 'frame-session',
          connectionId: 'conn',
          connectionName: 'server',
          displayName: 'window',
          tmuxSessionName: null,
          tmuxAutoDeleteSeconds: null,
          fontSize: 13,
          state: SshConnectionState.connected,
          errorMessage: null,
          createdAt: now,
          updatedAt: now,
          output: output.stream,
          outputText: 'ready',
          estimatedMemoryBytes: 0,
        ),
      ],
    );
    final viewModel = TerminalSessionViewModel(
      sshSessionManager: FakeSshSessionManager(terminal),
      sessionId: 'frame-session',
      connectionId: 'conn',
    );
    addTearDown(viewModel.dispose);
    addTearDown(output.close);
    addTearDown(terminal.close);
    await tester.pump();

    output.add('${List.filled(16383, 'x').join()}\x1b[31m🚀-tail\x1b[0m');
    await tester.pump(const Duration(milliseconds: 32));
    expect(viewModel.terminal.buffer.getText(), isNot(contains('-tail')));
    for (var frame = 0; frame < 35; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final text = viewModel.terminal.buffer.getText();
    expect(text, contains('🚀-tail'));
    expect(text, isNot(contains('[31m')));
  });
}
