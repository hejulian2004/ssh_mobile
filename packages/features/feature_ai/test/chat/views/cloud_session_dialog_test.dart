import 'package:app_core/app_core.dart';
import 'package:feature_ai/ai_chat.dart' show AiStrings;
import 'package:feature_ai/feature_ai.dart';
import 'package:feature_ai/src/chat/views/widgets/cloud_session_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Session extends Fake implements CloudAgentSession {
  @override
  String get host => 'example.test';
  @override
  Future<bool> hasSession() async => true;
}

class _VM extends Fake implements AiChatViewModel {
  @override
  final cloudSession = _Session();
  @override
  bool get cloudConsent => false;
  int switches = 0;
  @override
  Future<void> switchExecution(String id, bool cloud) async {
    switches++;
  }
}

void main() {
  testWidgets('cancel consent keeps the local target', (tester) async {
    final vm = _VM();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => switchAgent(
                ctx,
                vm,
                const AgentSwitch('id', cloud: true),
                const AiStrings(AppLanguage.en),
              ),
              child: const Text('switch'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('example.test'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(vm.switches, 0);
    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cloud'));
    await tester.pumpAndSettle();
    expect(vm.switches, 1);
  });
}
