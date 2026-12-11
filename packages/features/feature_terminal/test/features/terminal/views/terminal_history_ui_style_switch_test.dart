// 界面体系开关在「终端历史」屏上的落点。这张屏用裸 `Card` 承载列表：新体系显式传
// 连续曲率 + 透明表面染色 + 抬底色；旧分支必须**全部传 null**，把绘制交回主题，
// 这样开关关闭时渲染与引入新体系之前逐像素一致。
import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:feature_terminal/feature_terminal.dart';

import '../../../fakes/terminal_test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final records = <TerminalHistoryRecord>[
    TerminalHistoryRecord(
      sessionId: 'session-connected',
      connectionId: 'connection-session-connected',
      connectionName: 'gateway.example.com',
      displayName: 'Production shell',
      state: 'connected',
      tmuxSessionName: 'ops',
      errorMessage: null,
      createdAt: DateTime(2026, 7, 13, 8, 30),
      updatedAt: DateTime(2026, 7, 13, 9, 45),
    ),
  ];

  late TerminalHistoryViewModel viewModel;
  late FakeTerminalSettings settings;
  late Completer<List<TerminalHistoryRecord>> loadGate;

  setUp(() {
    // 与既有历史屏测试同一节奏：第一次加载用 gate 挡住，让骨架屏先出现，
    // 再放行数据 —— 骨架微光是无限动画，只有数据到位后 pumpAndSettle 才会收敛。
    loadGate = Completer<List<TerminalHistoryRecord>>();
    viewModel = TerminalHistoryViewModel.forTesting(
      loadRecords: () => loadGate.future,
      removeRecord: (_) async {},
    );
    settings = FakeTerminalSettings(language: 'en');
  });

  tearDown(() {
    viewModel.dispose();
    settings.dispose();
  });

  Widget host(AppUiStyle style) => MultiProvider(
    providers: [
      ListenableProvider<TerminalSettingsPort>.value(value: settings),
      Provider<TerminalLoggerPort>.value(value: FakeTerminalLogger()),
    ],
    child: MaterialApp(
      themeAnimationDuration: Duration.zero,
      theme: AppTheme.lightThemeFor().copyWith(
        extensions: [AppUiStyleExtension(style)],
      ),
      home: TerminalHistoryScreen(viewModel: viewModel),
    ),
  );

  // 先泵出加载态，放行数据，再用有界泵帧推进（骨架微光是无限动画，
  // pumpAndSettle 在这张屏上不收敛）。
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    if (!loadGate.isCompleted) {
      loadGate.complete(List.unmodifiable(records));
    }
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  testWidgets('the switch off keeps the history card on default painting', (
    tester,
  ) async {
    await tester.pumpWidget(host(AppUiStyle.legacy));
    await settle(tester);

    final cards = tester.widgetList<Card>(find.byType(Card)).toList();
    expect(cards, isNotEmpty, reason: '这张屏的列表由 Card 承载');
    for (final card in cards) {
      expect(card.shape, isNull, reason: '开关关闭时不得自己传形状，必须交回主题的既有绘制');
      expect(card.surfaceTintColor, isNull, reason: '开关关闭时不得自己传表面染色');
      expect(card.elevation, isNull);
      expect(card.color, isNull);
    }

    // 行体在折叠区外不会被构建，所以锚点只锁「数据已到屏」的概览标题，不锁条数。
    expect(
      find.textContaining('recent session'),
      findsWidgets,
      reason: '翻面不许丢内容',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the switch on moves the history card onto the new container', (
    tester,
  ) async {
    await tester.pumpWidget(host(AppUiStyle.redesigned));
    await settle(tester);

    final cards = tester.widgetList<Card>(find.byType(Card)).toList();
    expect(
      cards.where((card) => card.shape is AppContinuousBorder),
      isNotEmpty,
      reason: '列表容器要用全站一档连续曲率',
    );
    expect(
      cards.every((card) => card.surfaceTintColor == Colors.transparent),
      isTrue,
      reason: 'M3 的 elevation 会用 primary 染色，黑白灰基调下必须关掉',
    );
    expect(
      cards.every((card) => card.color != null),
      isTrue,
      reason: '面底色显式给出，不靠主题默认值',
    );
    // 行体在折叠区外不会被构建，所以锚点只锁「数据已到屏」的概览标题，不锁条数。
    expect(
      find.textContaining('recent session'),
      findsWidgets,
      reason: '翻面不许丢内容',
    );
    expect(tester.takeException(), isNull);
  });
}
