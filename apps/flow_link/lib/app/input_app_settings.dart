// Isolated settings owner for the standalone keyboard & mouse sharing app,
// implementing LanShareSettingsPort plus desktop keep-alive and route options.

import 'dart:io';
import 'dart:math';

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'input_app_keys.dart';
import 'input_app_secret_store.dart';
import 'input_app_strings.dart';

/// Persists device identity, locale, allowed subnets, auto-connect, and route
/// priority under `flow_link_*` keys isolated from all other apps.
final class InputAppSettings extends ChangeNotifier
    implements LanShareSettingsPort {
  /// Creates settings backed by [secrets] and optional [preferences].
  InputAppSettings({
    required this.secrets,
    SharedPreferences? preferences,
    this._language = LanShareLanguage.zh,
  }) : _prefs = preferences;

  /// Secret store persisting device ID, alias, relay origin, and CIDR allowlist.
  final InputSecretStore secrets;

  SharedPreferences? _prefs;
  LanShareLanguage _language;
  String _deviceId = '';
  String _alias = '';
  String _allowedNetworks = '';
  bool _autoConnect = true;
  dis.InputSharingRoute _routePriority = dis.InputSharingRoute.lanFirst;
  Future<void>? _ensureFuture;
  bool _disposed = false;

  /// Whether user explicitly chose a language instead of following the OS locale.
  bool _languageOverridden = false;

  /// Current active UI language.
  @override
  LanShareLanguage get language => _language;

  /// Whether the user explicitly saved a language override.
  bool get hasLanguageOverride => _languageOverridden;

  /// Localized string bundle matching [language].
  @override
  InputAppStrings get strings => InputAppStrings(_language);

  /// Whether background keep-alive auto-reconnect is enabled.
  bool get autoConnect => _autoConnect;

  /// Preferred transport route priority for input sharing sessions.
  dis.InputSharingRoute get routePriority => _routePriority;

  /// Returns true when the active UI language is English.
  @override
  bool get isEnglish => _language == LanShareLanguage.en;

  /// Returns the persisted Flow Link device identifier.
  @override
  String get lanDeviceId => _deviceId;

  /// Returns the local computer display alias broadcast over LAN.
  @override
  String get lanDeviceAlias => _alias;

  /// Relay is disabled in Flow Link (LAN Direct and Bluetooth only).
  @override
  String get relayEndpoint => '';

  /// Always empty because Relay is disabled in Flow Link.
  @override
  String get relayHost => '';

  /// Default port placeholder; Relay remains disabled in Flow Link.
  @override
  int get relayPort => 443;

  /// Receiver stays enabled immediately at launch for the input-sharing app.
  @override
  bool get receiverEnabled => true;

  /// Parses the persisted IPv4 CIDR allowlist restricting direct connections.
  @override
  List<LanAllowedNetwork> get allowedNetworks =>
      LanAllowedNetwork.parseList(_allowedNetworks);

  /// Loads preferences and ensures a stable local device ID and alias exist.
  @override
  Future<void> ensureLanIdentity() {
    final existing = _ensureFuture;
    if (existing != null) return existing;
    final future = _loadAll();
    _ensureFuture = future;
    return future.whenComplete(() {
      if (identical(_ensureFuture, future)) _ensureFuture = null;
    });
  }

  /// Reads persisted settings and seeds defaults when absent.
  Future<void> _loadAll() async {
    final prefs = _prefs ??= await _safePrefs();
    if (prefs != null) {
      _autoConnect = prefs.getBool(InputAppKeys.autoConnectPref) ?? true;
      final rawRoute = prefs.getString(InputAppKeys.routePriorityPref);
      _routePriority =
          dis.InputSharingRoute.values.asNameMap()[rawRoute] ??
          dis.InputSharingRoute.lanFirst;
      final rawLang = prefs.getString(InputAppKeys.languagePref);
      if (rawLang == 'en' || rawLang == 'zh') {
        _language = rawLang == 'en' ? LanShareLanguage.en : LanShareLanguage.zh;
        _languageOverridden = true;
      }
    }
    if (_deviceId.isEmpty || _alias.isEmpty) {
      final storedId = await secrets.read(InputAppKeys.deviceId) ?? '';
      final storedAlias = await secrets.read(InputAppKeys.deviceAlias) ?? '';
      final storedNetworks =
          await secrets.read(InputAppKeys.allowedNetworks) ?? '';
      final deviceId = storedId.isEmpty ? _newDeviceId() : storedId;
      final alias = storedAlias.isEmpty ? _defaultAlias() : storedAlias;
      if (storedId.isEmpty) {
        await secrets.write(InputAppKeys.deviceId, deviceId);
      }
      if (storedAlias.isEmpty) {
        await secrets.write(InputAppKeys.deviceAlias, alias);
      }
      _deviceId = deviceId;
      _alias = alias;
      _allowedNetworks = storedNetworks;
    }
    _notify();
  }

  /// Applies the OS locale only when the user has not saved an override.
  void applySystemLanguage(LanShareLanguage value) {
    if (_languageOverridden || _language == value) return;
    _language = value;
    _notify();
  }

  /// Persists an explicit language selection.
  Future<void> setLanguage(LanShareLanguage value) async {
    _languageOverridden = true;
    final changed = _language != value;
    _language = value;
    await (_prefs ??= await _safePrefs())?.setString(
      InputAppKeys.languagePref,
      value == LanShareLanguage.en ? 'en' : 'zh',
    );
    if (changed) _notify();
  }

  /// Persists whether background keep-alive auto-reconnect stays active.
  Future<void> setAutoConnect(bool value) async {
    if (_autoConnect == value) return;
    _autoConnect = value;
    await (_prefs ??= await _safePrefs())?.setBool(
      InputAppKeys.autoConnectPref,
      value,
    );
    _notify();
  }

  /// Persists the preferred connection route order.
  Future<void> setRoutePriority(dis.InputSharingRoute value) async {
    if (_routePriority == value) return;
    _routePriority = value;
    await (_prefs ??= await _safePrefs())?.setString(
      InputAppKeys.routePriorityPref,
      value.name,
    );
    _notify();
  }

  /// Trims and persists a non-empty local device display alias.
  @override
  Future<void> setLanDeviceAlias(String alias) async {
    final trimmed = alias.trim();
    if (trimmed.isEmpty || _alias == trimmed) return;
    await secrets.write(InputAppKeys.deviceAlias, trimmed);
    _alias = trimmed;
    _notify();
  }

  /// Rejects Relay configuration because Flow Link uses LAN and Bluetooth only.
  @override
  Future<void> setRelayEndpoint(String endpoint) =>
      Future<void>.error(UnsupportedError('Relay is disabled in Flow Link.'));

  /// Rejects Relay server configuration because Flow Link uses LAN and Bluetooth only.
  @override
  Future<void> setRelayServer({required String host, required int port}) =>
      Future<void>.error(UnsupportedError('Relay is disabled in Flow Link.'));

  /// Validates and persists the IPv4 CIDR allowlist for direct sharing.
  @override
  Future<bool> setAllowedNetworks(List<LanAllowedNetwork> networks) async {
    if (!LanAllowedNetwork.accepts(networks)) return false;
    final encoded = LanAllowedNetwork.encode(networks);
    await secrets.write(InputAppKeys.allowedNetworks, encoded);
    _allowedNetworks = encoded;
    _notify();
    return true;
  }

  /// Generates a random hex LAN device identifier prefixed for this app.
  static String _newDeviceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(8, (_) => random.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'input-$hex';
  }

  /// Picks a readable default alias distinguishing this app on the LAN.
  static String _defaultAlias() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return '$host (Input)';
    } on Object {
      // Fallback below when platform hostname lookup fails.
    }
    return 'Flow Link';
  }

  /// Reads SharedPreferences defensively when unavailable in tests.
  static Future<SharedPreferences?> _safePrefs() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  /// Notifies listeners only while this settings owner remains alive.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Marks this settings owner disposed to suppress late notifications.
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
