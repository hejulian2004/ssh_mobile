import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:feature_ai/ai_chat.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('exposes only a single toggle button between local and cloud', (
    tester,
  ) async {
    var current = AgentExecutionTarget.local;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return AgentExecutionTargetToggle(
                target: current,
                onChanged: (next) => setState(() => current = next),
              );
            },
          ),
        ),
      ),
    );

    expect(
      find.byKey(const Key('agent_execution_target_toggle')),
      findsOneWidget,
    );
    expect(find.text('本地'), findsOneWidget);
    expect(find.text('云端'), findsNothing);

    await tester.tap(find.byKey(const Key('agent_execution_target_toggle')));
    await tester.pumpAndSettle();

    expect(current, AgentExecutionTarget.cloud);
    expect(find.text('云端'), findsOneWidget);
    expect(find.text('本地'), findsNothing);

    await tester.tap(find.byKey(const Key('agent_execution_target_toggle')));
    await tester.pumpAndSettle();

    expect(current, AgentExecutionTarget.local);
    expect(find.text('本地'), findsOneWidget);
  });

  testWidgets('ignores taps when disabled', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgentExecutionTargetToggle(
            target: AgentExecutionTarget.local,
            enabled: false,
            onChanged: (_) => calls++,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('agent_execution_target_toggle')));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });
}
