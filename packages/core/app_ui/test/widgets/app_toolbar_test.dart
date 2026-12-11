import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AppToolbar renders title, leading, and actions', (tester) async {
    var actionClicked = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppToolbar(
            leading: const Icon(Icons.menu),
            titleText: 'Terminal Session',
            actions: [
              AppToolbarGroup(
                showTrailingDivider: true,
                children: [
                  AppToolbarAction(
                    icon: Icons.refresh,
                    tooltip: 'Refresh',
                    onPressed: () => actionClicked = true,
                  ),
                  const AppToolbarAction(
                    icon: Icons.settings,
                    tooltip: 'Settings',
                  ),
                ],
              ),
              AppToolbarActions(
                children: [
                  AppToolbarAction(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () {},
                  ),
                ],
              ),
            ],
          ),
          body: const SizedBox(),
        ),
      ),
    );

    expect(find.text('Terminal Session'), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    expect(actionClicked, isTrue);
  });

  testWidgets(
    'AppToolbarAction renders 32x32 compact target on desktop platforms',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Scaffold(
            body: Center(
              child: AppToolbarAction(
                key: const ValueKey('desktop-action'),
                icon: Icons.folder,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      final actionFinder = find.byKey(const ValueKey('desktop-action'));
      expect(actionFinder, findsOneWidget);
      final size = tester.getSize(actionFinder);
      expect(size.width, equals(32.0));
      expect(size.height, equals(32.0));
    },
  );

  testWidgets(
    'AppToolbarAction renders >=44x44 touch target on mobile platforms',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            body: Center(
              child: AppToolbarAction(
                key: const ValueKey('mobile-action'),
                icon: Icons.folder,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      final actionFinder = find.byKey(const ValueKey('mobile-action'));
      expect(actionFinder, findsOneWidget);
      final size = tester.getSize(actionFinder);
      expect(size.width, greaterThanOrEqualTo(44.0));
      expect(size.height, greaterThanOrEqualTo(44.0));
    },
  );

  testWidgets(
    'AppToolbarAction.compact and touch constructors enforce target sizes',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: const Scaffold(
            body: Row(
              children: [
                AppToolbarAction.compact(
                  key: Key('compact-action'),
                  icon: Icons.compress,
                ),
                AppToolbarAction.touch(
                  key: Key('touch-action'),
                  icon: Icons.touch_app,
                ),
              ],
            ),
          ),
        ),
      );

      final compactSize = tester.getSize(
        find.byKey(const Key('compact-action')),
      );
      final touchSize = tester.getSize(find.byKey(const Key('touch-action')));

      expect(compactSize.height, equals(32.0));
      expect(touchSize.height, equals(44.0));
    },
  );

  testWidgets(
    'AppToolbarAction renders label, badge, isSelected, and isDestructive',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                AppToolbarAction(
                  icon: Icons.check,
                  label: 'Save',
                  isSelected: true,
                  badge: const Text('1'),
                  onPressed: () {},
                ),
                AppToolbarAction(
                  icon: Icons.delete,
                  isDestructive: true,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Save'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.byIcon(Icons.delete), findsOneWidget);
    },
  );

  testWidgets(
    'the switch trades the toolbar hairline for a face and one shadow',
    (tester) async {
      // 深色（尤其 OLED 纯黑）下 1px 描边是唯一的分层手段，直接去线会让工具栏
      // 融进页面：新体系改成抬底色 + 一层紧阴影，与页面底栏同一套画法（§15）。
      Widget host(AppUiStyle style) => MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: AppTheme.darkThemeFor(
          oledDark: true,
        ).copyWith(extensions: [AppUiStyleExtension(style)]),
        home: Scaffold(
          appBar: AppToolbar(
            key: const ValueKey('bar-under-test'),
            titleText: 'MCP',
          ),
        ),
      );

      Container barContainer() => tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(const ValueKey('bar-under-test')),
              matching: find.byType(Container),
            )
            .first,
      );

      await tester.pumpWidget(host(AppUiStyle.legacy));
      await tester.pumpAndSettle();
      final legacyDecoration = barContainer().decoration! as BoxDecoration;
      expect(
        legacyDecoration.border!.bottom.width,
        1,
        reason: '旧工具栏那条 1px 底线不许被动',
      );
      expect(legacyDecoration.boxShadow, isNull);
      final legacyHeight = tester
          .getSize(find.byKey(const ValueKey('bar-under-test')))
          .height;

      await tester.pumpWidget(host(AppUiStyle.redesigned));
      await tester.pumpAndSettle();
      final face = barContainer().decoration! as BoxDecoration;
      expect(face.border, isNull, reason: '少线：默认不画底线');
      expect(
        face.color,
        AppTheme.darkThemeFor(
          oledDark: true,
        ).colorScheme.surfaceContainerHighest,
        reason: '纯黑页面上必须抬一层底色，否则去线后分层消失',
      );
      final shell = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(const ValueKey('bar-under-test')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final shellDecoration = shell.decoration as BoxDecoration;
      expect(shellDecoration.boxShadow, hasLength(1), reason: '一层紧阴影画在表面之外');
      expect(
        tester.getSize(find.byKey(const ValueKey('bar-under-test'))).height,
        closeTo(legacyHeight, 0.01),
        reason: '换画法不许改变栏高',
      );
      expect(find.text('MCP'), findsOneWidget);
    },
  );
}
