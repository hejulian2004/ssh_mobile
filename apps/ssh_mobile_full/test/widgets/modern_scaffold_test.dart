import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';
import 'package:ssh_mobile/widgets/modern_scaffold.dart';

void main() {
  testWidgets('ModernScaffold renders standard AppPageAppBar and body', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightThemeFor(),
        home: const ModernScaffold(
          title: 'Details',
          actions: [Icon(Icons.info_outline)],
          body: Text('content'),
        ),
      ),
    );

    expect(find.byType(AppPageAppBar), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('content'), findsOneWidget);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.extendBodyBehindAppBar, isFalse);
  });

  testWidgets(
    'ModernScaffold enables extendBodyBehindAppBar under LiquidGlassTheme',
    (tester) async {
      final base = AppTheme.lightThemeFor(palette: AppColorPalette.monochrome);
      await tester.pumpWidget(
        MaterialApp(
          theme: LiquidGlassTheme.light(
            base: base,
            palette: AppColorPalette.monochrome,
          ),
          builder: (context, child) =>
              LiquidGlassBackdrop(enabled: true, child: child!),
          home: const ModernScaffold(
            title: 'Glass Page',
            useSafeArea: false,
            body: Text('glass-body'),
          ),
        ),
      );

      expect(find.byType(AppPageAppBar), findsOneWidget);
      expect(find.text('glass-body'), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.extendBodyBehindAppBar, isTrue);
    },
  );
}
