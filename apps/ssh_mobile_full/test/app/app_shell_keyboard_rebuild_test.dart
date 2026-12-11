// Full App 根组件的键盘 inset 重建回归。
//
// 应用根全局 Host 链不允许订阅 MediaQuery inset：在固定窗口尺寸下逐帧把
// 键盘 inset 从 0 增到 300 再回到 0，所有全局 Host 必须保持 0 次重建。
// VisualDensity.standard 固化在 ssh_mobile_app_theme.dart 的缓存主题上，
// 键盘避让由 Flutter 直接交给需要的控件。

import 'package:feature_developer/feature_developer.dart' as feature_developer;
import 'package:feature_lan_share/feature_lan_share.dart' as feature_lan_share;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/lan_system_notification_host.dart';
import 'package:ssh_mobile/app/monitoring_widget_navigation_host.dart';
import 'package:ssh_mobile/app/screen_share_background_host.dart';
import 'package:ssh_mobile/app/screen_share_incoming_request_host.dart';
import 'package:ssh_mobile/app/ssh_mobile_app.dart';

import '../../../../test/support/await_widget_shutdown.dart';
import 'support/app_runtime_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RuntimeHarness harness;
  late AppRuntime runtime;

  setUp(() async {
    harness = await newRuntimeHarness(
      disposeLogger: false,
      // 与 ssh_mobile_app_shell_test.dart 相同：键盘重建回归验证 Shell
      // 与全局 Host，不启动原生传输与后台启动初始化，避免与 Runtime 销毁竞争。
      networkRuntime: FakeNetworkRuntime(),
      startPendingInitialization: false,
    );
    runtime = await harness.createFuture;
  });

  tearDown(() async {
    await harness.close();
  });

  testWidgets(
    'keyboard inset frames do not rebuild the global app-root hosts',
    (tester) async {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      try {
        await tester.pumpWidget(SshMobileApp(runtime: runtime));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 全局 Host 必须真实挂载，否则“零重建”断言会失去意义。
        expect(find.byType(LanSystemNotificationHost), findsOneWidget);
        expect(find.byType(MonitoringWidgetNavigationHost), findsOneWidget);
        expect(find.byType(AppScreenShareIncomingRequestHost), findsOneWidget);
        expect(find.byType(AppScreenShareBackgroundHost), findsOneWidget);
        expect(
          find.byType(feature_developer.DeveloperPanelFloatingHost),
          findsOneWidget,
        );
        expect(
          find.byType(feature_lan_share.NetworkIncomingTransferHost),
          findsOneWidget,
        );
        expect(
          find.byType(feature_lan_share.LanPairingNavigationHost),
          findsOneWidget,
        );

        // VisualDensity 固化在缓存主题上，导航子树内的密度保持不变。
        expect(
          Theme.of(tester.element(find.byType(Navigator).first)).visualDensity,
          VisualDensity.standard,
        );

        final hostTypes = <Type>{
          LanSystemNotificationHost,
          MonitoringWidgetNavigationHost,
          AppScreenShareIncomingRequestHost,
          AppScreenShareBackgroundHost,
          feature_developer.DeveloperPanelFloatingHost,
          feature_lan_share.NetworkIncomingTransferHost,
          feature_lan_share.LanPairingNavigationHost,
        };
        final rebuilds = <Type, int>{};
        debugOnRebuildDirtyWidget = (element, _) {
          final type = element.widget.runtimeType;
          if (hostTypes.contains(type)) {
            rebuilds[type] = (rebuilds[type] ?? 0) + 1;
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        addTearDown(tester.view.resetViewInsets);

        // 逐帧把键盘 inset 从 0 增到 300 再回到 0；窗口尺寸保持不变。
        for (final inset in <double>[
          30,
          90,
          150,
          210,
          260,
          300,
          260,
          210,
          150,
          90,
          30,
          0,
        ]) {
          tester.view.viewInsets = FakeViewPadding(bottom: inset);
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        expect(rebuilds, isEmpty);

        // 卸载前先把假时钟推过启动页排下的定时器，卸载后再补一帧：tearDown
        // 不在假时钟区内，Runtime 异步销毁图若还等一步定时器就永远走不到，
        // RuntimeHarness.close() 会一直卡在 ConnectionDatabase.dispose()。
        // 与 app_ui_style_theme_test.dart 的收尾纪律一致。
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.pumpWidget(const SizedBox.shrink());
        await awaitWidgetShutdown(tester, runtime.dispose());
        expect(runtime.isDisposed, isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = previousPlatform;
        // AppLogService 的 debugPrint 桥不会被 disposeLogger: false 恢复；
        // 按绑定要求还原 widget 测试默认的同步骤打印回调。
        debugPrint = debugPrintSynchronously;
      }
    },
  );
}
