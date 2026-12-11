import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_ui/app_ui.dart';
import 'package:ssh_mobile/services/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('visual style defaults to liquidGlass', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    addTearDown(settings.dispose);

    await settings.ensureCoreLoaded();

    expect(settings.visualStyle, AppVisualStyle.liquidGlass);
    expect(settings.visualSettings.visualStyle, AppVisualStyle.liquidGlass);
  });

  test('persisted visual style is restored on next launch', () async {
    SharedPreferences.setMockInitialValues({'visual_style': 'standard'});
    final restored = AppSettings();
    addTearDown(restored.dispose);
    await restored.ensureCoreLoaded();

    expect(restored.visualStyle, AppVisualStyle.standard);
    expect(
      restored.visualSettings,
      const AppVisualSettingsSnapshot(
        themeMode: ThemeMode.light,
        oledDark: false,
        colorPalette: AppColorPalette.monochrome,
        visualStyle: AppVisualStyle.standard,
      ),
    );
  });

  test('an unknown persisted visual style falls back to liquidGlass', () async {
    SharedPreferences.setMockInitialValues({'visual_style': 'neumorphism'});
    final settings = AppSettings();
    addTearDown(settings.dispose);

    await settings.ensureCoreLoaded();

    expect(settings.visualStyle, AppVisualStyle.liquidGlass);
  });

  test(
    'setting the visual style notifies listeners and persists the choice',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = AppSettings();
      addTearDown(settings.dispose);
      await settings.ensureCoreLoaded();

      var notifications = 0;
      settings.addListener(() => notifications++);
      await settings.setVisualStyle(AppVisualStyle.standard);

      expect(notifications, 1);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('visual_style'), 'standard');

      // 幂等：重复设置不再广播。
      await settings.setVisualStyle(AppVisualStyle.standard);
      expect(notifications, 1);

      await settings.setVisualStyle(AppVisualStyle.liquidGlass);
      expect(notifications, 2);
      expect(preferences.getString('visual_style'), 'liquidGlass');
    },
  );

  testWidgets('visual style change rebuilds the app theme shell', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    addTearDown(settings.dispose);
    var builds = 0;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(home: _VisualProbe(onBuild: () => builds++)),
      ),
    );
    expect(builds, 1);

    await settings.setVisualStyle(AppVisualStyle.standard);
    await tester.pump();
    expect(builds, 2);

    await settings.setTerminalFontFamily('Consolas');
    await tester.pump();
    expect(builds, 2);
  });

  test('snapshot equality covers the visual style dimension', () {
    const base = AppVisualSettingsSnapshot(
      themeMode: ThemeMode.dark,
      oledDark: true,
      colorPalette: AppColorPalette.ocean,
    );
    const standard = AppVisualSettingsSnapshot(
      themeMode: ThemeMode.dark,
      oledDark: true,
      colorPalette: AppColorPalette.ocean,
      visualStyle: AppVisualStyle.standard,
    );

    expect(base, isNot(standard));
    expect(base.visualStyle, AppVisualStyle.liquidGlass);
    expect(base.hashCode, isNot(standard.hashCode));
  });
}

class _VisualProbe extends StatelessWidget {
  const _VisualProbe({required this.onBuild});

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    context.select<AppSettings, AppVisualSettingsSnapshot>(
      (settings) => settings.visualSettings,
    );
    onBuild();
    return const SizedBox.shrink();
  }
}
