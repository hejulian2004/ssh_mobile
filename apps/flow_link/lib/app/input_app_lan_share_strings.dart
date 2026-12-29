// LanShareStrings overrides shared by Flow Link's pairing and LAN UI widgets.

import 'package:feature_lan_share/feature_lan_share.dart';

/// Supplies bilingual [LanShareStrings] copy mixed into `InputAppStrings`.
mixin InputAppLanShareStrings implements LanShareStrings {
  /// App window title reused by [lanShare].
  String get appTitle;

  /// True when the active bundle resolves to English.
  @override
  bool get isEnglish;

  /// Label for accepting an incoming request.
  @override
  String get accept => isEnglish ? 'Accept' : '接受';

  /// Label for cancelling a dialog or pending action.
  @override
  String get cancel => isEnglish ? 'Cancel' : '取消';

  /// Label for closing a dialog or notice.
  @override
  String get close => isEnglish ? 'Close' : '关闭';

  /// Status text indicating an active connection.
  @override
  String get connected => isEnglish ? 'Connected' : '已连接';

  /// Label for copying content to the clipboard.
  @override
  String get copy => isEnglish ? 'Copy' : '复制';

  /// Status text indicating no active connection.
  @override
  String get disconnected => isEnglish ? 'Disconnected' : '已断开';

  /// Label for a destructive delete action.
  @override
  String get delete => isEnglish ? 'Delete' : '删除';

  /// Confirmation prompt for deleting an item.
  @override
  String get deleteConnectionConfirm => isEnglish ? 'Confirm delete?' : '确认删除？';

  /// Notice shown when external preview content is blocked.
  @override
  String get externalPreviewContentBlocked =>
      isEnglish ? 'External content blocked.' : '已拦截外部内容。';

  /// Title shown when file preview rendering fails.
  @override
  String get filePreviewRenderFailed =>
      isEnglish ? 'Preview unavailable' : '无法预览';

  /// Hint shown when file preview rendering fails.
  @override
  String get filePreviewRenderFailedHint =>
      isEnglish ? 'Try again later.' : '请稍后重试。';

  /// Title shown when file preview hits a resource limit.
  @override
  String get filePreviewResourceLimit =>
      isEnglish ? 'Preview limit reached' : '预览超出限制';

  /// Hint shown when file preview hits a resource limit.
  @override
  String get filePreviewResourceLimitHint =>
      isEnglish ? 'File exceeds preview bounds.' : '文件超过预览限制。';

  /// Title shown when a file is too large to preview.
  @override
  String get filePreviewTooLarge => isEnglish ? 'File too large' : '文件过大';

  /// Hint stating the maximum preview size in bytes.
  @override
  String filePreviewTooLargeHint(int maxBytes) =>
      isEnglish ? 'Max preview size: $maxBytes bytes.' : '最大预览大小：$maxBytes 字节。';

  /// Field label for an IP address or hostname.
  @override
  String get hostAddress => isEnglish ? 'IP address' : 'IP 地址';

  /// Title shown when HTML preview is unavailable.
  @override
  String get htmlPreviewUnavailable =>
      isEnglish ? 'HTML preview unavailable' : '不支持 HTML 预览';

  /// Hint noting previews are disabled in Flow Link.
  @override
  String get htmlPreviewUnavailableHint =>
      isEnglish ? 'Preview is disabled in this app.' : '当前应用已禁用预览。';

  /// Label representing an image preview.
  @override
  String get imagePreviewLabel => isEnglish ? 'Image' : '图片';

  /// Validation error for an out-of-range or malformed port.
  @override
  String get invalidPort => isEnglish ? 'Invalid port' : '端口无效';

  /// Loading placeholder for file preview content.
  @override
  String get loadingFilePreview => isEnglish ? 'Loading…' : '加载中…';

  /// Overflow tooltip for additional actions.
  @override
  String get moreActions => isEnglish ? 'More' : '更多';

  /// Formats an incoming transfer summary line.
  @override
  String networkIncomingTransferDescription(
    String senderId,
    String fileName,
    String fileSize,
  ) => '$senderId: $fileName ($fileSize)';

  /// Dialog title for an incoming direct transfer prompt.
  @override
  String get networkIncomingTransferTitle =>
      isEnglish ? 'Incoming transfer' : '收到传输请求';

  /// Field label for a network port.
  @override
  String get port => isEnglish ? 'Port' : '端口';

  /// Label for rejecting an incoming request.
  @override
  String get reject => isEnglish ? 'Reject' : '拒绝';

  /// Label for retrying a failed operation.
  @override
  String get retry => isEnglish ? 'Retry' : '重试';

  /// Label for saving edits.
  @override
  String get save => isEnglish ? 'Save' : '保存';

  /// Fallback label for an unknown value.
  @override
  String get unknown => isEnglish ? 'Unknown' : '未知';

  /// Label for an unsupported preview type.
  @override
  String get unsupportedPreview => isEnglish ? 'Unsupported preview' : '不支持预览';

  /// Title shown when preview functionality is disabled.
  @override
  String get unsupportedPreviewTitle =>
      isEnglish ? 'Preview disabled' : '预览已禁用';

  /// Notice requesting camera permission.
  @override
  String get lanCameraPermission =>
      isEnglish ? 'Camera permission required' : '需要相机权限';

  /// Label for the local device display name.
  @override
  String get lanDeviceAlias => isEnglish ? 'Device name' : '设备名称';

  /// Label for the local device identifier.
  @override
  String get lanDeviceId => isEnglish ? 'Device ID' : '设备 ID';

  /// Label for notification permission.
  @override
  String get lanNotificationPermission =>
      isEnglish ? 'Notification permission' : '通知权限';

  /// Generic permissions heading.
  @override
  String get lanPermissions => isEnglish ? 'Permissions' : '权限';

  /// Action clearing relay configuration.
  @override
  String get lanRelayClear => isEnglish ? 'Clear' : '清除';

  /// Action connecting to a relay server.
  @override
  String get lanRelayConnect => isEnglish ? 'Connect' : '连接';

  /// Status text while connecting to a relay server.
  @override
  String get lanRelayConnecting => isEnglish ? 'Connecting…' : '连接中…';

  /// Action disconnecting from a relay server.
  @override
  String get lanRelayDisconnect => isEnglish ? 'Disconnect' : '断开';

  /// Notice indicating relay enrollment is required.
  @override
  String get lanRelayEnrollmentRequired =>
      isEnglish ? 'Relay enrollment required' : '需要先注册中继';

  /// Field label for a relay enrollment token.
  @override
  String get lanRelayEnrollmentToken => isEnglish ? 'Enrollment token' : '注册令牌';

  /// Input hint for a relay enrollment token.
  @override
  String get lanRelayEnrollmentTokenHint => isEnglish ? 'Enter token' : '请输入令牌';

  /// Error message when relay connection fails.
  @override
  String get lanRelayFailed => isEnglish ? 'Relay failed' : '中继连接失败';

  /// Label for a relay server endpoint.
  @override
  String get lanRelayServer => isEnglish ? 'Relay server' : '中继服务器';

  /// Label for a direct LAN route.
  @override
  String get lanRouteDirect => isEnglish ? 'Direct' : '直连';

  /// Label for a relayed route.
  @override
  String get lanRouteRelay => isEnglish ? 'Relay' : '中继';

  /// Label for an unknown route type.
  @override
  String get lanRouteUnknown => isEnglish ? 'Unknown' : '未知';

  /// Feature label reusing [appTitle].
  @override
  String get lanShare => appTitle;

  /// Unused chat input hint kept empty in Flow Link.
  @override
  String get lanShareChatInputHint => '';

  /// Unused clear-chat action kept empty in Flow Link.
  @override
  String get lanShareClearChatHistory => '';

  /// Label for clipboard sharing.
  @override
  String get lanShareClipboard => isEnglish ? 'Clipboard' : '剪贴板';

  /// Action copying all items.
  @override
  String get lanShareCopyAll => isEnglish ? 'Copy all' : '复制全部';

  /// Action deleting a message item.
  @override
  String get lanShareDeleteMessage => isEnglish ? 'Delete' : '删除';

  /// Heading for the LAN device list.
  @override
  String get lanShareDeviceList => isEnglish ? 'Devices' : '设备列表';

  /// Hint shown when a paired computer is offline.
  @override
  String get lanShareDeviceOfflineHint =>
      isEnglish ? 'This computer is currently offline.' : '该电脑当前离线。';

  /// Unused drag-drop hint kept empty in Flow Link.
  @override
  String get lanShareDragDropHint => '';

  /// Action exporting items.
  @override
  String get lanShareExport => isEnglish ? 'Export' : '导出';

  /// Status tag for an expired shared file.
  @override
  String get lanShareFileExpired => isEnglish ? 'Expired' : '已过期';

  /// Confirm button text for unpairing a device.
  @override
  String get lanShareForgetConfirm => isEnglish ? 'Unpair' : '取消配对';

  /// Confirmation dialog body for revoking a paired computer.
  @override
  String get lanShareForgetConfirmMessage => isEnglish
      ? 'Remove pairing and revoke keyboard & mouse authorization for this computer?'
      : '确定取消配对并撤销这台电脑的键鼠共享授权吗？';

  /// Menu label to unpair a trusted device.
  @override
  String get lanShareForgetDevice => isEnglish ? 'Unpair device' : '取消配对';

  /// Error text when LAN receiver initialization fails.
  @override
  String get lanShareInitializationFailed =>
      isEnglish ? 'Initialization failed.' : '初始化失败。';

  /// Error text when a manual peer address cannot be parsed.
  @override
  String get lanShareInvalidAddress => isEnglish ? 'Invalid address' : '地址无效';

  /// Error text when multiple local candidate addresses exist.
  @override
  String get lanShareAddressAmbiguous =>
      isEnglish ? 'Multiple local addresses found' : '检测到多个本机地址';

  /// Error text when no local address is available.
  @override
  String get lanShareAddressUnavailable =>
      isEnglish ? 'Local address unavailable' : '无可用本机地址';

  /// Error text when a saved local address override is stale.
  @override
  String get lanShareAddressOverrideStale =>
      isEnglish ? 'Saved address is unavailable' : '已保存地址不可用';

  /// Empty-state heading when no peers are paired or discovered.
  @override
  String get lanShareNoDevices => isEnglish ? 'No computers found' : '暂未发现电脑';

  /// Empty-state hint prompting scan or manual pairing.
  @override
  String get lanShareNoDevicesRefreshHint =>
      isEnglish ? 'Tap scan or add manually.' : '点击重新扫描或手动添加。';

  /// Unused history placeholder kept empty in Flow Link.
  @override
  String get lanShareNoHistory => '';

  /// Status badge for an offline device.
  @override
  String get lanShareOffline => isEnglish ? 'Offline' : '离线';

  /// Hint prompting re-pairing for an offline device.
  @override
  String get lanShareOfflineReauthHint =>
      isEnglish ? 'Re-pair required' : '需要重新配对';

  /// Status badge for an online device.
  @override
  String get lanShareOnline => isEnglish ? 'Online' : '在线';

  /// Unused browser action kept empty in Flow Link.
  @override
  String get lanShareOpenBrowser => '';

  /// Generic failure message when an action has no peer detail.
  @override
  String get lanShareFailed => isEnglish ? 'Action failed' : '操作失败';

  /// Error message when pairing PIN codes differ.
  @override
  String get lanSharePinMismatch => isEnglish ? 'PIN mismatch' : '配对码不匹配';

  /// Title for PIN-based pairing.
  @override
  String get lanSharePinPairing => isEnglish ? 'PIN pairing' : '配对码配对';

  /// Instruction asking the user to verify matching PINs.
  @override
  String get lanSharePinPrompt => isEnglish
      ? 'Confirm the matching PIN on both computers.'
      : '请在两台电脑上核对一致的配对码。';

  /// Discovery status while scanning the local network.
  @override
  String get lanShareRadarHint =>
      isEnglish ? 'Scanning local network…' : '正在扫描局域网…';

  /// Discovery status while scanning is paused.
  @override
  String get lanShareRadarStoppedHint =>
      isEnglish ? 'Discovery paused' : '已暂停扫描';

  /// Action label to re-pair with an existing device.
  @override
  String get lanShareReauthenticate => isEnglish ? 'Re-pair' : '重新配对';

  /// Action label to recall a sent item.
  @override
  String get lanShareRecall => isEnglish ? 'Recall' : '撤回';

  /// Status text for a recalled item.
  @override
  String get lanShareRecalled => isEnglish ? 'Recalled' : '已撤回';

  /// Unused downloads toast kept empty in Flow Link.
  @override
  String get lanShareSavedToDownloads => '';

  /// Unused gallery toast kept empty in Flow Link.
  @override
  String get lanShareSavedToGallery => '';

  /// Error message when saving fails.
  @override
  String get lanShareSaveFailed => isEnglish ? 'Save failed' : '保存失败';

  /// Button label to scan for nearby computers.
  @override
  String get lanShareScan => isEnglish ? 'Scan' : '扫描';

  /// Progress text shown while scanning.
  @override
  String get lanShareScanning => isEnglish ? 'Scanning…' : '扫描中…';

  /// Action label to add or scan a computer.
  @override
  String get lanShareScanOrAdd => isEnglish ? 'Add computer' : '添加电脑';

  /// Unused QR-scan label kept empty in Flow Link.
  @override
  String get lanShareScanQrCode => '';

  /// Unused file-picker label kept empty in Flow Link.
  @override
  String get lanShareSelectFile => '';

  /// Unused image-picker label kept empty in Flow Link.
  @override
  String get lanShareSelectImage => '';

  /// Unused selection-copy label kept empty in Flow Link.
  @override
  String get lanShareSelectToCopy => '';

  /// Unused video-picker label kept empty in Flow Link.
  @override
  String get lanShareSelectVideo => '';

  /// Unused send-nearby label kept empty in Flow Link.
  @override
  String get lanShareSendToNearby => '';

  /// Navigation label for Flow Link settings.
  @override
  String get lanShareSettings => isEnglish ? 'Settings' : '设置';

  /// Unused transfer-history label kept empty in Flow Link.
  @override
  String get lanShareTransferHistory => '';

  /// Unused Web Share label kept empty in Flow Link.
  @override
  String get lanShareWebShare => '';

  /// Unused Web Share hint kept empty in Flow Link.
  @override
  String get lanShareWebShareHint => '';
}
