import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';

class _ChromeRecordingStyle extends AppSurfaceStyle {
  _ChromeRecordingStyle({this.passthrough = false});

  final bool passthrough;
  final List<String> calls = <String>[];

  @override
  Widget? appBarBackground(BuildContext context) {
    calls.add('appBarBackground');
    if (passthrough) return null;
    return const SizedBox.expand(key: Key('skin-appbar-bg'));
  }

  @override
  Widget? floatingActionSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    calls.add('floatingAction:$radius');
    if (passthrough) return null;
    return DecoratedBox(
      key: const Key('skin-fab'),
      decoration: const BoxDecoration(color: Color(0x11000000)),
      child: child,
    );
  }

  @override
  Widget? composerSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    calls.add('composer:$radius');
    if (passthrough) return null;
    return DecoratedBox(
      key: const Key('skin-composer'),
      decoration: const BoxDecoration(color: Color(0x11000000)),
      child: child,
    );
  }

  @override
  Widget? drawerSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    calls.add('drawer:$radius');
    if (passthrough) return null;
    return DecoratedBox(
      key: const Key('skin-drawer'),
      decoration: const BoxDecoration(color: Color(0x11000000)),
      child: child,
    );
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

void main() {
  group('AppPageAppBar', () {
    testWidgets('renders standard AppBar when no surface style is registered', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(null),
          home: const Scaffold(
            appBar: AppPageAppBar(
              title: Text('Servers'),
              actions: [Icon(Icons.add)],
            ),
          ),
        ),
      );

      expect(find.text('Servers'), findsOneWidget);
      expect(find.byKey(const Key('skin-appbar-bg')), findsNothing);
    });

    testWidgets('injects appBarBackground and stacks custom flexibleSpace', (
      tester,
    ) async {
      final style = _ChromeRecordingStyle();
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: const Scaffold(
            appBar: AppPageAppBar(
              title: Text('Servers'),
              flexibleSpace: Align(
                alignment: Alignment.bottomRight,
                child: Text('overlay'),
              ),
            ),
          ),
        ),
      );

      expect(style.calls, contains('appBarBackground'));
      expect(find.byKey(const Key('skin-appbar-bg')), findsOneWidget);
      expect(find.text('overlay'), findsOneWidget);
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.backgroundColor, Colors.transparent);
      expect(appBar.elevation, 0);
    });
  });

  group('AppFloatingActionButton', () {
    testWidgets('falls back to Material FloatingActionButton without skin', (
      tester,
    ) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(null),
          home: Scaffold(
            floatingActionButton: AppFloatingActionButton(
              onPressed: () => tapped++,
              tooltip: 'Add',
              icon: const Icon(Icons.add),
            ),
          ),
        ),
      );

      expect(find.byType(FloatingActionButton), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton));
      expect(tapped, 1);
    });

    testWidgets('falls back to extended FloatingActionButton with label', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(null),
          home: Scaffold(
            floatingActionButton: AppFloatingActionButton(
              onPressed: () {},
              icon: const Icon(Icons.add),
              label: const Text('New'),
            ),
          ),
        ),
      );

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('delegates surface to skin with >=56dp target and tooltip', (
      tester,
    ) async {
      final style = _ChromeRecordingStyle();
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: Scaffold(
            floatingActionButton: AppFloatingActionButton(
              onPressed: () => tapped++,
              tooltip: 'Add server',
              icon: const Icon(Icons.add),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('skin-fab')), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      final size = tester.getSize(find.byKey(const Key('skin-fab')));
      expect(size.width, greaterThanOrEqualTo(56));
      expect(size.height, greaterThanOrEqualTo(56));
      await tester.tap(find.byKey(const Key('skin-fab')));
      expect(tapped, 1);
    });

    testWidgets('delegates extended FAB surface to skin with label', (
      tester,
    ) async {
      final style = _ChromeRecordingStyle();
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: Scaffold(
            floatingActionButton: AppFloatingActionButton(
              onPressed: () {},
              icon: const Icon(Icons.add),
              label: const Text('Create'),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('skin-fab')), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
    });
  });

  group('AppComposerContainer', () {
    testWidgets('uses bordered bar when skin is absent or returns null', (
      tester,
    ) async {
      final passthrough = _ChromeRecordingStyle(passthrough: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(passthrough),
          home: const Scaffold(
            bottomNavigationBar: AppComposerContainer(child: Text('input')),
          ),
        ),
      );

      expect(passthrough.calls, contains('composer:16.0'));
      expect(find.byKey(const Key('skin-composer')), findsNothing);
      expect(find.text('input'), findsOneWidget);
    });

    testWidgets('delegates to composerSurface when skin is active', (
      tester,
    ) async {
      final style = _ChromeRecordingStyle();
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: const Scaffold(
            bottomNavigationBar: AppComposerContainer(child: Text('input')),
          ),
        ),
      );

      expect(find.byKey(const Key('skin-composer')), findsOneWidget);
      expect(find.text('input'), findsOneWidget);
    });
  });

  group('AppDrawerContainer', () {
    testWidgets('uses standard Drawer without skin', (tester) async {
      final scaffoldKey = GlobalKey<ScaffoldState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(null),
          home: Scaffold(
            key: scaffoldKey,
            drawer: const AppDrawerContainer(child: Text('settings')),
            body: const SizedBox.shrink(),
          ),
        ),
      );
      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();

      expect(find.byType(Drawer), findsOneWidget);
      expect(find.byKey(const Key('skin-drawer')), findsNothing);
      expect(find.text('settings'), findsOneWidget);
    });

    testWidgets('delegates drawer surface to skin', (tester) async {
      final style = _ChromeRecordingStyle();
      final scaffoldKey = GlobalKey<ScaffoldState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: _themeWith(style),
          home: Scaffold(
            key: scaffoldKey,
            drawer: const AppDrawerContainer(
              width: 320,
              child: Text('settings'),
            ),
            body: const SizedBox.shrink(),
          ),
        ),
      );
      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('skin-drawer')), findsOneWidget);
      final drawer = tester.widget<Drawer>(find.byType(Drawer));
      expect(drawer.backgroundColor, Colors.transparent);
      expect(drawer.elevation, 0);
      expect(drawer.width, 320);
    });
  });
}
