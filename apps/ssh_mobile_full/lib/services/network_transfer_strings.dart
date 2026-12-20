// Client support for network transfer strings.
part of 'app_settings.dart';

mixin _AppNetworkTransferStrings on _AppLanguageStrings {
  /// Desktop input transport selection and system pairing requirements.
  String get inputRouteTitle =>
      _en ? 'Keyboard & mouse connection' : '键鼠共享连接优先级';

  /// Explains both fallback directions before enabling a new transport.
  String get inputRouteHint => _en
      ? 'Enable Bluetooth sharing here on both computers. Use “Pair and connect via Bluetooth” in Keyboard and mouse to choose a computer. If the preferred connection fails, the other is tried. Applies next time.'
      : '两端都选择支持蓝牙的模式。可在键鼠共享页点“蓝牙配对并连接”选择电脑。首选方式连不上时会尝试另一种，下次连接生效。';

  /// Name of a saved route preference.
  String inputRouteLabel(InputSharingRoute route) => switch (route) {
    InputSharingRoute.bluetoothFirst => _en ? 'Bluetooth first' : '蓝牙优先',
    InputSharingRoute.lanFirst => _en ? 'LAN first' : '局域网优先',
    InputSharingRoute.lanOnly => _en ? 'LAN only' : '仅局域网',
  };

  /// Localized screen sharing label.
  String get screenSharing => _en ? 'Screen sharing' : '屏幕共享';

  /// Localized start screen sharing label.
  String get startScreenSharing => _en ? 'Start sharing' : '开始共享';

  /// Localized screen sharing stopped label.
  String get screenSharingStopped => _en ? 'Screen sharing stopped' : '屏幕共享已停止';

  /// Localized incoming screen share label.
  String get incomingScreenShare =>
      _en ? 'Incoming screen-share request' : '收到屏幕共享请求';

  /// Localized accept screen share label.
  String get acceptScreenShare => _en ? 'Accept' : '接受';

  /// Localized reject screen share label.
  String get rejectScreenShare => _en ? 'Reject' : '拒绝';

  /// Localized remote video unavailable label.
  String get remoteVideoUnavailable =>
      _en ? 'Remote video surface unavailable.' : '远程视频画面不可用。';

  /// Localized screen sharing unavailable message.
  String screenSharingUnavailable(String code) =>
      _en ? 'Screen sharing unavailable ($code).' : '屏幕共享不可用（$code）。';

  /// Localized screen share offer message.
  String screenShareOffer(String peer) =>
      _en ? 'Peer $peer wants to share a screen.' : '设备 $peer 请求共享屏幕。';

  /// Shared title for the navigation item and Share page.
  String get lanShare => _en ? 'Share' : '分享';

  /// Localized network incoming transfer title.
  String get networkIncomingTransferTitle =>
      _en ? 'Incoming network transfer' : '收到网络传输请求';

  /// Localized network incoming transfer description message.
  String networkIncomingTransferDescription(
    String senderId,
    String fileName,
    String fileSize,
  ) => _en
      ? '$senderId wants to send “$fileName” ($fileSize). Accept this file?'
      : '设备 $senderId 希望发送“$fileName”（$fileSize）。是否接收？';

  /// Localized accept label.
  String get accept => _en ? 'Accept' : '接收';

  /// Localized reject label.
  String get reject => _en ? 'Reject' : '拒绝';

  /// Localized clear label.
  String get clear => _en ? 'Clear' : '清空';

  /// Localized LAN share scan label.
  String get lanShareScan => _en ? 'Scan for nearby devices' : '扫描附近设备';

  /// Localized LAN share scanning label.
  String get lanShareScanning =>
      _en ? 'Scanning for nearby devices' : '正在扫描附近设备';

  /// Localized LAN share radar hint.
  String get lanShareRadarHint =>
      _en ? 'Scanning nearby devices...' : '正在雷达扫描附近设备…';

  /// Localized LAN share radar stopped hint.
  String get lanShareRadarStoppedHint => _en ? 'Scanning paused' : '扫描已暂停';

  /// Localized LAN share no devices label.
  String get lanShareNoDevices => _en ? 'No nearby devices found' : '未找到附近设备';

  /// Localized LAN share no devices refresh hint.
  String get lanShareNoDevicesRefreshHint => _en
      ? 'No devices found. Tap refresh icon to scan again.'
      : '未找到附近设备，请点击右上角图标重新刷新';

  /// Localized LAN share initialization failed label.
  String get lanShareInitializationFailed =>
      _en ? 'Share failed to initialize.' : '分享初始化失败。';

  /// Localized LAN share web share label.
  String get lanShareWebShare => _en ? 'Web Share' : '网页快传';

  /// Localized LAN share web share hint.
  String get lanShareWebShareHint => _en
      ? 'Scan QR code from any browser to transfer files'
      : '无须安装 App，任意浏览器扫码即可收发文件';

  /// Localized LAN share PIN pairing label.
  String get lanSharePinPairing => _en ? 'PIN Verification' : 'PIN 码安全配对';

  /// Localized LAN share PIN prompt label.
  String get lanSharePinPrompt => _en
      ? 'Enter the 6-digit PIN shown on target device:'
      : '请输入目标设备上显示的 6 位 PIN 码：';

  /// Localized LAN share PIN mismatch label.
  String get lanSharePinMismatch => _en ? 'Incorrect PIN code' : 'PIN 码不正确';

  /// Localized LAN share PIN locked label.
  String get lanSharePinLocked =>
      _en ? 'Too many failed attempts. Try again in 30s.' : '失败次数过多，请 30 秒后再试';

  /// Localized LAN share trust device label.
  String get lanShareTrustDevice => _en ? 'Trust this device' : '信任此设备';

  /// Localized LAN share trusted label.
  String get lanShareTrusted => _en ? 'Trusted' : '已信任';

  /// Localized LAN share send clipboard label.
  String get lanShareSendClipboard => _en ? 'Send Clipboard' : '发送剪贴板';

  /// Localized LAN share send files label.
  String get lanShareSendFiles => _en ? 'Send Files' : '发送文件';

  /// Localized LAN share select image label.
  String get lanShareSelectImage => _en ? 'Select Image' : '选择图片';

  /// Localized LAN share select video label.
  String get lanShareSelectVideo => _en ? 'Select Video' : '选择视频';

  /// Localized LAN share select file label.
  String get lanShareSelectFile => _en ? 'Select File' : '选择文件';

  /// Localized LAN share clipboard label.
  String get lanShareClipboard => _en ? 'Clipboard' : '粘贴板';

  /// Localized LAN share send folder label.
  String get lanShareSendFolder => _en ? 'Send Folder' : '发送文件夹';

  /// Localized LAN share send text label.
  String get lanShareSendText => _en ? 'Send Text' : '发送文本';

  /// Localized LAN share sending label.
  String get lanShareSending => _en ? 'Sending...' : '正在发送…';

  /// Localized LAN share receiving label.
  String get lanShareReceiving => _en ? 'Receiving...' : '正在接收…';

  /// Localized LAN share completed label.
  String get lanShareCompleted => _en ? 'Completed' : '已完成';

  /// Localized LAN share failed label.
  String get lanShareFailed => _en ? 'Failed' : '失败';

  /// Localized LAN share cancelled label.
  String get lanShareCancelled => _en ? 'Cancelled' : '已取消';

  /// Localized LAN share recall label.
  String get lanShareRecall => _en ? 'Recall' : '撤回';

  /// Localized LAN share recalled label.
  String get lanShareRecalled => _en ? 'Recalled' : '已撤回';

  /// Localized LAN share recall success label.
  String get lanShareRecallSuccess => _en ? 'Transfer recalled' : '消息已撤回';

  /// Localized LAN share saved to gallery label.
  String get lanShareSavedToGallery =>
      _en ? 'Saved to Photo Gallery' : '已保存至系统相册';

  /// Localized LAN share saved to downloads label.
  String get lanShareSavedToDownloads =>
      _en ? 'Saved to Downloads' : '已保存至下载目录';

  /// Localized LAN share save failed label.
  String get lanShareSaveFailed => _en ? 'Failed to save file' : '保存文件失败';

  /// Localized LAN share open browser label.
  String get lanShareOpenBrowser => _en ? 'Open Link' : '打开链接';

  /// Localized LAN share connect server label.
  String get lanShareConnectServer => _en ? 'Connect Server' : '一键连接服务器';

  /// Localized LAN share copy text label.
  String get lanShareCopyText => _en ? 'Copy Text' : '复制文本';

  /// Localized LAN share copy all label.
  String get lanShareCopyAll => _en ? 'Copy All' : '全文复制';

  /// Localized LAN share select to copy label.
  String get lanShareSelectToCopy => _en ? 'Select to Copy' : '选择复制';

  /// Localized LAN share send to nearby label.
  String get lanShareSendToNearby => _en ? 'Send to nearby device' : '发送至附近设备';

  /// Localized LAN share transfer history label.
  String get lanShareTransferHistory => _en ? 'Transfer History' : '传输历史';

  /// Localized LAN share no history label.
  String get lanShareNoHistory => _en ? 'No transfer history yet' : '暂无传输历史';

  /// Localized LAN share clear history label.
  String get lanShareClearHistory => _en ? 'Clear History' : '清空历史';

  /// Localized LAN share file expired label.
  String get lanShareFileExpired =>
      _en ? 'Expired (Auto-deleted after 7 days)' : '已过期 (7天自动销毁)';

  /// Localized LAN share drag drop hint.
  String get lanShareDragDropHint =>
      _en ? 'Drop files or folders here to send' : '拖拽文件或文件夹到此处直接发送';

  /// Localized LAN share storage full label.
  String get lanShareStorageFull =>
      _en ? 'Insufficient disk space' : '磁盘剩余空间不足';

  /// Localized LAN share export label.
  String get lanShareExport => _en ? 'Save to Device' : '保存到本地';

  /// Localized LAN share offline label.
  String get lanShareOffline => _en ? 'Offline' : '离线';

  /// Localized LAN share online label.
  String get lanShareOnline => _en ? 'Online' : '在线';

  /// Localized LAN share device offline hint.
  String get lanShareDeviceOfflineHint => _en
      ? 'Device is offline. You can view history, but cannot send new messages.'
      : '设备处于离线状态，可查看历史记录，但无法发送新消息。';

  /// Localized LAN share clear chat history label.
  String get lanShareClearChatHistory => _en ? 'Clear Chat History' : '清空聊天记录';

  /// Localized LAN share forget device label.
  String get lanShareForgetDevice => _en ? 'Forget Device' : '忘记设备';

  /// Localized LAN share forget confirm label.
  String get lanShareForgetConfirm => _en ? 'Unpair Device' : '解除配对';

  /// Localized LAN share forget confirm message.
  String get lanShareForgetConfirmMessage => _en
      ? 'Unpairing prevents sending new messages until re-authenticated. History is kept.'
      : '解除配对后将无法发消息直到重新认证。历史记录会保留。';

  /// Localized LAN share reauthenticate label.
  String get lanShareReauthenticate => _en ? 'Re-authenticate' : '重新发起认证';

  /// Localized LAN share offline reauth hint.
  String get lanShareOfflineReauthHint =>
      _en ? 'Offline. Re-authenticate when online.' : '对方已离线，恢复在线后可重新认证。';

  /// Localized LAN share delete message.
  String get lanShareDeleteMessage => _en ? 'Delete Message' : '删除消息';

  /// Localized LAN share chat input hint.
  String get lanShareChatInputHint => _en ? 'Type a message...' : '输入消息...';

  /// Localized LAN share message summary recalled label.
  String get lanShareMessageSummaryRecalled => _en ? '[Recalled]' : '[已撤回]';

  /// Localized LAN share message summary image label.
  String get lanShareMessageSummaryImage => _en ? '[Image]' : '[图片]';

  /// Localized LAN share message summary video label.
  String get lanShareMessageSummaryVideo => _en ? '[Video]' : '[视频]';

  /// Localized LAN share message summary audio label.
  String get lanShareMessageSummaryAudio => _en ? '[Audio]' : '[音频]';

  /// Localized LAN share message summary file label.
  String get lanShareMessageSummaryFile => _en ? '[File]' : '[文件]';

  /// Localized LAN share scan or add label.
  String get lanShareScanOrAdd => _en ? 'Scan/Add Device' : '扫码/手动添加';

  /// Localized LAN share manual connect label.
  String get lanShareManualConnect => _en ? 'Manual Connection' : '手动输入 IP 连接';

  /// Localized LAN share input IP port label.
  String get lanShareInputIpPort => _en
      ? 'Enter IP:Port (e.g. 192.168.1.100:53317)'
      : '输入 IP:端口 (例如 192.168.1.100:53317)';

  /// Localized LAN share connect label.
  String get lanShareConnect => _en ? 'Connect' : '连接';

  /// Localized LAN share scan QR code label.
  String get lanShareScanQrCode => _en ? 'Scan QR Code' : '扫码连接';

  /// Localized LAN share invalid address label.
  String get lanShareInvalidAddress => _en ? 'Invalid IP address' : '无效的 IP 地址';

  /// Localized LAN share address ambiguous label.
  String get lanShareAddressAmbiguous => _en
      ? 'Multiple LAN addresses are available. Select one manually.'
      : '检测到多个局域网地址，请手动选择。';

  /// Localized LAN share address unavailable label.
  String get lanShareAddressUnavailable =>
      _en ? 'No usable LAN address is currently available.' : '当前没有可用的局域网地址。';

  /// Localized LAN share address override stale label.
  String get lanShareAddressOverrideStale => _en
      ? 'The selected IP is no longer assigned to this device.'
      : '所选 IP 已不属于本机网络接口，请重新选择。';

  /// Localized LAN share camera permission denied label.
  String get lanShareCameraPermissionDenied =>
      _en ? 'Camera permission denied' : '无法访问相机，请授予相机权限';

  /// Localized LAN share device list label.
  String get lanShareDeviceList => _en ? 'Devices' : '设备列表';

  /// Localized LAN share settings label.
  String get lanShareSettings => _en ? 'Share Settings' : '分享设置';

  /// Localized LAN device alias label.
  String get lanDeviceAlias => _en ? 'Device alias / name' : '设备昵称 / 名称';

  /// Localized LAN device ID label.
  String get lanDeviceId => _en ? 'Persistent device identifier' : '固定设备标识符';

  /// Localized LAN relay server label.
  String get lanRelayServer => _en ? 'Public relay server' : '公网中继服务器';

  /// Localized LAN relay clear label.
  String get lanRelayClear => _en ? 'Clear enrollment' : '清除注册';

  /// Localized LAN relay connect label.
  String get lanRelayConnect => _en ? 'Connect' : '连接';

  /// Localized LAN relay connecting label.
  String get lanRelayConnecting => _en ? 'Connecting…' : '连接中…';

  /// Localized LAN relay disconnect label.
  String get lanRelayDisconnect => _en ? 'Disconnect' : '断开连接';

  /// Localized LAN relay enrollment required label.
  String get lanRelayEnrollmentRequired => _en ? 'Enrollment required' : '需要注册';

  /// Localized LAN relay enrollment token label.
  String get lanRelayEnrollmentToken =>
      _en ? 'Temporary enrollment token' : '临时注册 Token';

  /// Localized LAN relay enrollment token hint.
  String get lanRelayEnrollmentTokenHint =>
      _en ? 'Required for first enrollment; never saved' : '首次注册需要；不会保存';

  /// Localized LAN relay failed label.
  String get lanRelayFailed => _en ? 'Connection failed' : '连接失败';

  /// Localized LAN route direct label.
  String get lanRouteDirect => _en ? 'Direct' : '直连';

  /// Localized LAN route relay label.
  String get lanRouteRelay => _en ? 'Relay' : '中继';

  /// Localized LAN route unknown label.
  String get lanRouteUnknown => _en ? 'Route pending' : '路线待定';

  /// Localized LAN permissions label.
  String get lanPermissions => _en ? 'Permissions' : '权限';

  /// Localized LAN notification permission label.
  String get lanNotificationPermission =>
      _en ? 'Background notification permission' : '后台通知权限';

  /// Localized LAN camera permission label.
  String get lanCameraPermission =>
      _en ? 'Camera permission (scan QR code)' : '相机权限（扫描二维码）';

  /// Localized SFTP label.
  String get sftp => _en ? 'SFTP' : 'SFTP';

  /// Localized SFTP servers label.
  String get sftpServers => _en ? 'SFTP servers' : 'SFTP 服务器';

  /// Localized collapse server list label.
  String get collapseServerList => _en ? 'Collapse server list' : '折叠服务器列表';

  /// Localized expand server list label.
  String get expandServerList => _en ? 'Expand server list' : '展开服务器列表';

  /// Localized SFTP empty title.
  String get sftpEmptyTitle =>
      _en ? 'Select a server for SFTP' : '选择服务器使用 SFTP';

  /// Localized SFTP empty hint.
  String get sftpEmptyHint => _en
      ? 'Browse remote files using saved SSH connections.'
      : '桌面端和移动端使用同一套 SSH 连接来浏览远程文件。';

  /// Localized parent directory label.
  String get parentDirectory => _en ? 'Parent directory' : '上级目录';

  /// Localized path history label.
  String get pathHistory => _en ? 'Path history' : '路径记录';

  /// Localized input path label.
  String get inputPath => _en ? 'Input path' : '输入路径';

  /// Localized recent paths label.
  String get recentPaths => _en ? 'Recent paths' : '最近路径';

  /// Localized favorite paths label.
  String get favoritePaths => _en ? 'Favorite paths' : '收藏路径';

  /// Localized add favorite path label.
  String get addFavoritePath => _en ? 'Add favorite path' : '收藏当前路径';

  /// Localized remove favorite path label.
  String get removeFavoritePath => _en ? 'Remove favorite path' : '取消收藏路径';

  /// Localized no recent paths label.
  String get noRecentPaths => _en ? 'No recent paths' : '暂无最近路径';

  /// Localized no favorite paths label.
  String get noFavoritePaths => _en ? 'No favorite paths' : '暂无收藏路径';

  /// Ask Finder to reload the registered directory.
  String get refresh => _en ? 'Refresh' : '刷新';

  /// Localized retry label.
  String get retry => _en ? 'Retry' : '重试';

  /// Localized disconnect label.
  String get disconnect => _en ? 'Disconnect' : '断开连接';

  /// Localized empty directory label.
  String get emptyDirectory => _en ? 'This directory is empty' : '当前目录为空';

  /// Localized empty directory hint.
  String get emptyDirectoryHint =>
      _en ? 'Upload files or navigate to another path.' : '可以上传文件，或打开其他远程路径。';

  /// Localized loading directory label.
  String get loadingDirectory =>
      _en ? 'Loading remote directory…' : '正在加载远程目录…';

  /// Localized directory load failed label.
  String get directoryLoadFailed =>
      _en ? 'Could not load this directory' : '无法加载此目录';

  /// Localized directory load failed hint.
  String get directoryLoadFailedHint => _en
      ? 'Check the SFTP connection and permissions, then try again.'
      : '请检查 SFTP 连接和目录权限，然后重试。';

  /// Localized open path label.
  String get openPath => _en ? 'Open path' : '打开路径';

  /// Localized entry actions message.
  String entryActions(String name) => _en ? 'Actions for $name' : '$name 的操作';

  /// Localized path history load failed label.
  String get pathHistoryLoadFailed =>
      _en ? 'Could not load path history' : '无法加载路径记录';

  /// Localized path history load failed hint.
  String get pathHistoryLoadFailedHint => _en
      ? 'Recent and favorite paths could not be read. Try again.'
      : '无法读取最近路径和收藏路径，请重试。';
}
