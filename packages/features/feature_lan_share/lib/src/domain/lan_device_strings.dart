import 'lan_share_ports.dart';
import 'lan_nearby.dart';

/// Feature-owned device list copy shared by every App shell.
extension LanDeviceStrings on LanShareStrings {
  String get lanInputSharing => isEnglish ? 'Keyboard and mouse' : '键鼠共享';

  /// Localized LAN share screen label.
  String get lanShareScreen => isEnglish ? 'Share screen' : '共享屏幕';

  /// Localized LAN device encryption required label.
  String get lanDeviceEncryptionRequired => isEnglish
      ? 'The peer does not support end-to-end encryption. The message was blocked.'
      : '对方不支持端到端加密，已拒绝发送。';
  String get lanDeviceConnecting => isEnglish ? 'Connecting…' : '连接中…';
  String get lanDeviceTerminate => isEnglish ? 'Terminate' : '终止';
  String get lanDevicePaired => isEnglish ? 'Paired' : '已配对';
  String get lanDeviceUnpaired => isEnglish ? 'Not paired' : '未配对';
  String get lanDeviceUnknown => isEnglish ? 'Unknown' : '未知';
  String get lanDeviceLastOnline => isEnglish ? 'Last came online' : '最近上线';
  String get lanDeviceUnpair => isEnglish ? 'Unpair' : '解除配对';
  String get lanDeviceUnpairTitle =>
      isEnglish ? 'Unpair this device?' : '解除设备配对？';
  String get lanDeviceUnpairHint => isEnglish
      ? 'The device can be discovered and paired again. Chat history will be kept.'
      : '设备仍可被重新发现和配对，聊天记录会保留。';
  String get lanDeviceUnpairFailed =>
      isEnglish ? 'Unable to unpair. Try again.' : '解除配对失败，请重试。';
}

/// Localized actions for foreground BLE discovery.
extension LanNearbyStrings on LanShareStrings {
  /// Both controls affect discovery only.
  String get localDiscovery => isEnglish ? 'Wi-Fi / LAN' : '局域网';

  /// Foreground visibility toggle.
  String get bluetoothDiscovery => isEnglish ? 'Bluetooth' : '蓝牙发现';

  /// Only suggest actions available in the current discovery state.
  String get nearbySearching =>
      isEnglish ? 'Looking for nearby devices' : '正在查找附近设备';

  /// Help the remote user opt in.
  String get nearbyOtherDevice => isEnglish
      ? 'Turn on Bluetooth discovery on the other device, too.'
      : '请在另一台设备上也开启蓝牙发现。';

  /// Explain how to recover after a LAN scan failure.
  String get localScanFailed =>
      isEnglish ? 'Check your network and try again.' : '请检查网络连接后重试。';

  /// Retry discovery on the current network.
  String get localRetry => isEnglish ? 'Rescan' : '重新搜索';

  /// Both forms of discovery are off.
  String get discoveryPaused => isEnglish
      ? 'Turn on Wi-Fi / LAN or Bluetooth to find devices.'
      : '开启局域网或蓝牙发现，查找附近设备。';

  /// No LAN results yet.
  String get localScanHint => isEnglish
      ? 'Join the same network, or try Bluetooth discovery.'
      : '请连接同一局域网，或尝试蓝牙发现。';

  /// Use platform names consistently for both discovery methods.
  String deviceNetworkLabel(String os, {String? ip}) {
    final platform = switch (os.toLowerCase()) {
      'ios' => 'iOS',
      'android' => 'Android',
      'windows' => 'Windows',
      'macos' => 'macOS',
      _ => os,
    };
    return ip == null ? '$platform · $nearbyOnly' : '$ip · $platform';
  }

  /// Localized last-seen metadata stays distinct from the live presence label.
  String deviceSeenLabel(String time) => '$lanDeviceLastOnline · $time';

  /// Does not imply reachability.
  String get nearbyOnly => isEnglish ? 'Nearby via Bluetooth' : '蓝牙发现';

  /// Explain visibility before enabling it and show the remaining time while active.
  String nearbyStatus(int seconds, bool starting) {
    if (starting) return isEnglish ? 'Starting Bluetooth…' : '正在开启蓝牙…';
    if (seconds > 0) {
      final time =
          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
      return isEnglish
          ? 'Visible for $time · Tap Bluetooth to stop'
          : '蓝牙可见 $time · 再次点按即可停止';
    }
    return isEnglish
        ? 'Bluetooth shares your name and local IP for 2 min.'
        : '蓝牙发现开启后，本机名称和 IP 可见 2 分钟。';
  }

  /// Map stable platform and endpoint outcomes to user actions.
  String nearbyProblem(NearbyIssue issue) => switch (issue) {
    NearbyIssue.disabled =>
      isEnglish ? 'Turn on Bluetooth and try again' : '请打开系统蓝牙后重试',
    NearbyIssue.denied =>
      isEnglish ? 'Allow nearby access in Settings' : '请在系统设置中允许访问附近设备',
    NearbyIssue.unsupported =>
      isEnglish ? 'Bluetooth LE unavailable' : '此设备不支持低功耗蓝牙',
    NearbyIssue.unreachable =>
      isEnglish
          ? 'Nearby but unreachable. Join the same Wi-Fi or hotspot and restart discovery.'
          : '设备在附近但网络不可达，请连接同一 Wi-Fi 或热点后重新搜索',
    NearbyIssue.conflict =>
      isEnglish
          ? 'Device identity mismatch. Connection blocked.'
          : '设备身份不匹配，已阻止连接',
    NearbyIssue.unavailable =>
      isEnglish ? 'Discovery unavailable. Try again.' : '附近发现暂不可用，请重试',
  };
}

/// Manual connection guidance and system-owned hotspot actions.
extension LanHotspotStrings on LanShareStrings {
  /// Secondary network action on the device list.
  String get hotspotShort => isEnglish ? 'Hotspot' : '热点';

  /// Network menu label.
  String get hotspotTitle => isEnglish ? 'Temporary hotspot' : '临时热点';

  /// Show active reservations without exposing their credentials.
  String get hotspotActive => isEnglish ? 'Hotspot on' : '热点已开启';

  /// No credentials are transmitted by Bluetooth discovery.
  String get hotspotJoin => isEnglish
      ? 'Start a hotspot on one device. Join it on the other device using Wi-Fi settings. Restart Bluetooth discovery on both devices.'
      : '一台设备开启热点，另一台通过系统 Wi-Fi 设置加入。连接后，双方重新开启蓝牙发现。';

  /// Explain connection disruption before changing networks.
  String get hotspotWarning => isEnglish
      ? 'Changing networks may interrupt SSH or file transfers. Every 10 min, the app closes the hotspot if no transfer is active.'
      : '切换网络可能中断 SSH 或文件传输。应用每 10 分钟检查一次，空闲时关闭热点。';

  /// Use the system path on unsupported radios.
  String get hotspotFailure => isEnglish
      ? 'Hotspot unavailable. Try system settings.'
      : '热点不可用，请尝试系统设置。';

  /// Show credentials only on demand.
  String hotspotReveal(bool visible) => visible
      ? (isEnglish ? 'Hide password' : '隐藏密码')
      : (isEnglish ? 'Show password' : '显示密码');

  /// Explicit confirmation for starting or releasing a hotspot.
  String hotspotAction(bool stop) => stop
      ? (isEnglish ? 'Stop hotspot' : '停止热点')
      : (isEnglish ? 'Create hotspot' : '创建热点');
}
