import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skeletonizer/skeletonizer.dart';

void main() {
  group('AppSkeletonizer', () {
    testWidgets('renders child content when enabled is false', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppSkeletonizer(
              enabled: false,
              semanticsLabel: 'Loading servers...',
              child: Text('Real Server Content'),
            ),
          ),
        ),
      );

      expect(find.text('Real Server Content'), findsOneWidget);
      final semantics = tester.getSemantics(find.byType(AppSkeletonizer));
      expect(semantics.label, isNot(contains('Loading servers...')));
    });

    testWidgets('uses shimmer effect when animations are enabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppSkeletonizer(
              enabled: true,
              semanticsLabel: 'Loading servers...',
              child: Text('Server Content'),
            ),
          ),
        ),
      );

      final skeletonizer = tester.widget<Skeletonizer>(
        find.byWidgetPredicate((widget) => widget is Skeletonizer),
      );
      expect(skeletonizer.effect, isA<ShimmerEffect>());
      expect(skeletonizer.enableSwitchAnimation, isTrue);
    });

    testWidgets(
      'exposes semantics label and blocks click when enabled is true',
      (tester) async {
        var clicked = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppSkeletonizer(
                enabled: true,
                semanticsLabel: 'Loading servers...',
                child: ElevatedButton(
                  onPressed: () => clicked = true,
                  child: const Text('Server Button'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
        expect(clicked, isFalse);

        final semantics = tester.getSemantics(find.byType(AppSkeletonizer));
        expect(semantics.label, contains('Loading servers...'));
      },
    );

    testWidgets('supports zone mode with Bone widgets', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppSkeletonizer.zone(
              enabled: true,
              semanticsLabel: 'Loading custom bone...',
              child: Column(
                children: [Bone(width: 100, height: 20), Bone.circle(size: 40)],
              ),
            ),
          ),
        ),
      );

      expect(
        find.byWidgetPredicate((widget) => widget is Bone),
        findsNWidgets(2),
      );
      final semantics = tester.getSemantics(find.byType(AppSkeletonizer));
      expect(semantics.label, contains('Loading custom bone...'));
    });

    testWidgets('respects disableAnimations for reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const Scaffold(
              body: AppSkeletonizer(
                enabled: true,
                semanticsLabel: 'Loading with reduced motion...',
                child: Text('Test Content'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(AppSkeletonizer), findsOneWidget);
      final skeletonizer = tester.widget<Skeletonizer>(
        find.byWidgetPredicate((w) => w is Skeletonizer),
      );
      expect(skeletonizer.effect, isA<SolidColorEffect>());
      expect(skeletonizer.enableSwitchAnimation, isFalse);
    });
  });

  group('AppTerminalSkeleton', () {
    testWidgets('renders on dark background without overflowing', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppTerminalSkeleton(backgroundColor: Color(0xFF000000)),
          ),
        ),
      );

      expect(find.byType(AppTerminalSkeleton), findsOneWidget);
      expect(
        find.byWidgetPredicate((widget) => widget is Bone),
        findsNWidgets(4),
      );
      final skeletonizer = tester.widget<Skeletonizer>(
        find.byWidgetPredicate((widget) => widget is Skeletonizer),
      );
      expect(skeletonizer.effect, isA<ShimmerEffect>());
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders on light background without overflowing', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppTerminalSkeleton(backgroundColor: Color(0xFFF8FAFC)),
          ),
        ),
      );

      expect(find.byType(AppTerminalSkeleton), findsOneWidget);
      expect(
        find.byWidgetPredicate((widget) => widget is Bone),
        findsNWidgets(4),
      );
      expect(tester.takeException(), isNull);
    });
  });

  // 界面体系开关在骨架微光上的落点。旧态用 primary 染色 + 写死的 surface 常量，
  // 那是 §15 禁止的两种写法：色相漏进黑白灰基调，而常量总会撞上同色的一面
  // （深色下新体系的卡片面正是 surfaceContainerHighest）。
  testWidgets(
    'the switch makes the shimmer ink-based so it survives any face',
    (tester) async {
      Future<({Color base, Color highlight})> shimmerOf(
        AppUiStyle style,
        Brightness brightness,
      ) async {
        final themed =
            (brightness == Brightness.light
                    ? AppTheme.lightThemeFor()
                    : AppTheme.darkThemeFor())
                .copyWith(extensions: [AppUiStyleExtension(style)]);
        await tester.pumpWidget(
          MaterialApp(
            themeAnimationDuration: Duration.zero,
            theme: themed,
            home: const Scaffold(
              body: AppSkeletonizer(
                enabled: true,
                semanticsLabel: 'Loading servers...',
                child: Text('Server Content'),
              ),
            ),
          ),
        );
        await tester.pump();
        final effect =
            tester
                    .widget<Skeletonizer>(
                      find.byWidgetPredicate(
                        (widget) => widget is Skeletonizer,
                      ),
                    )
                    .effect
                as ShimmerEffect;
        // 具体子类是私有的，公开只有 colors —— 它的配方就是 [base, highlight, base]。
        expect(effect.colors, hasLength(3));
        expect(effect.colors.first, effect.colors.last);
        return (base: effect.colors.first, highlight: effect.colors[1]);
      }

      double spreadOf(Color color) {
        final channels = [color.r, color.g, color.b];
        return channels.reduce((a, b) => a > b ? a : b) -
            channels.reduce((a, b) => a < b ? a : b);
      }

      for (final brightness in Brightness.values) {
        final isDark = brightness == Brightness.dark;
        final scheme =
            (isDark ? AppTheme.darkThemeFor() : AppTheme.lightThemeFor())
                .colorScheme;

        final legacy = await shimmerOf(AppUiStyle.legacy, brightness);
        expect(
          legacy.base,
          Color.alphaBlend(
            scheme.primary.withValues(alpha: isDark ? 0.04 : 0.025),
            scheme.surfaceContainerHighest,
          ),
          reason: '开关关闭时微光配方必须逐字节不变',
        );
        expect(legacy.base.a, 1.0, reason: '旧配方是不透明混合');

        final redesigned = await shimmerOf(AppUiStyle.redesigned, brightness);
        // 骨头与光带都是**半透明墨色**：盖在任何底上都必然产生明度差。
        expect(redesigned.base.a, lessThan(1.0));
        expect(redesigned.highlight.a, lessThan(redesigned.base.a));
        expect(
          redesigned.base.a - redesigned.highlight.a,
          greaterThan(0.02),
          reason: '微光仍要有对比，不然读不出光带',
        );
        expect(
          spreadOf(redesigned.base),
          lessThan(0.12),
          reason: '黑白灰基调：微光不得带强调色相',
        );
        expect(
          spreadOf(redesigned.highlight),
          lessThan(0.12),
          reason: '光带同样必须近中性',
        );
      }

      expect(tester.takeException(), isNull);
    },
  );
}
