// Verifies lightweight mode persistence in AppSettings, exposure through
// SettingsViewModel, and localized labels in AppStrings.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/features/settings/viewmodels/settings_viewmodel.dart';
import 'package:ssh_mobile/services/app_settings.dart';

import '../test_utils/test_storage_adapter.dart';

/// Runs persistence and ViewModel tests for lightweight mode.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorageAdapter storageService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    storageService = TestStorageAdapter();
    await storageService.init();
  });

  tearDown(() {
    storageService.dispose();
  });

  test(
    'lightweight mode defaults to false and persists across reloads',
    () async {
      final settings = AppSettings();
      await settings.init();
      expect(settings.lightweightMode, isFalse);

      var notifications = 0;
      settings.addListener(() => notifications++);

      await settings.setLightweightMode(true);
      expect(settings.lightweightMode, isTrue);
      expect(notifications, 1);

      // Setting the same value again must be a no-op.
      await settings.setLightweightMode(true);
      expect(notifications, 1);

      // A fresh AppSettings instance reloads the persisted flag.
      final reloaded = AppSettings();
      await reloaded.init();
      expect(reloaded.lightweightMode, isTrue);

      await reloaded.setLightweightMode(false);
      expect(reloaded.lightweightMode, isFalse);
    },
  );

  test(
    'SettingsViewModel forwards lightweightMode reads and updates',
    () async {
      final settings = AppSettings();
      await settings.init();
      final viewModel = SettingsViewModel(
        appSettings: settings,
        aiStorage: storageService.aiStorage,
      );
      addTearDown(viewModel.dispose);

      expect(viewModel.lightweightMode, isFalse);
      await viewModel.setLightweightMode(true);
      expect(viewModel.lightweightMode, isTrue);
      expect(settings.lightweightMode, isTrue);

      final zh = AppStrings(AppLanguage.zh);
      final en = AppStrings(AppLanguage.en);
      expect(zh.lightweightMode, '轻量模式');
      expect(en.lightweightMode, 'Lightweight Mode');
      expect(zh.lightweightModeHint, isNotEmpty);
      expect(en.lightweightModeHint, isNotEmpty);
    },
  );
}
