// Owns the active cloud session and persists only its validated HTTPS origin.
import 'package:feature_ai/feature_ai.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/network_identity_service.dart';
import 'cloud_agent_service.dart';

/// App-scoped gateway selection. Only the non-secret HTTPS origin is persisted.
final class AppCloudAgentGateway extends ChangeNotifier
    implements CloudAgentGateway {
  static const _preference = 'ai.cloudAgent.gatewayOrigin';
  final NetworkIdentityService _identity;
  AppCloudAgentService? _session;
  bool _saving = false;
  bool _disposed = false;

  AppCloudAgentGateway._(this._identity);

  /// Restore the chosen origin. An unreadable preference leaves cloud disabled.
  static Future<AppCloudAgentGateway> load(
    NetworkIdentityService identity, {
    String defaultUrl = const String.fromEnvironment('AGENT_GATEWAY_URL'),
  }) async {
    final gateway = AppCloudAgentGateway._(identity);
    try {
      final prefs = await SharedPreferences.getInstance();
      final url = prefs.getString(_preference) ?? defaultUrl;
      final uri = CloudAgentGateway.parse(url);
      if (uri != null) {
        gateway._session = AppCloudAgentService.forOrigin(identity, uri);
      }
    } catch (_) {
      // A failed preference read must never select a different gateway.
      return gateway;
    }
    return gateway;
  }

  /// 从当前会话读取规范化的源，禁用时返回空值。
  @override
  String get origin => _session?.gatewayBaseUri.origin ?? '';

  /// 返回当前借用的会话，未配置网关时为空。
  @override
  CloudAgentSession? get session => _session;

  /// Persist first so a failed write keeps the existing session usable.
  @override
  Future<void> save(String address) async {
    final uri = CloudAgentGateway.parse(address);
    if (_disposed || _saving) throw StateError('Gateway unavailable');
    final next = uri?.origin ?? '';
    if (next == origin) return;
    if (_session?.busy ?? false) throw StateError('Cloud session in use');
    _saving = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_preference, next)) {
        throw StateError('Gateway preference write failed');
      }
      if (_disposed) return;
      _session?.dispose();
      _session = uri == null
          ? null
          : AppCloudAgentService.forOrigin(_identity, uri);
      notifyListeners();
    } finally {
      _saving = false;
    }
  }

  /// Prevent pending saves from creating a replacement after shutdown.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _session?.dispose();
    _session = null;
    super.dispose();
  }
}
