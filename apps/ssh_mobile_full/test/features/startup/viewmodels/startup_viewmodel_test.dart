import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ssh_mobile/features/startup/viewmodels/startup_viewmodel.dart';
import '../../../test_utils/test_storage_adapter.dart';
import 'package:ssh_mobile/services/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const powerChannel = MethodChannel('ssh_mobile/power');

  late TestStorageAdapter storageService;
  late AppSettings appSettings;
  late List<StartupViewModel> viewModels;

  StartupViewModel createViewModel() {
    final viewModel = StartupViewModel(appSettings: appSettings);
    viewModels.add(viewModel);
    return viewModel;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});

    storageService = TestStorageAdapter();
    await storageService.init();

    appSettings = AppSettings();
    await appSettings.init();
    viewModels = [];
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(powerChannel, null);
    for (final viewModel in viewModels.reversed) {
      viewModel.dispose();
    }
    appSettings.dispose();
    await storageService.shutdown();
    storageService.dispose();
  });

  group('StartupViewModel Tests', () {
    test('Initialization status should be true once services initialize', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final viewModel = createViewModel();

      expect(viewModel.storageInitialized, isTrue);
      expect(viewModel.settingsInitialized, isTrue);
      expect(viewModel.checkingPowerStatus, isFalse);
    });

    test('Non-Android platform skips power guide automatically', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final viewModel = createViewModel();

      await viewModel.checkPowerGuideStatus();

      expect(viewModel.isAndroidTarget, isFalse);
      expect(viewModel.shouldShowPowerGuide, isFalse);
      expect(viewModel.powerStatusChecked, isTrue);
    });

    test('Android target correctly flags isAndroidTarget', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final viewModel = createViewModel();

      expect(viewModel.isAndroidTarget, isTrue);
    });

    test('Android power status checks are single-flight', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final result = Completer<bool>();
      var queryCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(powerChannel, (call) async {
            if (call.method == 'isIgnoringBatteryOptimizations') {
              queryCount++;
              return result.future;
            }
            return null;
          });
      final viewModel = createViewModel();

      final first = viewModel.checkPowerGuideStatus();
      final second = viewModel.checkPowerGuideStatus();
      await Future<void>.delayed(Duration.zero);

      expect(queryCount, 1);
      expect(viewModel.checkingPowerStatus, isTrue);
      result.complete(false);
      await Future.wait([first, second]);

      expect(queryCount, 1);
      expect(viewModel.checkingPowerStatus, isFalse);
      expect(viewModel.powerStatusChecked, isTrue);
      expect(viewModel.shouldShowPowerGuide, isTrue);
    });

    test('seen power guide is skipped on Android', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await appSettings.markPowerGuideSeen();
      final viewModel = createViewModel();

      await viewModel.checkPowerGuideStatus();

      expect(viewModel.powerStatusChecked, isTrue);
      expect(viewModel.checkingPowerStatus, isFalse);
      expect(viewModel.shouldShowPowerGuide, isFalse);
    });

    test(
      'refresh handles a platform error without leaving exemption true',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(powerChannel, (call) async {
              throw PlatformException(code: 'unavailable');
            });
        final viewModel = createViewModel();

        await viewModel.refreshBatteryExemptionStatus();

        expect(viewModel.isExempt, isFalse);
      },
    );

    test('requesting exemption refreshes the platform status', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(powerChannel, (call) async {
            calls.add(call.method);
            if (call.method == 'isIgnoringBatteryOptimizations') return true;
            return null;
          });
      final viewModel = createViewModel();

      await viewModel.requestBatteryExemption();

      expect(calls, [
        'requestBatteryOptimizationExemption',
        'isIgnoringBatteryOptimizations',
      ]);
      expect(viewModel.isExempt, isTrue);
    });

    test('open app settings delegates to the Android power channel', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(powerChannel, (call) async {
            calls.add(call.method);
            return null;
          });
      final viewModel = createViewModel();

      viewModel.openAppSettings();
      await Future<void>.delayed(Duration.zero);

      expect(calls, contains('openAppSettings'));
    });

    test(
      'marking the power guide seen persists and dismisses this launch',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final viewModel = createViewModel();

        await viewModel.markPowerGuideSeen();

        expect(appSettings.powerGuideSeen, isTrue);
        expect(viewModel.shouldShowPowerGuide, isFalse);
      },
    );

    testWidgets('duplicate power guide schedules coalesce in one frame', (
      tester,
    ) async {
      final viewModel = createViewModel();
      var callbackCount = 0;
      await tester.pumpWidget(const SizedBox.shrink());

      viewModel.schedulePowerGuideCheck(() => callbackCount++);
      viewModel.schedulePowerGuideCheck(() => callbackCount++);
      expect(viewModel.powerStatusCheckScheduled, isTrue);

      tester.binding.scheduleFrame();
      await tester.pump();

      expect(callbackCount, 1);
      expect(viewModel.powerStatusCheckScheduled, isFalse);
      await tester.pump(const Duration(milliseconds: 200));
    });
  });

  group('battery optimization exemption cache', () {
    const exemptionKey = 'power_exemption_exempt';

    Future<(AppSettings, StartupViewModel)> createWithCache(
      Map<String, Object> values,
    ) async {
      SharedPreferences.setMockInitialValues(values);
      final settings = AppSettings();
      await settings.init();
      addTearDown(settings.dispose);
      final viewModel = StartupViewModel(appSettings: settings);
      viewModels.add(viewModel);
      return (settings, viewModel);
    }

    void mockExemptionQuery(Future<bool> Function() reply) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(powerChannel, (call) async {
            if (call.method == 'isIgnoringBatteryOptimizations') {
              return await reply();
            }
            return null;
          });
    }

    test(
      'cached exemption settles the first frame without the channel',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final pending = Completer<bool>();
        mockExemptionQuery(() => pending.future);

        final (settings, viewModel) = await createWithCache({
          exemptionKey: true,
        });

        expect(viewModel.powerStatusChecked, isTrue);
        expect(viewModel.shouldShowPowerGuide, isFalse);
        expect(settings.powerExemptionCached, isTrue);
        pending.complete(true);
      },
    );

    test(
      'cached non-exemption shows the guide without waiting for the channel',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final pending = Completer<bool>();
        mockExemptionQuery(() => pending.future);

        final (_, viewModel) = await createWithCache({exemptionKey: false});

        expect(viewModel.powerStatusChecked, isTrue);
        expect(viewModel.shouldShowPowerGuide, isTrue);
        pending.complete(true);
      },
    );

    test(
      'without a cache the first frame still waits for the native answer',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final pending = Completer<bool>();
        mockExemptionQuery(() => pending.future);

        final (settings, viewModel) = await createWithCache({});
        final check = viewModel.checkPowerGuideStatus();
        await Future<void>.delayed(Duration.zero);

        expect(settings.powerExemptionCached, isNull);
        expect(viewModel.powerStatusChecked, isFalse);
        expect(viewModel.shouldShowPowerGuide, isFalse);

        pending.complete(true);
        await check;

        expect(viewModel.powerStatusChecked, isTrue);
        expect(viewModel.shouldShowPowerGuide, isFalse);
        expect(settings.powerExemptionCached, isTrue);
      },
    );

    test('background revalidation writes the fresh answer', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      mockExemptionQuery(() async => false);

      final (settings, viewModel) = await createWithCache({exemptionKey: true});
      await viewModel.checkPowerGuideStatus();

      expect(settings.powerExemptionCached, isFalse);
      expect(viewModel.shouldShowPowerGuide, isTrue);
    });

    test(
      'a failed query keeps the previous cache and shows the guide once',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        mockExemptionQuery(() async => throw PlatformException(code: 'boom'));

        final (settings, viewModel) = await createWithCache({
          exemptionKey: true,
        });
        await viewModel.checkPowerGuideStatus();

        expect(settings.powerExemptionCached, isTrue);
        expect(viewModel.powerStatusChecked, isTrue);
        expect(viewModel.shouldShowPowerGuide, isTrue);
      },
    );

    test(
      'a cached exemption still schedules the background revalidation',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final (_, viewModel) = await createWithCache({exemptionKey: true});

        // 缓存已经让首屏判定成立；守卫若误用该判定，复校就再也不会发生。
        expect(viewModel.powerStatusChecked, isTrue);

        viewModel.schedulePowerGuideCheck(() => {});

        expect(viewModel.powerStatusCheckScheduled, isTrue);
      },
    );

    test('a seen power guide is not re-scheduled even with a cache', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await appSettings.markPowerGuideSeen();
      final viewModel = createViewModel();

      viewModel.schedulePowerGuideCheck(() => {});

      expect(viewModel.powerStatusCheckScheduled, isFalse);
    });
  });
}
