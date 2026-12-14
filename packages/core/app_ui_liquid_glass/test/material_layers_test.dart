// Verifies material layering, contrast, and scroll geometry across themes.
import 'dart:ui' as ui;

import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Applies the skin to a stable palette shared by the widget fixtures.
ThemeData glassTheme() => LiquidGlassTheme.light(
  base: AppTheme.lightThemeFor(),
  palette: AppColorPalette.indigo,
);

/// Registers surface and accessibility regression cases.
void main() {
  test('card outline follows the continuous panel edge', () async {
    final spec = glassTheme().extension<LiquidGlassSpecExtension>()!.spec;
    const size = Size(100, 60);
    const radius = 20.0;
    final actualRecorder = ui.PictureRecorder();
    LiquidGlassSpecularPainter(
      spec: spec,
      borderRadius: BorderRadius.circular(radius),
      highlight: GlassHighlight.outline,
    ).paint(Canvas(actualRecorder), size);
    final expectedRecorder = ui.PictureRecorder();
    Canvas(expectedRecorder).drawPath(
      const AppContinuousBorder(
        radius: radius,
      ).getOuterPath((Offset.zero & size).deflate(0.5)),
      Paint()
        ..color = spec.hairline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final actual = await actualRecorder.endRecording().toImage(100, 60);
    final expected = await expectedRecorder.endRecording().toImage(100, 60);
    final actualBytes = await actual.toByteData();
    final expectedBytes = await expected.toByteData();
    expect(
      actualBytes!.buffer.asUint8List(),
      expectedBytes!.buffer.asUint8List(),
    );
    actual.dispose();
    expected.dispose();
  });
  testWidgets('a pinned sheet keeps layout and independent sampling', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTheme(),
        home: Builder(
          builder: (context) => appSurfaceStyleOf(context)!.overlaySurface(
            context,
            radius: 24,
            bottomAnchored: true,
            child: const Text('sheet'),
          )!,
        ),
      ),
    );
    final panel = tester.widget<LiquidGlassPanel>(
      find.byType(LiquidGlassPanel),
    );
    expect(panel.geometry.radius, 24);
    expect(panel.geometry.bottomAnchored, isTrue);
    expect(panel.finish.sampling, GlassSampling.independent);
  });
  // The skin can clamp the radius without losing caller-provided insets.
  testWidgets('overlay geometry preserves panel padding', (tester) async {
    const insets = EdgeInsets.all(11);
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTheme(),
        home: Builder(
          builder: (context) => appSurfaceStyleOf(context)!.surface(
            context,
            AppSurfaceRole.overlay,
            geometry: const AppSurfaceGeometry(padding: insets),
            child: const Text('inset'),
          )!,
        ),
      ),
    );
    expect(
      tester.widget<LiquidGlassPanel>(find.byType(LiquidGlassPanel)).padding,
      insets,
    );
  });
  scrollTests();
  test(
    'body and chrome keep 4.5:1 text contrast over light and dark content',
    () {
      for (final palette in AppColorPalette.values) {
        for (final theme in [
          LiquidGlassTheme.light(
            base: AppTheme.lightThemeFor(palette: palette),
            palette: palette,
          ),
          for (final oled in [false, true])
            LiquidGlassTheme.dark(
              base: AppTheme.darkThemeFor(palette: palette, oledDark: oled),
              palette: palette,
              oledDark: oled,
            ),
        ]) {
          final spec = theme.extension<LiquidGlassSpecExtension>()!.spec;
          final fg = theme.colorScheme.onSurface.computeLuminance();
          for (final bg in [
            theme.colorScheme.surface,
            Color.alphaBlend(spec.cardTint, spec.wallpaperBase),
            for (final back in [Colors.white, Colors.black]) ...[
              Color.alphaBlend(spec.sheetTint, back),
              Color.alphaBlend(spec.chromeTint, back),
            ],
          ]) {
            final l = bg.computeLuminance();
            final ratio = fg > l
                ? (fg + .05) / (l + .05)
                : (l + .05) / (fg + .05);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason: '$palette ${theme.brightness} $bg',
            );
          }
        }
      }
    },
  );

  testWidgets('embedded workspace leaves the route background visible', (
    tester,
  ) async {
    final theme = glassTheme();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const AppPageSurface(
          child: AppWorkspaceScaffold(
            body: AppPageSurface(child: Text('workspace')),
          ),
        ),
      ),
    );
    expect(
      tester
          .widgetList<Material>(find.byType(Material))
          .where((w) => w.color == theme.scaffoldBackgroundColor),
      isEmpty,
    );
  });

  testWidgets('a list of cards does not add filters behind an overlay', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTheme(),
        home: LiquidGlassBackdrop(
          enabled: true,
          child: Builder(
            builder: (context) {
              final style = appSurfaceStyleOf(context)!;
              return Stack(
                children: [
                  ListView.builder(
                    itemCount: 50,
                    itemBuilder: (_, i) => AppSectionCard(
                      title: 'Section $i',
                      child: const Text('row'),
                    ),
                  ),
                  style.surface(
                    context,
                    AppSurfaceRole.menu,
                    child: const Text('menu'),
                  )!,
                  style.surface(
                    context,
                    AppSurfaceRole.content,
                    child: const Text('plain'),
                  )!,
                ],
              );
            },
          ),
        ),
      ),
    );
    expect(find.byType(AppSectionCard), findsWidgets);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(
      tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.text('plain'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!
          .a,
      1,
    );
  });
  test('content tones preserve opaque Material hierarchy', () {
    final colors = glassTheme().colorScheme;
    expect(colors.surface.a, 1);
    expect(colors.surfaceContainerLow, isNot(colors.surfaceContainerHigh));
    expect(colors.surfaceContainerHigh, isNot(colors.surfaceContainerHighest));
  });

  testWidgets('nested pages share one veil and a pushed route owns its own', (
    tester,
  ) async {
    final theme = glassTheme();
    final veil = theme.extension<LiquidGlassSpecExtension>()!.spec.pageVeil;
    const page = AppPageSurface(child: AppPageSurface(child: Text('inside')));
    await tester.pumpWidget(MaterialApp(theme: theme, home: page));
    final surfaces = find.byWidgetPredicate(
      (w) => w is Material && w.color == veil,
    );
    expect(surfaces, findsOneWidget);
    Navigator.of(
      tester.element(find.text('inside')),
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    await tester.pumpAndSettle();
    expect(surfaces, findsOneWidget);
  });

  testWidgets(
    'disabled subtree restores opaque surfaces and default controls',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: glassTheme(),
          home: const LiquidGlassScope(enabled: false, child: Text('native')),
        ),
      );
      final context = tester.element(find.text('native'));
      expect(Theme.of(context).scaffoldBackgroundColor.a, 1);
      expect(appSurfaceStyleOf(context), isNull);
    },
  );

  testWidgets('high contrast has solid surfaces and no sampling', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTheme(),
        home: const MediaQuery(
          data: MediaQueryData(highContrast: true),
          child: LiquidGlassBackdrop(
            enabled: true,
            child: AppPageSurface(
              child: LiquidGlassPanel(child: Text('contrast')),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    final context = tester.element(find.text('contrast'));
    expect(Theme.of(context).scaffoldBackgroundColor.a, 1);
  });
}

/// Checks the first row before and after a drag under the app bar.
void scrollTests() {
  testWidgets('scrollable chrome protects first row and permits underlap', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: glassTheme(),
        home: AppScrollScaffold(
          appBar: const AppPageAppBar(title: Text('Title')),
          bodyBuilder: (context, top) => ListView(
            padding: EdgeInsets.only(top: top),
            children: const [Text('First'), SizedBox(height: 1300)],
          ),
        ),
      ),
    );
    final bottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(tester.getTopLeft(find.text('First')).dy, bottom);
    expect(tester.getTopLeft(find.byType(ListView)).dy, 0);
    await tester.drag(find.byType(ListView), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('First')).dy, lessThan(bottom));
  });
}
