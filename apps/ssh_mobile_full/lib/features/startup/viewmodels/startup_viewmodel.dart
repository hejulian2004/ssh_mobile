// ignore_for_file: prefer_initializing_formals
// Public named parameters intentionally initialize private ViewModel fields.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../services/background_service.dart';
import '../../../services/app_settings.dart';
import '../../../utils/startup_instrumentation.dart';

class StartupViewModel extends ChangeNotifier {
  final AppSettings _appSettings;

  bool _checkingPowerStatus = false;
  bool _powerStatusChecked = false;
  bool _powerStatusCheckScheduled = false;
  bool _shouldShowPowerGuide = false;
  bool _isExempt = false;

  StartupViewModel({required AppSettings appSettings})
    : _appSettings = appSettings {
    _appSettings.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _appSettings.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    notifyListeners();
  }

  // Getters
  bool get storageInitialized =>
      _appSettings.coreLoaded || _appSettings.initialized;
  bool get settingsInitialized =>
      _appSettings.coreLoaded || _appSettings.initialized;
  AppLanguage get language => _appSettings.language;

  bool get isAndroidTarget =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get checkingPowerStatus => _checkingPowerStatus;

  /// 首屏能否直接判定：本次查询已完成、用户已处理过引导，或存在上次启动的缓存结论。
  bool get powerStatusChecked =>
      _powerStatusChecked ||
      _appSettings.powerGuideSeen ||
      _appSettings.powerExemptionCached != null;
  bool get powerStatusCheckScheduled => _powerStatusCheckScheduled;

  /// 缓存的结论只在本次查询返回之前生效，原生答复总是覆盖它。
  bool get shouldShowPowerGuide =>
      _shouldShowPowerGuide ||
      (!_powerStatusChecked && _appSettings.powerExemptionCached == false);
  bool get isExempt => _isExempt;

  Future<void> checkPowerGuideStatus() async {
    if (_powerStatusChecked || _checkingPowerStatus) return;
    if (!isAndroidTarget) {
      _powerStatusChecked = true;
      _shouldShowPowerGuide = false;
      notifyListeners();
      return;
    }

    if (_appSettings.powerGuideSeen) {
      _powerStatusChecked = true;
      _shouldShowPowerGuide = false;
      notifyListeners();
      return;
    }

    _checkingPowerStatus = true;
    notifyListeners();

    bool? exempt;
    try {
      exempt =
          await BackgroundServiceManager.tryIsIgnoringBatteryOptimizations()
              .timeout(const Duration(seconds: 2));
    } catch (_) {
      exempt = null;
    }

    // 首帧段观测点：电池优化豁免这条原生通道返回的时刻（只有还没看过电源指导的
    // 用户走得到这里，已看过的在判定里直接短路）。
    StartupInstrumentation.instance.recordMark('power_status_end');
    // 只有确实拿到原生答复才落盘，供下一次启动首屏直接判定；超时或失败保留上一次
    // 结论，本次仍按未豁免显示引导（与既有兜底语义一致）。
    if (exempt != null) {
      await _appSettings.cachePowerExemption(exempt);
    }
    _isExempt = exempt ?? false;
    _checkingPowerStatus = false;
    _powerStatusChecked = true;
    _shouldShowPowerGuide = exempt != true;
    notifyListeners();
  }

  Future<void> refreshBatteryExemptionStatus() async {
    try {
      final exempt =
          await BackgroundServiceManager.isIgnoringBatteryOptimizations()
              .timeout(const Duration(seconds: 2));
      _isExempt = exempt;
      notifyListeners();
    } catch (_) {
      _isExempt = false;
      notifyListeners();
    }
  }

  Future<void> requestBatteryExemption() async {
    await BackgroundServiceManager.requestBatteryOptimizationExemption()
        .timeout(const Duration(seconds: 2), onTimeout: () {});
    await refreshBatteryExemptionStatus();
  }

  void openAppSettings() {
    BackgroundServiceManager.openAppSettings();
  }

  void enterAppForThisLaunch() {
    _shouldShowPowerGuide = false;
    notifyListeners();
  }

  Future<void> markPowerGuideSeen() async {
    await _appSettings.markPowerGuideSeen();
    enterAppForThisLaunch();
  }

  void schedulePowerGuideCheck(VoidCallback callback) {
    // 这里判的是「本次是否真的查过原生」，不能用 powerStatusChecked：缓存结论也会
    // 让它为 true，那样后台复校就再也不会发生。已处理过引导的用户仍然完全跳过。
    if (_powerStatusChecked ||
        _appSettings.powerGuideSeen ||
        _checkingPowerStatus ||
        _powerStatusCheckScheduled) {
      return;
    }
    _powerStatusCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _powerStatusCheckScheduled = false;
      callback();
    });
  }
}
