import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:feature_terminal/feature_terminal.dart';

import '../../../fakes/terminal_test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTerminalSettings settings;

  setUp(() {
    settings = FakeTerminalSettings(language: 'en');
  });

  tearDown(() => settings.dispose());

  Widget buildSubject() {
    return ListenableProvider<TerminalSettingsPort>.value(
      value: settings,
      child: const MaterialApp(home: TerminalSettingsScreen()),
    );
  }

  testWidgets('renders the theme selector and the font field', (tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('changing the terminal theme persists to AppSettings', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monokai').last);
    await tester.pumpAndSettle();

    expect(settings.terminalThemeId, 'monokai');
  });

  testWidgets('typing a custom font family persists after the debounce', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'JetBrains Mono');
    // The onChanged handler debounces persistence by 400 ms.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(settings.terminalFontFamily, 'JetBrains Mono');
  });

  // 界面体系开关在「终端设置」上的落点：2 处 AppSectionCard 靠共享构件内部翻面，
  // 调用点不改；开关关闭时旧绘制必须原样。
  testWidgets('the interface switch flips the terminal settings sections', (
    tester,
  ) async {
    Widget host(AppUiStyle style) =>
        ListenableProvider<TerminalSettingsPort>.value(
          value: settings,
          child: MaterialApp(
            themeAnimationDuration: Duration.zero,
            theme: AppTheme.lightThemeFor().copyWith(
              extensions: [AppUiStyleExtension(style)],
            ),
            home: const TerminalSettingsScreen(),
          ),
        );

    await tester.pumpWidget(host(AppUiStyle.legacy));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsNothing,
      reason: '终端设置：开关关闭时不得出现新体系容器',
    );
    expect(find.byType(Card), findsWidgets, reason: '终端设置：开关关闭时必须还是旧卡片绘制');

    await tester.pumpWidget(host(AppUiStyle.redesigned));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsWidgets,
      reason: '终端设置：分区应落到统一内容面，且不改调用点',
    );
    expect(find.byType(Card), findsNothing, reason: '终端设置：翻面之后不该有旧卡片残留');
    // 翻面不许丢控件：主题选择器与字体输入框仍在原位。
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
