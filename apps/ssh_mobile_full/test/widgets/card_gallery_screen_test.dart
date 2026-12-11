import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';
import 'package:ssh_mobile/services/app_settings.dart';
import 'package:ssh_mobile/widgets/card_gallery_screen.dart';

Widget _host(Widget child) =>
    MaterialApp(theme: AppTheme.lightThemeFor(), home: child);

void main() {
  testWidgets('card gallery renders every variant with fake data only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(const CardGalleryScreen(strings: AppStrings(AppLanguage.en))),
    );
    // 连接中的状态点会持续呼吸，pumpAndSettle 永不收敛：手动定帧。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 四种角色都在同一屏里出现。
    expect(find.byKey(const ValueKey('app-card-shell')), findsWidgets);
    expect(find.text('web-01'), findsWidgets);
    expect(find.text('build-01.demo.invalid'), findsOneWidget);
    expect(find.text('archive.demo.invalid'), findsOneWidget);

    // 演示数据不得混入真实主机：全部落在 RFC 2606 保留域内。
    final endpoints = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .where((text) => text.contains('.invalid') || text.contains('.cn'))
        .toList();
    expect(endpoints, isNotEmpty);
    expect(
      endpoints.any((text) => !text.endsWith('.invalid')),
      isFalse,
      reason: '预览页只允许 demo.invalid 一类保留域名',
    );
  });

  testWidgets('legacy section card still renders next to the new cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const CardGalleryScreen(strings: AppStrings(AppLanguage.zh))),
    );
    // 连接中的状态点会持续呼吸，pumpAndSettle 永不收敛：手动定帧。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 对照区在长页底部：先滚到可见，避免 offstage 误判。
    await tester.scrollUntilVisible(
      find.text('新卡片'),
      320,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Card), findsWidgets);
    expect(find.text('旧卡片（未改动）'), findsOneWidget);
    expect(find.text('新卡片'), findsOneWidget);
  });

  testWidgets('density control re-solves card metrics', (tester) async {
    await tester.pumpWidget(
      _host(const CardGalleryScreen(strings: AppStrings(AppLanguage.en))),
    );
    // 连接中的状态点会持续呼吸，pumpAndSettle 永不收敛：手动定帧。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final before = tester.getTopLeft(find.text('web-01').first);
    await tester.tap(find.text('Compact'));
    // 连接中的状态点会持续呼吸，pumpAndSettle 永不收敛：手动定帧。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final after = tester.getTopLeft(find.text('web-01').first);

    expect(after.dy, lessThan(before.dy), reason: '切到紧凑密度后卡片必须变矮，且字号不变');
  });
}
