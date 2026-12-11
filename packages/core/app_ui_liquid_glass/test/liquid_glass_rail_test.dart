import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';

ThemeData _glassTheme({Brightness brightness = Brightness.light}) {
  final base = brightness == Brightness.dark
      ? AppTheme.darkThemeFor(palette: AppColorPalette.monochrome)
      : AppTheme.lightThemeFor(palette: AppColorPalette.monochrome);
  return brightness == Brightness.dark
      ? LiquidGlassTheme.dark(base: base, palette: AppColorPalette.monochrome)
      : LiquidGlassTheme.light(base: base, palette: AppColorPalette.monochrome);
}

void main() {
  group('LiquidGlassRail', () {
    testWidgets('wraps child in LiquidGlassPanel when glass theme is active', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glassTheme(),
          builder: (context, child) =>
              LiquidGlassBackdrop(enabled: true, child: child!),
          home: const Scaffold(
            body: Row(
              children: [
                LiquidGlassRail(child: SizedBox(width: 64, height: 320)),
                Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(LiquidGlassPanel), findsOneWidget);
      final panel = tester.widget<LiquidGlassPanel>(
        find.byType(LiquidGlassPanel),
      );
      expect(panel.blur, isTrue);
      expect(panel.refraction, isTrue);
    });

    testWidgets('returns child unchanged when glass scope is disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glassTheme(),
          home: const LiquidGlassScope(
            enabled: false,
            child: Scaffold(body: LiquidGlassRail(child: Text('plain-rail'))),
          ),
        ),
      );

      expect(find.byType(LiquidGlassPanel), findsNothing);
      expect(find.text('plain-rail'), findsOneWidget);
    });
  });

  group('LiquidGlassSurfaceStyle extended chrome seams', () {
    testWidgets(
      'provides glass surfaces for appBar, fab, composer, drawer, and bar',
      (tester) async {
        final scaffoldKey = GlobalKey<ScaffoldState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: _glassTheme(brightness: Brightness.dark),
            builder: (context, child) =>
                LiquidGlassBackdrop(enabled: true, child: child!),
            home: Scaffold(
              key: scaffoldKey,
              appBar: const AppPageAppBar(title: Text('Glass')),
              drawer: const AppDrawerContainer(child: Text('DrawerBody')),
              body: const Column(
                children: [
                  AppToolbar(titleText: 'Bar', height: 44),
                  Expanded(child: SizedBox.shrink()),
                ],
              ),
              floatingActionButton: AppFloatingActionButton(
                onPressed: () {},
                tooltip: 'Add',
                icon: const Icon(Icons.add),
              ),
              bottomNavigationBar: const AppComposerContainer(
                child: Text('Composer'),
              ),
            ),
          ),
        );

        // AppBar + Toolbar + FAB + Composer all mount LiquidGlassPanel.
        expect(find.byType(LiquidGlassPanel), findsNWidgets(4));
        expect(find.byType(ClipPath), findsWidgets);

        scaffoldKey.currentState!.openDrawer();
        await tester.pumpAndSettle();

        expect(find.text('DrawerBody'), findsOneWidget);
        expect(find.byType(LiquidGlassPanel), findsNWidgets(5));
      },
    );

    testWidgets('returns null for all chrome seams when scope is disabled', (
      tester,
    ) async {
      final style = const LiquidGlassSurfaceStyle();
      late BuildContext captured;

      await tester.pumpWidget(
        MaterialApp(
          theme: _glassTheme(),
          home: LiquidGlassScope(
            enabled: false,
            child: Builder(
              builder: (context) {
                captured = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(style.appBarBackground(captured), isNull);
      expect(
        style.floatingActionSurface(
          captured,
          radius: 12,
          child: const SizedBox.shrink(),
        ),
        isNull,
      );
      expect(
        style.composerSurface(
          captured,
          radius: 16,
          child: const SizedBox.shrink(),
        ),
        isNull,
      );
      expect(
        style.drawerSurface(
          captured,
          radius: 12,
          child: const SizedBox.shrink(),
        ),
        isNull,
      );
    });

    testWidgets(
      'non-blur card panels support IntrinsicHeight without LayoutBuilder',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: _glassTheme(),
            builder: (context, child) =>
                LiquidGlassBackdrop(enabled: true, child: child!),
            home: const Scaffold(
              body: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: AppSectionCard(title: 'Left', child: Text('a')),
                    ),
                    Expanded(
                      child: AppSectionCard(title: 'Right', child: Text('b')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Left'), findsOneWidget);
        expect(find.text('Right'), findsOneWidget);
      },
    );
  });
}
