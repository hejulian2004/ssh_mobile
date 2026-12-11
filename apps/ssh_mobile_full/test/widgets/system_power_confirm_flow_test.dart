import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:ssh_mobile/widgets/countdown_confirm_dialog.dart';
import 'package:ssh_mobile/widgets/system_power_confirm_flow.dart';

void main() {
  for (final action in SystemPowerAction.values) {
    testWidgets('issues a fresh token after confirming ${action.name}', (
      tester,
    ) async {
      final english = action == SystemPowerAction.reboot;
      final confirmLabel = english ? 'Confirm' : '确定';
      final requiredText = english ? '我确认需要重启系统' : '我确认需要关机';
      final title = english ? 'Confirm system reboot?' : '确认关闭系统？';
      final finalTitle = english ? 'Final reboot confirmation' : '最终确认关机';

      final flow = await _openPowerFlow(tester, action, english: english);
      expect(find.text(title), findsOneWidget);
      await _press(tester, confirmLabel);

      final field = find.byType(EditableText);
      expect(field, findsOneWidget);
      await tester.enterText(field, 'incorrect');
      await tester.pump();
      expect(_button(tester, confirmLabel).onPressed, isNull);
      await tester.enterText(field, requiredText);
      await tester.pump();
      await _press(tester, confirmLabel);

      expect(find.text(finalTitle), findsOneWidget);
      expect(_button(tester, '$confirmLabel (10)').onPressed, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(_button(tester, '$confirmLabel (9)').onPressed, isNull);
      await tester.pump(const Duration(seconds: 9));
      await _press(tester, confirmLabel);

      final token = await flow.result!;
      expect(token?.action, action);
      expect(token?.isFresh, isTrue);
      expect(token?.nonce, isNotEmpty);
    });
  }

  for (var stage = 1; stage <= 3; stage++) {
    testWidgets('cancelling stage $stage returns no power token', (
      tester,
    ) async {
      final flow = await _openPowerFlow(tester, SystemPowerAction.reboot);
      if (stage >= 2) await _press(tester, 'Confirm');
      if (stage == 3) {
        await tester.enterText(find.byType(EditableText), '我确认需要重启系统');
        await tester.pump();
        await _press(tester, 'Confirm');
      }
      await _press(tester, 'Cancel');
      expect(await flow.result!, isNull);
      await tester.pump(const Duration(seconds: 12));
      expect(find.byType(ShadDialog), findsNothing);
    });
  }

  testWidgets('a negative countdown enables confirm immediately', (
    tester,
  ) async {
    Future<bool>? decision;
    await tester.pumpWidget(
      _host((context) {
        decision = CountdownConfirmDialog.show(
          context,
          const ConfirmDialogCopy(
            title: 'Confirm action',
            content: 'Continue?',
            cancelLabel: 'Cancel',
            confirmLabel: 'Confirm',
          ),
          seconds: -1,
        );
      }),
    );
    await _press(tester, 'Open');
    await _press(tester, 'Confirm');
    expect(await decision!, isTrue);
  });
}

class _Flow {
  Future<SystemPowerConfirmationToken?>? result;
}

Future<_Flow> _openPowerFlow(
  WidgetTester tester,
  SystemPowerAction action, {
  bool english = true,
}) async {
  final flow = _Flow();
  await tester.pumpWidget(
    _host((context) {
      flow.result = confirmSystemPowerAction(
        context,
        action: action,
        isEnglish: english,
      );
    }),
  );
  await _press(tester, 'Open');
  return flow;
}

Widget _host(ValueChanged<BuildContext> onOpen) {
  return ShadApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => ShadButton(
          onPressed: () => onOpen(context),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

ShadButton _button(WidgetTester tester, String label) =>
    tester.widget<ShadButton>(
      find.ancestor(of: find.text(label), matching: find.byType(ShadButton)),
    );

Future<void> _press(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}
