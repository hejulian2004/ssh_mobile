// Bilingual (Chinese/English) localization strings for the standalone keyboard
// & mouse sharing app, implementing LanShareStrings for shared pairing widgets.

import 'package:feature_lan_share/feature_lan_share.dart';

import 'input_app_lan_share_strings.dart';

/// Localized user-facing copy for the standalone input-sharing console.
final class InputAppStrings with InputAppLanShareStrings {
  /// Creates a string bundle for [language].
  const InputAppStrings(this.language);

  /// Active display language.
  final LanShareLanguage language;

  /// Returns true when [language] is English.
  @override
  bool get isEnglish => language == LanShareLanguage.en;

  /// App window and header display title.
  @override
  String get appTitle => isEnglish ? 'Flow Link' : 'Flow Link';

  /// Subtitle describing the focused purpose of this desktop utility.
  String get appSubtitle => isEnglish
      ? 'Shared keyboard, mouse, clipboard & edge drag across LAN'
      : '局域网键鼠穿越、剪贴板与边缘拖拽';

  /// Sidebar section header for the local computer card.
  String get thisMacSection => isEnglish ? 'THIS COMPUTER' : '本机';

  /// Sidebar section header for navigation items.
  String get navigationSection => isEnglish ? 'CONSOLE' : '导航';

  /// Sidebar section header for macOS permission readiness rows.
  String get permissionsSection => isEnglish ? 'PERMISSIONS' : '系统权限';

  /// Short label for the Devices tab/page.
  String get devicesNavLabel => isEnglish ? 'Devices' : '设备';

  /// Label for macOS Input Monitoring permission.
  String get permissionInputMonitoring =>
      isEnglish ? 'Input Monitoring' : '输入监控';

  /// Label for macOS Accessibility permission.
  String get permissionAccessibility => isEnglish ? 'Accessibility' : '辅助功能';

  /// Status tag indicating a system permission is granted.
  String get permissionGranted => isEnglish ? 'Allowed' : '已允许';

  /// Action tag prompting the user to grant a missing permission.
  String get permissionActionGrant => isEnglish ? 'Allow' : '去授权';

  /// Title for the inline banner shown when required macOS permissions are off.
  String get permissionsRequiredTitle =>
      isEnglish ? 'Permissions needed to share input' : '需要开启系统权限后才能共享键鼠';

  /// Helper text explaining why Input Monitoring and Accessibility must be enabled.
  String get permissionsRequiredBody => isEnglish
      ? 'Allow Input Monitoring and Accessibility in System Settings, then restart Flow Link.'
      : '请在系统设置中允许“输入监控”和“辅助功能”，授权后重启 Flow Link 生效。';

  /// Status text shown while Flow Link is listening on the local network.
  String get listeningLabel => isEnglish ? 'Listening' : '监听中';

  /// Tooltip / button to save an edited field inline.
  String get applyLabel => isEnglish ? 'Save' : '保存';

  /// Short confirmation shown after saving settings inline.
  String get savedLabel => isEnglish ? 'Saved' : '已保存';

  /// Section header for device identity preferences.
  String get identitySettingsSection => isEnglish ? 'Identity' : '本机标识';

  /// Section header for transport and reconnect preferences.
  String get connectionSettingsSection => isEnglish ? 'Connection' : '连接';

  /// Section header for language and security preferences.
  String get advancedSettingsSection => isEnglish ? 'Preferences' : '偏好与安全';

  /// Label for the paired devices section.
  String get pairedDevicesSection => isEnglish ? 'Paired computers' : '已配对电脑';

  /// Label for nearby unpaired devices discovered on the local network.
  String get discoveredDevicesSection =>
      isEnglish ? 'Nearby computers' : '附近的电脑';

  /// Hint shown when no devices are paired or discovered yet.
  String get emptyDevicesHint => isEnglish
      ? 'Keep both computers on the same LAN, or add one manually by IP and port.'
      : '请将两台电脑连接到同一局域网，或点击右上角通过 IP 与端口手动添加。';

  /// Action label opening manual IP:port pairing dialog.
  String get manualAdd => isEnglish ? 'Add manually' : '手动添加';

  /// Button tooltip to refresh LAN discovery.
  String get refreshDiscovery => isEnglish ? 'Scan LAN' : '重新扫描';

  /// Status label when background keep-alive is actively retrying a peer.
  String get statusReconnecting => isEnglish ? 'Reconnecting…' : '正在重连…';

  /// Status label when controlling the remote computer.
  String get statusControlling => isEnglish ? 'Controlling' : '控制中';

  /// Status label when receiving remote keyboard and mouse input.
  String get statusReceiving => isEnglish ? 'Receiving' : '受控中';

  /// Status label when paired and ready to start crossing.
  String get statusReady => isEnglish ? 'Ready' : '就绪';

  /// Action label to open display arrangement and permissions.
  String get configureSharing => isEnglish ? 'Configure' : '配置';

  /// Action label to initiate PIN pairing with a discovered peer.
  String get pairDevice => isEnglish ? 'Pair' : '配对';

  /// Auto-connect setting title.
  String get autoConnectTitle =>
      isEnglish ? 'Auto-reconnect in background' : '后台自动重连';

  /// Auto-connect setting helper text.
  String get autoConnectSubtitle => isEnglish
      ? 'Keep trying quietly while the app stays in the tray.'
      : '应用驻留托盘期间自动尝试恢复键鼠连接。';

  /// Route priority setting title.
  String get routePriorityTitle => isEnglish ? 'Connection route' : '连接方式';

  /// Route option restricting input sharing to LAN only.
  String get routeLanOnly => isEnglish ? 'LAN only' : '仅局域网';

  /// Route option preferring LAN with paired Bluetooth fallback.
  String get routeLanFirst =>
      isEnglish ? 'LAN first, Bluetooth fallback' : '局域网优先，蓝牙兜底';

  /// Route option preferring paired Bluetooth with LAN fallback.
  String get routeBluetoothFirst =>
      isEnglish ? 'Bluetooth first, LAN fallback' : '蓝牙优先，局域网兜底';

  /// Language selector title.
  String get languageTitle => isEnglish ? 'Language' : '语言';

  /// Display name for Simplified Chinese in the language selector.
  String get languageNameZh => '简体中文';

  /// Display name for English in the language selector.
  String get languageNameEn => 'English';

  /// Allowed subnets section title.
  String get allowedNetworksTitle =>
      isEnglish ? 'Allowed IPv4 subnets' : '允许的 IPv4 网段';

  /// Allowed subnets input helper text.
  String get allowedNetworksHint => isEnglish
      ? 'Comma-separated CIDRs (1–8 entries, prefix 8–32).'
      : '以逗号分隔的 CIDR 网段（1–8 个，前缀 8–32）。';

  /// Error shown when CIDR input validation fails.
  String get invalidSubnets => isEnglish ? 'Invalid CIDR list.' : '网段列表格式无效。';

  /// Failure SnackBar message when the connection drops unexpectedly.
  String get inputSharingConnectionLost =>
      isEnglish ? 'Input sharing disconnected.' : '键鼠共享连接已断开。';

  /// Failure SnackBar message when the desktop runner slot closes.
  String get inputSharingDesktopLost => isEnglish
      ? 'Desktop input session stopped due to a display, lock, or permission change.'
      : '检测到屏幕、锁屏或权限变化，键鼠共享已停止。';

  /// Failure SnackBar message when status polling times out.
  String get inputSharingStatusLost => isEnglish
      ? 'Input sharing stopped responding and was halted.'
      : '键鼠共享无响应，已停止共享，请尝试重新连接。';

  /// Banner shown when running on Linux outside an X11 session.
  String get linuxWaylandNotice => isEnglish
      ? 'Wayland capture is not supported yet; run inside an X11 session.'
      : '暂不支持 Wayland 捕获，请在 X11 桌面会话下使用。';
}
