import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';

/// 记录被调用接缝的测试皮肤；[passthrough] 时全部返回 null 以验证默认回落。
class _RecordingSurfaceStyle extends AppSurfaceStyle {
  _RecordingSurfaceStyle({this.passthrough = false});

  final bool passthrough;
  final List<String> calls = <String>[];

  Widget _marker(String label, Widget child) {
    return DecoratedBox(
      key: Key('skin-$label'),
      decoration: const BoxDecoration(color: Color(0x01010101)),
      child: child,
    );
  }

  @override
  Widget? pageSurface(BuildContext context, Widget child) {
    calls.add('page');
    return passthrough ? null : _marker('page', child);
  }

  @override
  Widget? cardSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    calls.add('card');
    return passthrough ? null : _marker('card', child);
  }

  @override
  Widget? barSurface(
    BuildContext context, {
    required double height,
    required EdgeInsetsGeometry padding,
    required Widget child,
  }) {
    calls.add('bar');
    return passthrough ? null : _marker('bar', child);
  }

  @override
  Widget? overlaySurface(
    BuildContext context, {
    required double radius,
    required Widget child,
    bool bottomAnchored = false,
  }) {
    calls.add('overlay');
    return passthrough ? null : _marker('overlay', child);
  }
}

ThemeData _themeWith(AppSurfaceStyle? style) {
  final base = AppTheme.lightThemeFor();
  if (style == null) return base;
  return base.copyWith(
    extensions: [
      ...base.extensions.values.where(
        (existing) => existing is! AppSurfaceStyleExtension,
      ),
      AppSurfaceStyleExtension(style: style),
    ],
  );
}

Widget _app(Widget child, {AppSurfaceStyle? style}) => MaterialApp(
  theme: _themeWith(style),
  home: Scaffold(body: child),
);

class _RoleStyle extends AppSurfaceStyle {
  final roles = <AppSurfaceRole>[];

  /// 记录共享组件请求的材质角色，保持子节点尺寸不变。
  @override
  Widget? surface(
    BuildContext context,
    AppSurfaceRole role, {
    required Widget child,
    AppSurfaceGeometry geometry = const AppSurfaceGeometry(),
  }) {
    roles.add(role);
    return child;
  }
}

void main() {
  testWidgets('system back cancels just the connection progress route', (
    tester,
  ) async {
    final gate = Completer<String?>();
    var cancels = 0;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Home'))),
    );
    final context = tester.element(find.text('Home'));
    final result = runConnectionProgress(
      context,
      title: 'Open',
      message: 'Wait',
      attempt: (
        open: () => gate.future,
        cancel: () {
          cancels++;
          gate.complete(null);
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(cancels, 1);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Wait'), findsNothing);
  });

  testWidgets(
    'connection progress uses overlay paint and keeps the pop guard',
    (tester) async {
      final style = _RecordingSurfaceStyle();
      await tester.pumpWidget(
        _app(
          const ConnectionProgressDialog(title: 'Working', message: 'Wait'),
          style: style,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('skin-overlay')), findsOneWidget);
      expect(find.text('Wait'), findsOneWidget);
      expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
    },
  );

  testWidgets('legacy entry points preserve roles and toolbar geometry', (
    tester,
  ) async {
    final style = _RoleStyle();
    const child = Text('item');
    await tester.pumpWidget(_app(child, style: style));
    final context = tester.element(find.text('item'));
    style.pageSurface(context, child);
    style.cardSurface(context, radius: 8, child: child);
    style.appBarBackground(context);
    final bar =
        style.barSurface(
              context,
              height: 48,
              padding: const EdgeInsets.all(4),
              child: child,
            )
            as SizedBox;
    expect(bar.height, 48);
    expect((bar.child! as Padding).padding, const EdgeInsets.all(4));
    style.composerSurface(context, radius: 8, child: child);
    style.floatingActionSurface(context, radius: 8, child: child);
    style.overlaySurface(context, radius: 8, child: child);
    style.drawerSurface(context, radius: 8, child: child);
    expect(style.roles, [
      AppSurfaceRole.page,
      AppSurfaceRole.section,
      AppSurfaceRole.navigation,
      AppSurfaceRole.toolbar,
      AppSurfaceRole.composer,
      AppSurfaceRole.floating,
      AppSurfaceRole.overlay,
      AppSurfaceRole.drawer,
    ]);
  });
  group('default rendering without a surface style', () {
    testWidgets('page surface still paints a canvas Material', (tester) async {
      await tester.pumpWidget(
        _app(const AppPageSurface(child: Center(child: Text('workspace')))),
      );

      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AppPageSurface),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.type, MaterialType.canvas);
      expect(material.color, AppTheme.lightThemeFor().scaffoldBackgroundColor);
    });

    testWidgets('section card still paints a bordered Card', (tester) async {
      await tester.pumpWidget(
        _app(const AppSectionCard(title: 'Group', child: Text('row'))),
      );

      expect(find.byType(Card), findsOneWidget);
      expect(find.text('row'), findsOneWidget);
    });

    testWidgets('contained empty state keeps its own container', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 360,
            height: 420,
            child: const AppEmptyState(
              icon: Icons.terminal_rounded,
              title: 'No servers',
              message: 'Add one.',
              contained: true,
            ),
          ),
        ),
      );

      expect(find.text('No servers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('toolbar keeps its 44dp bar height', (tester) async {
      await tester.pumpWidget(
        _app(
          const SizedBox(
            width: 420,
            child: AppToolbar(titleText: 'SFTP', height: 44),
          ),
        ),
      );

      expect(find.text('SFTP'), findsOneWidget);
      expect(
        tester.getSize(find.byType(AppToolbar)).height,
        moreOrLessEquals(44, epsilon: 0.01),
      );
    });
  });

  group('registered surface style', () {
    testWidgets('components hand their base painting to the skin', (
      tester,
    ) async {
      final style = _RecordingSurfaceStyle();

      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              AppToolbar(titleText: 'SFTP', height: 44),
              Expanded(
                child: AppPageSurface(
                  child: AppSectionCard(title: 'Group', child: Text('row')),
                ),
              ),
            ],
          ),
          style: style,
        ),
      );

      expect(style.calls, containsAll(<String>['bar', 'page', 'card']));
      expect(find.byKey(const Key('skin-card')), findsOneWidget);
      // 皮肤接管后不再叠加默认 Card 底板。
      expect(find.byType(Card), findsNothing);
      expect(find.text('row'), findsOneWidget);
    });

    testWidgets('dialog overlay uses the style and keeps content', (
      tester,
    ) async {
      final style = _RecordingSurfaceStyle();

      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (_) =>
                      const AppDialog(title: 'Confirm', child: Text('body')),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(style.calls, contains('overlay'));
      expect(find.text('body'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a style returning null falls back to default painting', (
      tester,
    ) async {
      final style = _RecordingSurfaceStyle(passthrough: true);

      await tester.pumpWidget(
        _app(
          const AppPageSurface(
            child: AppSectionCard(title: 'Group', child: Text('row')),
          ),
          style: style,
        ),
      );

      expect(style.calls, containsAll(<String>['page', 'card']));
      expect(find.byType(Card), findsOneWidget);
      expect(find.byKey(const Key('skin-card')), findsNothing);
    });

    testWidgets('empty state contained variant uses the card surface', (
      tester,
    ) async {
      final style = _RecordingSurfaceStyle();

      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 360,
            height: 420,
            child: const AppEmptyState(
              icon: Icons.terminal_rounded,
              title: 'No servers',
              message: 'Add one.',
              contained: true,
            ),
          ),
          style: style,
        ),
      );

      expect(style.calls, contains('card'));
      expect(find.byKey(const Key('skin-card')), findsOneWidget);
    });
  });

  group('AppSurfaceStyleExtension', () {
    testWidgets('lerp swaps wholesale instead of interpolating behaviour', (
      tester,
    ) async {
      final first = AppSurfaceStyleExtension(style: _RecordingSurfaceStyle());
      final second = AppSurfaceStyleExtension(
        style: _RecordingSurfaceStyle(passthrough: true),
      );

      expect(first.lerp(second, 0.01), same(second));
      expect(first.lerp(second, 0.99), same(second));
      expect(first.lerp(null, 0.5), same(first));
      expect(first.copyWith(), first);
    });

    testWidgets('appSurfaceStyleOf is null without a registered skin', (
      tester,
    ) async {
      AppSurfaceStyle? resolved;

      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(null),
          home: Builder(
            builder: (context) {
              resolved = appSurfaceStyleOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved, isNull);
    });

    testWidgets('appSurfaceStyleOf resolves the registered skin', (
      tester,
    ) async {
      final style = _RecordingSurfaceStyle();
      AppSurfaceStyle? resolved;

      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: Builder(
            builder: (context) {
              resolved = appSurfaceStyleOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved, same(style));
    });
  });
}
