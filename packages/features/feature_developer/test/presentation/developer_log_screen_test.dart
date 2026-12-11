import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:feature_developer/feature_developer.dart';
import '../support/developer_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('developer logs toolbar adapts to narrow large text', (
    WidgetTester tester,
  ) async {
    final settings = FakeDeveloperSettings();
    final logService = FakeDeveloperLogPort();
    addTearDown(settings.dispose);
    addTearDown(logService.dispose);
    final viewModel = DeveloperLogViewModel(
      logService: logService,
      settings: settings,
    );
    addTearDown(viewModel.dispose);

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider.value(value: viewModel)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(body: DeveloperLogPage()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('开发日志'), findsWidgets);
    expect(find.byType(FilterChip), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the interface switch takes the status rail off log rows', (
    WidgetTester tester,
  ) async {
    final settings = FakeDeveloperSettings();
    final logService = FakeDeveloperLogPort();
    addTearDown(settings.dispose);
    addTearDown(logService.dispose);
    final viewModel = DeveloperLogViewModel(
      logService: logService,
      settings: settings,
    );
    addTearDown(viewModel.dispose);
    logService.add(
      DeveloperLogEntry(
        id: 1,
        time: DateTime(2026, 8, 8),
        level: DeveloperLogLevel.warning,
        text: 'rail probe',
      ),
    );

    Widget host(ThemeData theme) => MultiProvider(
      providers: [ChangeNotifierProvider.value(value: viewModel)],
      child: MaterialApp(
        theme: theme,
        themeAnimationDuration: Duration.zero,
        home: const Scaffold(body: DeveloperLogPage()),
      ),
    );

    // 行左侧那条轨：旧界面用它标级别，新体系交给等级胶囊本身。
    bool rowInk(Widget widget, {required bool leftRail}) {
      if (widget is! Ink) return false;
      final decoration = widget.decoration;
      if (decoration is! BoxDecoration) return false;
      final border = decoration.border;
      if (border is! Border) return false;
      return leftRail ? border.left.width == 2 : border.bottom.width == 1;
    }

    Finder rails() =>
        find.byWidgetPredicate((widget) => rowInk(widget, leftRail: true));
    Finder rowDividers() =>
        find.byWidgetPredicate((widget) => rowInk(widget, leftRail: false));

    await tester.pumpWidget(host(AppTheme.lightThemeFor()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('rail probe'), findsOneWidget);
    expect(rails(), findsOneWidget, reason: '旧界面的 2px 状态轨不许被动过');
    expect(rowDividers(), findsOneWidget, reason: '密集表的行分隔两档都保留');

    await tester.pumpWidget(
      host(
        AppTheme.lightThemeFor().copyWith(
          extensions: const [AppUiStyleExtension(AppUiStyle.redesigned)],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(rails(), findsNothing, reason: '少线：级别由胶囊表达，行不画状态轨');
    expect(rowDividers(), findsOneWidget);
    expect(find.text('rail probe'), findsOneWidget, reason: '去线不许丢内容');
    expect(tester.takeException(), isNull);
  });
}
