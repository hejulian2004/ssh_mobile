// ignore_for_file: prefer_initializing_formals
// Public named parameters intentionally initialize private ViewModel fields.

import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../../../services/app_log_service.dart';
import '../../../services/app_settings.dart';
import '../../../services/ai_storage_adapter.dart';
import 'package:app_ui/app_ui.dart';

class SettingsViewModel extends ChangeNotifier {
  final AppSettings _appSettings;
  final AppAiStorageAdapter _aiStorage;

  SettingsViewModel({
    required AppSettings appSettings,
    required AppAiStorageAdapter aiStorage,
  }) : _appSettings = appSettings,
       _aiStorage = aiStorage {
    // 监听底层 AppSettings 的更新，联动通知监听 SettingsViewModel 的视图
    _appSettings.addListener(notifyListeners);
    _aiStorage.addListener(notifyListeners);
  }

  @override
  void dispose() {
    _appSettings.removeListener(notifyListeners);
    _aiStorage.removeListener(notifyListeners);
    super.dispose();
  }

  // APP设置暴露
  AppLanguage get language => _appSettings.language;
  ThemeMode get themeMode => _appSettings.themeMode;
  bool get isEnglish => _appSettings.isEnglish;
  bool get isDarkMode => _appSettings.isDarkMode;
  bool get showServerNamesInNotifications =>
      _appSettings.showServerNamesInNotifications;

  // 秘钥缓存设置暴露
  bool get secretCacheEnabled => _aiStorage.isSecretCacheEnabled;
  Duration get secretCacheTtl => _aiStorage.secretCacheTtl;
  int get secretCacheTtlMinutes => _aiStorage.secretCacheTtlMinutes;
  List<int> get secretCacheTtlOptionsMinutes =>
      _aiStorage.secretCacheTtlOptionsMinutes;

  Future<void> changeLanguage(AppLanguage lang) async {
    if (lang != _appSettings.language) {
      await _appSettings.toggleLanguage();
    }
  }

  void changeThemeMode(ThemeMode mode) {
    _appSettings.setThemeMode(mode);
  }

  bool get oledDark => _appSettings.oledDark;
  AppColorPalette get colorPalette => _appSettings.colorPalette;
  AppVisualStyle get visualStyle => _appSettings.visualStyle;

  /// 界面体系：旧界面 / 新界面，经主题扩展下发到全部页面。
  AppUiStyle get uiStyle => _appSettings.uiStyle;
  bool get developerMode => _appSettings.developerMode;
  bool get developerPanelFloating => _appSettings.developerPanelFloating;

  /// 是否开启仅保留键鼠共享相关功能的轻量模式。
  bool get lightweightMode => _appSettings.lightweightMode;

  /// 是否在启动时后台自动连接上次键鼠共享设备。
  bool get inputSharingAutoConnect => _appSettings.inputSharingAutoConnect;

  /// Current desktop route preference.
  InputSharingRoute get inputSharingRoute => _appSettings.inputSharingRoute;

  /// Saves the user's choice for subsequent connections.
  Future<void> setInputSharingRoute(InputSharingRoute value) =>
      _appSettings.setInputSharingRoute(value);

  Future<void> setOledDark(bool value) async {
    await _appSettings.setOledDark(value);
  }

  Future<void> setColorPalette(AppColorPalette palette) async {
    await _appSettings.setColorPalette(palette);
  }

  Future<void> setVisualStyle(AppVisualStyle style) async {
    await _appSettings.setVisualStyle(style);
  }

  Future<void> setUiStyle(AppUiStyle style) async {
    await _appSettings.setUiStyle(style);
  }

  Future<void> setDeveloperMode(bool value) async {
    await _appSettings.setDeveloperMode(value);
  }

  Future<void> setDeveloperPanelFloating(bool value) async {
    await _appSettings.setDeveloperPanelFloating(value);
  }

  /// 切换轻量模式并同步持久化到本地设置。
  Future<void> setLightweightMode(bool value) async {
    await _appSettings.setLightweightMode(value);
  }

  /// 切换启动时后台自动连接上次键鼠共享设备。
  Future<void> setInputSharingAutoConnect(bool value) async {
    await _appSettings.setInputSharingAutoConnect(value);
  }

  Future<void> configureSecretCache(bool enabled, int ttlMinutes) async {
    await _aiStorage.setSecretCacheEnabled(enabled);
    await _aiStorage.setSecretCacheTtl(Duration(minutes: ttlMinutes));
  }

  Future<void> clearSecretCache() async {
    _aiStorage.clearSecretCache();
  }

  Future<void> setShowServerNamesInNotifications(bool value) async {
    await _appSettings.setShowServerNamesInNotifications(value);
  }

  Future<String> exportBackup() async {
    return await _aiStorage.exportAppDataJson();
  }

  Future<void> importBackup(String json) async {
    await _aiStorage.importAppDataJson(json);
  }

  bool _isImporting = false;
  bool _isExporting = false;
  String? _lastOperationMessage;

  bool get isImporting => _isImporting;
  bool get isExporting => _isExporting;
  String? get lastOperationMessage => _lastOperationMessage;

  Future<bool> exportAppData(
    Future<String?> Function(String fileName, List<int> bytes) saveFileCallback,
  ) async {
    _isExporting = true;
    _lastOperationMessage = null;
    notifyListeners();
    try {
      final bytes = await _aiStorage.exportAppDataBytes();
      final now = DateTime.now();
      final fileName =
          'ssh_mobile_backup_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.json';
      final path = await saveFileCallback(fileName, bytes);
      if (path != null) {
        _lastOperationMessage = 'success';
        return true;
      }
      return false;
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Export app data failed',
        error: e,
        stackTrace: stackTrace,
      );
      _lastOperationMessage = e.toString();
      rethrow;
    } finally {
      _isExporting = false;
      notifyListeners();
    }
  }

  Future<bool> importAppData(
    Future<List<int>?> Function() pickFileCallback,
  ) async {
    _isImporting = true;
    _lastOperationMessage = null;
    notifyListeners();
    try {
      final bytes = await pickFileCallback();
      if (bytes == null) {
        return false;
      }
      await _aiStorage.importAppDataBytes(bytes);
      _lastOperationMessage = 'success';
      return true;
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Import app data failed',
        error: e,
        stackTrace: stackTrace,
      );
      _lastOperationMessage = e.toString();
      rethrow;
    } finally {
      _isImporting = false;
      notifyListeners();
    }
  }
}
