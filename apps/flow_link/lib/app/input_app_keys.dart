// Isolated secure-storage and SharedPreferences key constants owned exclusively
// by the standalone keyboard & mouse sharing app.

/// Key names kept disjoint from `ssh_mobile_full` and `ssh_mobile_network` so
/// side-by-side installs never share or clobber identity, trust, or grants.
abstract final class InputAppKeys {
  /// Secure-storage key holding the Ed25519/X25519 Network V2 identity bundle.
  static const identityBundle = 'flow_link_identity_bundle_v1';

  /// Secure-storage key holding the AES-256-GCM history-field encryption key.
  static const dataProtection = 'flow_link_data_protection_v1';

  /// Secure-storage key holding the serialized peer authorization grant.
  static const inputGrant = 'flow_link_grant_v1';

  /// Non-secret SharedPreferences hint for avoiding empty keychain reads.
  static const inputGrantPresent = 'flow_link.has_grant';

  /// Secure-storage key holding the generated local LAN device ID.
  static const deviceId = 'flow_link_device_id_v1';

  /// Secure-storage key holding the user-configurable local device alias.
  static const deviceAlias = 'flow_link_device_alias_v1';

  /// Secure-storage key holding allowed IPv4 CIDR subnets JSON.
  static const allowedNetworks = 'flow_link_allowed_networks_v1';

  /// SharedPreferences key controlling background keep-alive auto-reconnect.
  static const autoConnectPref = 'flow_link.auto_connect';

  /// SharedPreferences key controlling preferred transport route order.
  static const routePriorityPref = 'flow_link.route_priority';

  /// SharedPreferences key storing explicit UI language override (`zh`/`en`).
  static const languagePref = 'flow_link.language';
}
