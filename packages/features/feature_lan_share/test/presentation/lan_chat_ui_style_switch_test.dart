// 局域网传输会话屏的界面体系契约。
//
// 这张屏自己不写 appUiStyleOf 分支：它唯一那条线是 §15 允许保留的「面板 header
// 发丝线」，翻面全部经主题下发（appBarTheme / cardTheme / dividerTheme）。所以这里
// 锁两件事：① 开关关闭时这张屏读到的仍是既有主题值；② 翻面只改线的强弱，
// 不改这张屏上任何构件的存在性与数量。
import 'package:app_ui/app_ui.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../fakes/lan_share_test_fakes.dart';

/// 共享假件走 `Fake.noSuchMethod`，`isDevicePaired` 会抛 UnimplementedError；
/// 会话屏 initState 一定会调它。这里只补这一个答复，其余仍交回 noSuchMethod，
/// 不改共享假件（别的用例依赖它的默认行为）。
final class _PairedSecurityService implements LanSecurityService {
  @override
  Future<bool> isDevicePaired(
    String deviceId, {
    String? ip,
    int? port,
    String? localDeviceId,
  }) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LanShareViewModel viewModel;
  late FakeLanShareSettings settings;

  setUp(() {
    settings = FakeLanShareSettings();
    viewModel = LanShareViewModel(
      discoveryService: FakeLanDiscoveryService(),
      securityService: _PairedSecurityService(),
      storageService: FakeLanStorageService(),
      transferService: FakeLanTransferService(),
      historyDao: FakeLanHistoryDao(),
      appSettings: settings,
      dataProtection: FakeLanShareDataProtection(),
      logger: FakeLanShareLogger(),
      ownsRuntime: false,
    );
  });

  tearDown(() {
    viewModel.dispose();
    settings.dispose();
  });

  Widget host(AppUiStyle style) {
    final base = AppTheme.lightThemeFor();
    final colors = base.colorScheme;
    // App 壳在 redesigned 下注入 AppUiComponentTheme（壳侧由
    // apps/ssh_mobile_full/test/app/app_ui_style_theme_test.dart 锁定）；这里按同一
    // 配方组主题，锁的是「翻面确实到达这张屏」。
    final theme = style == AppUiStyle.redesigned
        ? base.copyWith(
            extensions: [AppUiStyleExtension(style)],
            cardTheme: AppUiComponentTheme.cardTheme(colors),
            dividerTheme: AppUiComponentTheme.dividerTheme(colors),
            appBarTheme: AppUiComponentTheme.appBarTheme(base),
          )
        : base.copyWith(extensions: [AppUiStyleExtension(style)]);
    return MultiProvider(
      providers: [
        ListenableProvider<LanShareSettingsPort>.value(value: settings),
        ChangeNotifierProvider<LanShareViewModel>.value(value: viewModel),
      ],
      child: MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: theme,
        home: const LanChatScreen(
          targetDeviceId: 'peer-1',
          initialAlias: 'Pixel',
        ),
      ),
    );
  }

  Future<ThemeData> open(AppUiStyle style, WidgetTester tester) async {
    await tester.pumpWidget(host(style));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LanChatScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    return Theme.of(tester.element(find.byType(LanChatScreen)));
  }

  testWidgets(
    'the switch reaches the chat screen through the theme, not its parts',
    (tester) async {
      final legacyTheme = await open(AppUiStyle.legacy, tester);
      final legacyDividers = tester
          .widgetList<Divider>(find.byType(Divider))
          .length;
      final legacyInputs = tester
          .widgetList<TextField>(find.byType(TextField))
          .length;
      // 先证明这张屏真的走到了「已配对 + 会话主体」分支，否则后面的比较是空转。
      expect(legacyDividers, 1, reason: 'header 下应恰好有一条发丝线，别处不该再有装饰线');
      expect(
        legacyInputs,
        greaterThanOrEqualTo(1),
        reason: '输入区必须在，否则屏根本没渲染到主体',
      );

      expect(
        legacyTheme.appBarTheme.centerTitle,
        isNot(true),
        reason: '开关关闭时工具栏必须保持既有排布',
      );
      expect(
        legacyTheme.cardTheme.shape,
        isNot(isA<AppContinuousBorder>()),
        reason: '开关关闭时卡片仍走既有形状与描边',
      );
      expect(
        legacyTheme.dividerTheme.color?.a ?? 1.0,
        1.0,
        reason: '开关关闭时分隔线颜色不得被软化',
      );

      final nextTheme = await open(AppUiStyle.redesigned, tester);
      expect(
        nextTheme.appBarTheme.centerTitle,
        isTrue,
        reason: '新体系工具栏标题居中（调用点零改动）',
      );
      expect(
        nextTheme.cardTheme.shape,
        isA<AppContinuousBorder>(),
        reason: '附件卡片走那一档连续曲率',
      );
      expect(
        nextTheme.dividerTheme.color?.a,
        lessThan(1.0),
        reason: '保留的那条发丝线改由透明度弱化',
      );

      expect(
        tester.widgetList<Divider>(find.byType(Divider)).length,
        legacyDividers,
        reason: '翻面不改这张屏上构件的数量',
      );
      expect(
        tester.widgetList<TextField>(find.byType(TextField)).length,
        legacyInputs,
        reason: '输入区在两种体系下都还在原处',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
