// 跨平台回车键、输入法和焦点行为的回归测试。
import 'package:app_ui/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 模拟桌面键盘操作，并检查移动端原有行为。
void main() {
  final desktop = TargetPlatformVariant({
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  });

  testWidgets(
    'submit only the focused editor, once per press, after composition',
    (tester) async {
      var submits = 0;
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final button = FocusNode();
      addTearDown(button.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppDesktopSubmit(
              onSubmit: () => submits++,
              child: Column(
                children: [
                  TextField(controller: controller, maxLines: 3),
                  TextButton(
                    focusNode: button,
                    onPressed: () {},
                    child: const Text('Other'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'abc');
      controller.value = controller.value.copyWith(
        composing: const TextRange(start: 0, end: 3),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(submits, 0);
      controller.clearComposing();
      for (final modifier in [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
      ]) {
        controller.value = const TextEditingValue(
          text: 'abc',
          selection: TextSelection(baseOffset: 1, extentOffset: 2),
        );
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(modifier);
        expect(controller.text, 'a\nc');
        expect(controller.selection.baseOffset, 2);
      }
      expect(submits, 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(submits, 1);
      // flutter_test has no Windows keyCode for numpad Enter.
      await tester.sendKeyEvent(
        LogicalKeyboardKey.numpadEnter,
        platform: 'linux',
      );
      expect(submits, 2);
      button.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(submits, 2);
    },
    variant: desktop,
  );

  testWidgets('mobile keyboard keeps its original behavior', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDesktopSubmit(
            onSubmit: () => fail('mobile Enter submitted'),
            child: const TextField(maxLines: 2),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(find.text('draft'), findsOneWidget);
  }, variant: TargetPlatformVariant.mobile());
}
