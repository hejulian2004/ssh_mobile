// Client support for files and administration strings.
part of 'app_settings.dart';

mixin _AppFilesAndAdministrationStrings on _AppLanguageStrings {
  /// Localized directory label.
  String get directory => _en ? 'Directory' : '文件夹';

  /// Localized upload file label.
  String get uploadFile => _en ? 'Upload file' : '上传文件';

  /// Localized upload complete label.
  String get uploadComplete => _en ? 'Upload complete' : '上传完成';

  /// Localized upload failed message.
  String uploadFailed(Object error) =>
      _en ? 'Upload failed: $error' : '上传失败：$error';

  /// Localized view file label.
  String get viewFile => _en ? 'View file' : '查看文件';

  /// Localized preview label.
  String get preview => _en ? 'Preview' : '预览';

  /// Localized source label.
  String get source => _en ? 'Source' : '源码';

  /// Localized preview mode label.
  String get previewMode => _en ? 'Preview mode' : '预览模式';

  /// Localized loading file preview label.
  String get loadingFilePreview => _en ? 'Loading file preview…' : '正在加载文件预览…';

  /// Localized file preview load failed label.
  String get filePreviewLoadFailed =>
      _en ? 'Could not load this preview' : '无法加载此文件预览';

  /// Localized file preview load failed hint.
  String get filePreviewLoadFailedHint => _en
      ? 'Check the SFTP connection and file permissions, then try again.'
      : '请检查 SFTP 连接和文件权限，然后重试。';

  /// Localized file preview too large label.
  String get filePreviewTooLarge =>
      _en ? 'This file is too large to preview' : '文件过大，无法预览';

  /// Localized file preview too large hint message.
  String filePreviewTooLargeHint(int maxBytes) {
    final limit = _fileSizeLimitLabel(maxBytes);
    return _en
        ? 'File exceeds $limit preview limit. Return and download file.'
        : '安全预览上限为 $limit。请返回文件列表，下载后再查看。';
  }

  /// Localized file preview resource limit label.
  String get filePreviewResourceLimit =>
      _en ? 'This file is too complex to preview safely' : '文件复杂度过高，无法安全预览';

  /// Localized file preview resource limit hint.
  String get filePreviewResourceLimitHint => _en
      ? 'Complexity exceeds in-app rendering budget. Download to view.'
      : '图片尺寸或动画复杂度超出应用内渲染预算。请下载后使用其他应用查看。';

  /// Localized close preview label.
  String get closePreview => _en ? 'Back to files' : '返回文件列表';

  /// Localized file preview render failed label.
  String get filePreviewRenderFailed =>
      _en ? 'Could not display this preview' : '无法显示此文件预览';

  /// Localized file preview render failed hint.
  String get filePreviewRenderFailedHint => _en
      ? 'The file may be damaged or use an unsupported format. Try loading it again.'
      : '文件可能已损坏或使用了不支持的格式，请重新加载。';

  /// Localized unsupported preview title.
  String get unsupportedPreviewTitle => _en ? 'No preview available' : '暂不支持预览';

  /// Localized unsupported preview label.
  String get unsupportedPreview => _en
      ? 'Unsupported preview file type. Download to open.'
      : '暂不支持预览这种文件类型。可以下载后用其他应用打开。';

  /// Localized HTML preview unavailable label.
  String get htmlPreviewUnavailable =>
      _en ? 'HTML preview is unavailable here' : '当前平台无法渲染 HTML';

  /// Localized HTML preview unavailable hint.
  String get htmlPreviewUnavailableHint => _en
      ? 'Rendered HTML preview is available on Android, iOS, and macOS. You can still inspect the source safely.'
      : 'HTML 渲染预览支持 Android、iOS 和 macOS；你仍可安全查看源码。';

  /// Localized PDF preview unavailable label.
  String get pdfPreviewUnavailable =>
      _en ? 'Remote PDF preview is disabled' : '已禁用远程 PDF 预览';

  /// Localized PDF preview unavailable hint.
  String get pdfPreviewUnavailableHint => _en
      ? 'Download PDF to open in a trusted reader.'
      : '为避免在应用内解析不受信任的文档，请下载后使用可信的 PDF 阅读器打开。';

  /// Localized view source label.
  String get viewSource => _en ? 'View source' : '查看源码';

  /// Localized external preview content blocked label.
  String get externalPreviewContentBlocked =>
      _en ? 'External preview content is blocked' : '已阻止预览中的外部内容';

  /// Localized preview kind image label.
  String get previewKindImage => _en ? 'Image' : '图片';

  /// Localized preview kind PDF label.
  String get previewKindPdf => _en ? 'PDF document' : 'PDF 文档';

  /// Localized preview kind markdown label.
  String get previewKindMarkdown => _en ? 'Markdown' : 'Markdown';

  /// Localized preview kind HTML label.
  String get previewKindHtml => _en ? 'HTML document' : 'HTML 文档';

  /// Localized preview kind text label.
  String get previewKindText => _en ? 'Text file' : '文本文件';

  /// Localized preview kind unsupported label.
  String get previewKindUnsupported => _en ? 'File' : '文件';

  /// Localized preview file details message.
  String previewFileDetails(String kind, String size) => '$kind · $size';

  /// Localized image preview label.
  String get imagePreviewLabel => _en ? 'Image preview' : '图片预览';

  /// Localized HTML preview label.
  String get htmlPreviewLabel => _en ? 'HTML preview' : 'HTML 预览';

  /// Localized zoom out label.
  String get zoomOut => _en ? 'Zoom out' : '缩小';

  /// Localized zoom in label.
  String get zoomIn => _en ? 'Zoom in' : '放大';

  /// Localized reset zoom label.
  String get resetZoom => _en ? 'Reset zoom' : '重置缩放';

  /// Localized image zoom level message.
  String imageZoomLevel(int percent) => _en ? 'Zoom $percent%' : '缩放 $percent%';

  /// Localized download file label.
  String get downloadFile => _en ? 'Download file' : '下载文件';

  /// Localized download complete label.
  String get downloadComplete => _en ? 'Download complete' : '下载完成';

  /// Localized download failed message.
  String downloadFailed(Object error) =>
      _en ? 'Download failed: $error' : '下载失败：$error';

  /// Localized delete remote entry label.
  String get deleteRemoteEntry => _en ? 'Delete remote entry' : '删除远程项目';

  /// Localized delete remote entry content message.
  String deleteRemoteEntryContent(String name) =>
      _en ? 'Delete "$name" from the server?' : '从服务器删除 "$name"？';

  /// Localized delete complete label.
  String get deleteComplete => _en ? 'Deleted' : '已删除';

  /// Localized edit remote file message.
  String editRemoteFile(String name) => _en ? 'Edit "$name"' : '编辑 "$name"';

  /// Localized remote file content label.
  String get remoteFileContent => _en ? 'Remote file content' : '远程文件内容';

  /// Localized loading remote file label.
  String get loadingRemoteFile => _en ? 'Loading remote file…' : '正在加载远程文件…';

  /// Localized remote file open failed label.
  String get remoteFileOpenFailed =>
      _en ? 'Could not open this file' : '无法打开此文件';

  /// Localized remote file open failed hint.
  String get remoteFileOpenFailedHint => _en
      ? 'Check the SFTP connection and file permissions, then try again.'
      : '请检查 SFTP 连接和文件权限，然后重试。';

  /// Localized open editor failed message.
  String openEditorFailed(Object error) =>
      _en ? 'Unable to open editor: $error' : '无法打开编辑器：$error';

  /// Localized save complete label.
  String get saveComplete => _en ? 'Saved' : '已保存';

  /// Localized save remote file label.
  String get saveRemoteFile => _en ? 'Save remote file' : '保存远程文件';

  /// Localized saving remote file label.
  String get savingRemoteFile => _en ? 'Saving remote file…' : '正在保存远程文件…';

  /// Localized remote file save failed label.
  String get remoteFileSaveFailed => _en
      ? 'Could not save this file. Check the connection and try again.'
      : '无法保存此文件，请检查连接后重试。';

  /// Localized remote file too large message.
  String remoteFileTooLarge(int maxBytes) {
    final limit = _fileSizeLimitLabel(maxBytes);
    return _en
        ? 'This file is larger than the $limit edit limit. Reduce its content before saving.'
        : '文件内容超过 $limit 的编辑上限，请缩减内容后再保存。';
  }

  /// Localized file size limit label.
  String _fileSizeLimitLabel(int maxBytes) {
    const bytesPerMegabyte = 1024 * 1024;
    return maxBytes >= bytesPerMegabyte
        ? '${(maxBytes / bytesPerMegabyte).toStringAsFixed(maxBytes % bytesPerMegabyte == 0 ? 0 : 1)} MB'
        : '${(maxBytes / 1024).ceil()} KB';
  }

  /// Localized remote file new changes remain label.
  String get remoteFileNewChangesRemain => _en
      ? 'Earlier changes were saved. New edits are still unsaved.'
      : '先前修改已保存，新的编辑仍未保存。';

  /// Localized remote file path label.
  String get remoteFilePath => _en ? 'Remote path' : '远程路径';

  /// Localized remote file saved label.
  String get remoteFileSaved => _en ? 'All changes saved' : '所有修改均已保存';

  /// Localized remote file unsaved label.
  String get remoteFileUnsaved => _en ? 'Unsaved changes' : '有未保存的修改';

  /// Localized editor controls label.
  String get editorControls => _en ? 'Editor controls' : '编辑器控制';

  /// Localized editor font size label.
  String get editorFontSize => _en ? 'Font size' : '字号';

  /// Localized font size value message.
  String fontSizeValue(int value) => _en ? 'Font size $value' : '字号 $value';

  /// Localized smaller font label.
  String get smallerFont => _en ? 'Smaller font' : '缩小字号';

  /// Localized larger font label.
  String get largerFont => _en ? 'Larger font' : '放大字号';

  /// Localized enable line wrap label.
  String get enableLineWrap => _en ? 'Enable line wrap' : '开启自动换行';

  /// Localized disable line wrap label.
  String get disableLineWrap => _en ? 'Disable line wrap' : '关闭自动换行';

  /// Localized discard changes title.
  String get discardChangesTitle => _en ? 'Discard changes?' : '放弃修改？';

  /// Localized discard changes content label.
  String get discardChangesContent =>
      _en ? 'File has unsaved changes. Exit anyway?' : '当前文件有未保存的修改，确定不保存并离开吗？';

  /// Localized discard label.
  String get discard => _en ? 'Discard' : '放弃';

  /// Localized connection failed message.
  String connectionFailed(String message) =>
      _en ? 'Connection failed: $message' : '连接失败：$message';

  /// Localized tmux missing hint message.
  String tmuxMissingHint(String text) => _en
      ? 'Connection failed: $text\nPlease install tmux manually on the server and try again.'
      : '连接失败：$text\n请先在服务器上手动安装 tmux 后再重试。';

  /// Localized system admin label.
  String get systemAdmin => _en ? 'Admin' : '系统管理';

  /// Localized select connected server label.
  String get selectConnectedServer =>
      _en ? 'Select a connected server' : '选择已连接的服务器';

  /// Localized no connected servers label.
  String get noConnectedServers =>
      _en ? 'No active server connections' : '暂无活跃的服务器连接';

  /// Localized root required msg label.
  String get rootRequiredMsg => _en
      ? 'This page requires root privileges. Currently you are not logged in as root.'
      : '此功能需要 root 权限。当前登录账户不是 root 权限。';

  /// Localized non linux msg label.
  String get nonLinuxMsg => _en
      ? 'Only Linux servers are supported for system admin tools.'
      : '系统管理工具目前仅支持 Linux 服务器。';

  /// Localized active sessions label.
  String get activeSessions => _en ? 'Active Sessions' : '活动会话';

  /// Localized user accounts label.
  String get userAccounts => _en ? 'User Accounts' : '用户账号';

  /// Localized system services label.
  String get systemServices => _en ? 'Services' : '系统服务';

  /// Localized listening ports label.
  String get listeningPorts => _en ? 'Ports' : '监听端口';

  /// Localized applications label.
  String get applications => _en ? 'Applications' : '应用/进程';

  /// Localized system power label.
  String get systemPower => _en ? 'Power' : '系统电源';

  /// Localized lock user label.
  String get lockUser => _en ? 'Lock User' : '禁用账号';

  /// Localized unlock user label.
  String get unlockUser => _en ? 'Unlock User' : '启用账号';

  /// Localized status locked label.
  String get statusLocked => _en ? 'Locked' : '已禁用';

  /// Localized change password label.
  String get changePassword => _en ? 'Change Password' : '修改密码';

  /// Localized view home dir label.
  String get viewHomeDir => _en ? 'Home Directory' : '主目录文件';

  /// Localized usage stats label.
  String get usageStats => _en ? 'Resource Usage' : '资源占用';

  /// Localized storage used label.
  String get storageUsed => _en ? 'Storage Used' : '存储空间';

  /// Localized memory used label.
  String get memoryUsed => _en ? 'Memory Used' : '内存占用';

  /// Localized active processes label.
  String get activeProcesses => _en ? 'Active Processes' : '活跃进程';

  /// Localized change password title.
  String get changePasswordTitle => _en ? 'Change Password' : '修改用户密码';

  /// Localized enter new password label.
  String get enterNewPassword => _en ? 'Enter new password' : '输入新密码';

  /// Localized password changed success label.
  String get passwordChangedSuccess =>
      _en ? 'Password updated successfully' : '密码更新成功';

  /// Localized action confirm label.
  String get actionConfirm => _en ? 'Are you sure?' : '确定要执行此操作吗？';

  /// Localized service start label.
  String get serviceStart => _en ? 'Start' : '启动';

  /// Localized service stop label.
  String get serviceStop => _en ? 'Stop' : '停止';

  /// Localized service restart label.
  String get serviceRestart => _en ? 'Restart' : '重启';

  /// Localized service enable label.
  String get serviceEnable => _en ? 'Enable' : '启用';

  /// Localized service disable label.
  String get serviceDisable => _en ? 'Disable' : '禁用';

  /// Localized reboot server label.
  String get rebootServer => _en ? 'Reboot Server' : '重启服务器';

  /// Localized shutdown server label.
  String get shutdownServer => _en ? 'Shutdown Server' : '关闭服务器';

  /// Localized power confirm content label.
  String get powerConfirmContent => _en
      ? 'Are you absolutely sure? This will disconnect your terminal session and perform the operation.'
      : '你确定要执行此操作吗？这将断开所有的终端会话并执行此动作。';

  /// Localized create user label.
  String get createUser => _en ? 'Create User' : '新建账号';

  /// Localized grant sudo label.
  String get grantSudo => _en ? 'Grant Admin (Sudo)' : '授予管理员权限 (Sudo)';

  /// Localized revoke sudo label.
  String get revokeSudo => _en ? 'Revoke Admin (Sudo)' : '取消管理员权限 (Sudo)';

  /// Localized login shell label.
  String get loginShell => _en ? 'Login Shell' : '登录 Shell';

  /// Localized user created success label.
  String get userCreatedSuccess =>
      _en ? 'User account created successfully' : '用户账号创建成功';

  /// Localized sudo status label.
  String get sudoStatus => _en ? 'Privilege Level' : '特权级别';

  /// Localized normal user label.
  String get normalUser => _en ? 'Normal User' : '普通用户';

  /// Localized administrator label.
  String get administrator => _en ? 'Administrator' : '管理员 (sudo/wheel)';

  /// Localized refresh all label.
  String get refreshAll => _en ? 'Refresh All' : '刷新全部';

  /// Localized verifying privilege label.
  String get verifyingPrivilege =>
      _en ? 'Connecting and verifying privilege level...' : '正在连接并验证权限级别...';

  /// Localized reconnect as root msg label.
  String get reconnectAsRootMsg => _en
      ? 'Please reconnect as "root" user or with administrative authorization.'
      : '请以 root 账户重新连接，或确保连接的账户拥有完整的管理员权限。';

  /// Localized system om admin label.
  String get systemOmAdmin => _en ? 'System O&M Administration' : '系统运维管理';

  /// Localized admin root access label.
  String get adminRootAccess => _en ? 'Root access' : 'Root 权限';

  /// Localized admin snapshot access label.
  String get adminSnapshotAccess => _en ? 'Snapshot access' : '快照访问';

  /// Localized admin connection failed label.
  String get adminConnectionFailed => _en ? 'Connection failed' : '连接失败';

  /// Localized admin select server label.
  String get adminSelectServer => _en ? 'Select a server' : '选择服务器';

  /// Localized admin linux management hint.
  String get adminLinuxManagementHint => _en
      ? 'Account, session, and power controls require a Linux server with root access.'
      : '账户、会话和电源操作需要已取得 Root 权限的 Linux 服务器。';

  /// Localized admin connect as root label.
  String get adminConnectAsRoot => _en ? 'Connect as Root' : '以 Root 连接';

  /// Localized select server to manage label.
  String get selectServerToManage => _en
      ? 'Select a server from the list to connect and manage local accounts, services, ports, and power status.'
      : '请从列表中选择服务器进行连接，以管理本地账户、系统服务、监听端口和电源状态。';

  /// Localized back to home label.
  String get backToHome => _en ? 'Back to Home' : '返回主目录';

  /// Localized system power hint.
  String get systemPowerHint => _en
      ? 'Reboot or power down the remote server. Authenticated as root.'
      : '远程服务器系统控制，将直接向系统发送硬件关机或重启指令。';

  /// Localized confirm label.
  String get confirm => _en ? 'Confirm' : '确定';

  /// Localized search service label.
  String get searchService => _en ? 'Search service...' : '搜索服务...';

  /// Localized search port label.
  String get searchPort => _en ? 'Search port/service...' : '搜索端口/服务...';

  /// Localized search sessions label.
  String get searchSessions => _en ? 'Search sessions...' : '搜索会话...';

  /// Localized search accounts label.
  String get searchAccounts => _en ? 'Search accounts...' : '搜索账户...';

  /// Localized kill session label.
  String get killSession => _en ? 'Kill Session' : '断开会话';

  /// Localized kill action label.
  String get killAction => _en ? 'Disconnect' : '断开';

  /// Localized kill session confirm message.
  String killSessionConfirm(String username, String tty) => _en
      ? 'Kill the active session of user "$username" on TTY "$tty"?'
      : '确定要强行断开用户 "$username" 在终端 "$tty" 的会话吗？';

  /// Localized om servers label.
  String get omServers => _en ? 'O&M Servers' : '运维服务器';

  /// Localized not connected label.
  String get notConnected => _en ? 'Not Connected' : '未连接';

  /// Localized connecting ellipsis label.
  String get connectingEllipsis => _en ? 'Connecting...' : '连接中...';
}
