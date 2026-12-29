part of 'app_settings.dart';

abstract class _AppLanguageStrings {
  const _AppLanguageStrings(this.language);

  final AppLanguage language;

  /// Select English copy for the active locale.
  bool get _en => language == AppLanguage.en;
}

class AppStrings extends _AppLanguageStrings
    with
        _AppAboutClientStrings,
        _AppFilesAndAdministrationStrings,
        _AppNetworkTransferStrings,
        _AppFeatureSettingsStrings {
  const AppStrings(super.language);

  bool get isEnglish => _en;

  factory AppStrings.forLocale(Locale locale) =>
      AppStrings(locale.languageCode == 'en' ? AppLanguage.en : AppLanguage.zh);

  /// Localized terminal initialization failed label.
  String get terminalInitializationFailed =>
      _en ? 'Terminal module failed to initialize.' : '终端模块初始化失败。';

  /// Localized SFTP initialization failed label.
  String get sftpInitializationFailed =>
      _en ? 'SFTP module failed to initialize.' : 'SFTP 模块初始化失败。';

  /// Localized memory metric label.
  String get memoryMetric => _en ? 'Memory' : '内存';

  /// Localized credential cache minutes message.
  String credentialCacheMinutes(int minutes) =>
      _en ? '${minutes}m' : '$minutes 分钟';

  /// A previously active direct link is no longer available.
  String get inputSharingConnectionLost => _en
      ? 'Keyboard and mouse sharing disconnected. Check both devices and reconnect.'
      : '键鼠共享连接已断开，请检查两台设备的网络并重新连接。';

  /// The native input adapter closed while the session was active.
  String get inputSharingDesktopLost => _en
      ? 'Keyboard and mouse sharing stopped. Check displays and input permissions.'
      : '键鼠共享已停止，请检查显示器连接和系统输入权限。';

  /// The platform channel could no longer confirm the active session.
  String get inputSharingStatusLost => _en
      ? 'Keyboard and mouse sharing stopped responding. Try reconnecting.'
      : '键鼠共享无响应，已停止共享，请尝试重新连接。';

  String get appTitle => 'SSH Mobile';
  String get switchToChinese => '中文';
  String get switchToEnglish => 'EN';
  String get languageLabel => _en ? 'Language' : '语言';
  String get currentLanguageName => _en ? 'English' : '中文';
  String get defaultOption => _en ? 'Default' : '默认';
  String get switchToLightMode => _en ? 'Switch to light mode' : '切换到浅色主题';
  String get switchToDarkMode => _en ? 'Switch to dark mode' : '切换到深色主题';
  String get oledDarkMode => _en ? 'OLED Black Mode' : 'OLED 纯黑模式';
  String get colorPalette => _en ? 'App Color' : '应用配色';
  String get visualStyle => _en ? 'Visual Style' : '视觉风格';

  String get uiSystem => _en ? 'UI System' : '界面体系';
  String get uiSystemLegacy => _en ? 'Legacy' : '旧界面';
  String get uiSystemRedesigned => _en ? 'Redesigned' : '新界面';
  String get uiSystemHint => _en
      ? 'Cards, lists and toolbars switch to the new system. The old UI stays intact and you can switch back anytime.'
      : '卡片、列表与工具栏改用新体系；旧界面完整保留，可随时切回。';
  String get visualStyleStandard => _en ? 'Standard' : '标准';
  String get visualStyleLiquidGlass => _en ? 'Liquid Glass' : '液态玻璃';
  String get visualStyleLiquidGlassHint => _en
      ? 'Translucent surfaces and blur. May use more GPU on low-end devices.'
      : '通透表面与模糊效果，低端设备上可能更耗 GPU。';
  // 新卡片体系预览页（app_ui 新增的 AppCard 家族，与既有页面无关）。
  String get cardGallery => _en ? 'Card system preview' : '新卡片体系预览';
  String get cardGalleryHint => _en
      ? 'Uses only the new AppCard components; existing pages are untouched and all data here is fake.'
      : '只使用新增的 AppCard 组件，现有页面未改动，页面内全部是假数据。';
  String get cardGalleryTileHint => _en
      ? 'Tile - whole card is tappable: status rail, monospace endpoint, meta strip, action zone.'
      : '条目 tile：整块可点，左缘状态轨 + 等宽端点 + 元数据条 + 动作区。';
  String get cardGalleryGroupHint => _en
      ? 'Group - framed settings block; rows are split by hairlines instead of nested boxes.'
      : '分组 group：设置类容器，行用发丝线分隔，而不是再套一层盒子。';
  String get cardGalleryGroupSampleHint =>
      _en ? 'Rows share one height scale' : '行高与分隔线来自同一刻度';
  String get cardGalleryRowHint => _en ? 'metadata line' : '元信息行';
  String get cardGalleryPanelCaption => _en
      ? 'Panel - no outer box; hierarchy comes from the hairline under the header.'
      : '面板 panel：不画外框，层次靠 header 下的发丝线。';
  String get cardGalleryRowsHint => _en
      ? 'List - Surface + Row + Divider, the high-density shape for developer tools.'
      : '行 list：Surface + Row + Divider，开发者工具的高密度形态。';
  String get cardGalleryAtoms => _en ? 'Atoms' : '信息原子';
  String get cardGalleryAtomsHint => _en
      ? 'Status dot and endpoint replace the hand-copied pill recipes.'
      : '状态点与端点组件，取代各处手抄的状态胶囊配方。';
  String get cardGalleryCompareHint => _en
      ? 'Same content: legacy AppSectionCard (unchanged) versus the new AppCard.'
      : '同样的内容：旧 AppSectionCard（保持原样）与新 AppCard 对照。';
  String get cardGalleryLegacy => _en ? 'Legacy card' : '旧卡片（未改动）';
  String get cardGalleryNew => _en ? 'New card' : '新卡片';
  String get lastSample => _en ? 'Sampled' : '采样于';
  String get metaUptime => _en ? 'uptime' : '运行';
  String get metaLatency => _en ? 'latency' : '延迟';
  String get densityCompact => _en ? 'Compact' : '紧凑';
  String get densityRegular => _en ? 'Regular' : '标准';
  String get densityComfortable => _en ? 'Comfortable' : '宽松';
  String get statusIdle => _en ? 'Idle' : '空闲';
  String get statusConnecting => _en ? 'Connecting' : '连接中';
  String get statusConnected => _en ? 'Connected' : '已连接';
  String get statusWarning => _en ? 'Degraded' : '异常';
  String get statusError => _en ? 'Unreachable' : '不可达';
  String get paletteMonochrome => _en ? 'Monochrome' : '黑白灰';
  String get paletteIndigo => _en ? 'Indigo' : '靛蓝';
  String get paletteOcean => _en ? 'Ocean' : '海洋蓝';
  String get paletteEmerald => _en ? 'Emerald' : '翡翠绿';
  String get paletteRose => _en ? 'Rose' : '玫瑰红';
  String get paletteAmber => _en ? 'Amber' : '琥珀橙';
  String get terminalTheme => _en ? 'Terminal Theme' : '终端配色方案';
  String get customTerminalFont => _en ? 'Custom Terminal Font' : '自定义终端字体';
  String get customTerminalFontHint => _en
      ? 'System monospaced font family, e.g. Fira Code'
      : '系统已安装的等宽字体名称，如 Fira Code';

  /// 列出本地筛选支持的服务器字段。
  String get serverSearchHint =>
      _en ? 'Name, address, user or group' : '搜索名称、地址、用户或分组';

  /// 用于筛选结果为空的提示，区别于尚未添加服务器。
  String get serversNotFound => _en ? 'No matching servers' : '没有匹配的服务器';
  String get serverListLayout => _en ? 'Server List Layout' : '服务器列表布局';
  String get layoutList => _en ? 'List' : '列表';
  String get layoutGrid => _en ? 'Grid' : '网格';

  String get servers => _en ? 'Servers' : '服务器';
  String get server => _en ? 'Server' : '服务器';
  String get loadingServers => _en ? 'Loading servers...' : '正在加载服务器...';
  String get windows => _en ? 'Windows' : '窗口';
  String get window => _en ? 'Window' : '窗口';
  String get active => _en ? 'Active' : '活跃';
  String get performanceMonitor => _en ? 'Monitor' : '监控';
  String get monitor => performanceMonitor;
  String get admin => systemAdmin;
  String get logs => _en ? 'Logs' : '日志';
  String get cancel => _en ? 'Cancel' : '取消';
  String get create => _en ? 'Create' : '创建';
  String get save => _en ? 'Save' : '保存';
  String get saving => _en ? 'Saving...' : '保存中...';
  String get add => _en ? 'Add' : '添加';
  String get edit => _en ? 'Edit' : '编辑';
  String get delete => _en ? 'Delete' : '删除';
  String get close => _en ? 'Close' : '关闭';
  String get copy => _en ? 'Copy' : '复制';
  String get remove => _en ? 'Remove' : '删除';
  String get unknown => _en ? 'Unknown' : '未知';

  String get addConnection => _en ? 'Add connection' : '添加连接';
  String get verifyAndSave => _en ? 'Verify & Save' : '验证并保存';
  String get deleteRemoteEntryConfirmPrompt =>
      _en ? 'Type the exact name to confirm:' : '请输入完整名称确认：';
  String get deleteRemoteEntryConfirmLabel => _en ? 'Entry name' : '文件或目录名称';
  String get deleteRemoteEntryConfirmMismatch =>
      _en ? 'Name does not match.' : '名称不匹配。';
  String uploadFileTooLarge(String limit) =>
      _en ? 'File is larger than $limit' : '文件大小超过了 $limit';
  String get uploadFileNoAccess =>
      _en ? 'Unable to access file path on this platform.' : '此平台无法访问文件路径。';
  String get uploadCancelled => _en ? 'Upload cancelled' : '上传已取消';
  String downloadFileTooLarge(String limit) =>
      _en ? 'File is larger than $limit' : '文件大小超过了 $limit';
  String get downloadCancelled => _en ? 'Download cancelled' : '下载已取消';
  String uploadingFile(String name) => _en ? 'Uploading $name' : '正在上传 $name';
  String downloadingFile(String name) =>
      _en ? 'Downloading $name' : '正在下载 $name';
  String get editConnection => _en ? 'Edit connection' : '编辑连接';
  String get noConnections => _en ? 'No saved servers yet' : '还没有保存的服务器';
  String get addHint => _en
      ? 'Add a connection to start a secure SSH session.'
      : '添加连接，开始安全的 SSH 会话。';
  String get reorderServer => _en ? 'Reorder server' : '调整服务器顺序';
  String get noMonitoringData => _en ? 'No monitoring data' : '暂无监控数据';
  String get newWindow => _en ? 'New window' : '新建窗口';
  String connectingTo(String name) =>
      _en ? 'Connecting to $name' : '正在连接 $name';
  String get establishingConnection =>
      _en ? 'Establishing SSH connection...' : '正在建立 SSH 连接...';
  String get deleteConnectionTitle => _en ? 'Delete connection' : '删除连接';
  String deleteConnectionContent(String name) => _en
      ? 'Delete "$name"? Password and private key will also be removed.'
      : '确定删除 "$name" 吗？\n密码和私钥也会一并清除。';
  String get deleteConnectionConfirm => _en ? 'Delete' : '删除';

  String get connectionInfo => _en ? 'Connection' : '连接信息';
  String get basicInfo => _en ? 'Basic info' : '基本信息';
  String get authMethod => _en ? 'Authentication' : '认证方式';
  String get jumpHostOptional => _en ? 'Jump host (optional)' : '跳板机（可选）';
  String get advancedOptions => _en ? 'Advanced options' : '高级选项';
  String get connectionName => _en ? 'Connection name' : '连接名称';
  String get connectionNameHint => _en ? 'My server' : '我的服务器';
  String get enterConnectionName => _en ? 'Enter connection name' : '请输入连接名称';
  String get hostAddress => _en ? 'Host address' : '主机地址';
  String get hostAddressHint =>
      _en ? '192.168.1.1 or example.com' : '192.168.1.1 或 example.com';
  String get enterHostAddress => _en ? 'Enter host address' : '请输入主机地址';
  String get port => _en ? 'Port' : '端口';
  String get invalidPort => _en ? 'Invalid port' : '无效端口';
  String get username => _en ? 'Username' : '用户名';
  String get enterUsername => _en ? 'Enter username' : '请输入用户名';
  String get password => _en ? 'Password' : '密码';
  String get privateKey => _en ? 'Private key' : '私钥';
  String get privateKeyPassword => _en ? 'Private key + password' : '私钥+密码';
  String get passwordHint => _en ? 'Enter SSH password' : '输入 SSH 密码';
  String get showPassword => _en ? 'Show password' : '显示密码';
  String get hidePassword => _en ? 'Hide password' : '隐藏密码';
  String get passwordRequired =>
      _en ? 'Password authentication requires a password' : '密码认证需要输入密码';
  String get sshPrivateKey => _en ? 'SSH private key' : 'SSH 私钥';
  String get privateKeyRequired => _en
      ? 'Private key authentication requires a private key'
      : '私钥认证需要输入私钥内容';
  String get jumpHost => _en ? 'Jump host address' : '跳板机地址';
  String get jumpHostHint =>
      _en ? 'Optional (leave empty for direct)' : '可选，留空则直连';
  String get jumpPort => _en ? 'Jump host port' : '跳板机端口';
  String get jumpUsername => _en ? 'Jump host username' : '跳板机用户名';
  String get optional => _en ? 'Optional' : '可选';
  String get tmuxModeDescription => _en
      ? 'Auto-connect to tmux session matching the window name.'
      : '连接 SSH 后自动进入与当前窗口同名的 tmux 会话。';
  String get sshModeDescription =>
      _en ? 'Open a normal interactive SSH shell.' : '打开普通交互式 SSH shell。';
  String get tmuxAutoDeleteMinutes =>
      _en ? 'tmux auto-delete wait time (minutes)' : 'tmux 无连接自动删除等待时间（分钟）';
  String get tmuxAutoDeleteHelp => _en
      ? 'Unit: minutes. If nobody reconnects after disconnecting, the tmux session will be deleted after this time.'
      : '单位：分钟。断开后无人重新连接，超过该时间自动删除 tmux 会话。';
  String get minOneMinute => _en ? 'Minimum 1 minute' : '最少 1 分钟';
  String get max1440Minutes => _en ? 'Maximum 1440 minutes' : '最多 1440 分钟';
  String get keepAliveTitle => _en ? 'Keep connection in background' : '后台保持连接';
  String get keepAliveSubtitle => _en
      ? 'The app uses a background service and keep-alive to keep SSH connected when possible.'
      : '应用会通过后台服务和 keep-alive 尽量维持 SSH 连接。';
  String saveFailed(Object error) =>
      _en ? 'Save failed: $error' : '保存失败: $error';
  String get saveFailedGuidance => _en
      ? 'Please check the host address, port, username, password or private key, then save again.'
      : '请检查主机地址、端口、用户名、密码或私钥后重新保存。';
  String get paste => _en ? 'Paste' : '粘贴';
  String get serverSystem => _en ? 'Server system' : '服务器系统';
  String get windowsTmuxUnavailable => _en
      ? 'tmux requires a Linux/WSL connection with tmux installed.'
      : 'Windows OpenSSH 使用普通交互式 shell。tmux 只适用于 Linux/WSL 且服务器已安装 tmux 的场景。';
  String get windowsMonitoringDescription => _en
      ? 'PowerShell diagnostics monitor. Terminal uses plain SSH.'
      : 'Windows 监控会使用 PowerShell 诊断命令；终端模式固定为普通 SSH。';
  String get linuxMonitoringDescription => _en
      ? 'Default. Supports plain SSH and SSH + tmux.'
      : '默认选项。服务器安装 tmux 时支持普通 SSH 和 SSH + tmux。';
  String get saveWillCloseWindowsTitle =>
      _en ? 'Related windows will be closed' : '保存后将关闭相关窗口';
  String saveWillCloseWindowsContent(int count) => _en
      ? 'Saving closes $count active terminal ${count == 1 ? "window" : "windows"} to apply the connection changes.'
      : '当前配置有关联的 $count 个终端窗口。保存修改后，这些旧窗口会自动关闭，避免继续向旧 SSH 或旧 tmux 会话发送输入。';
  String get saveAndDisconnect => _en ? 'Save and disconnect' : '保存并断开';

  String get newTerminalWindow => _en ? 'New terminal window' : '新建终端窗口';
  String get windowName => _en ? 'Window name' : '窗口名称';
  String get enterWindowName => _en ? 'Enter window name' : '请输入窗口名称';
  String get duplicateWindowName =>
      _en ? 'Window name already exists' : '窗口名称已存在';

  String get terminalWindows => _en ? 'Terminal windows' : '终端窗口';
  String terminalWindowsOverview(int total, int connected, int attention) => _en
      ? '$total ${total == 1 ? "window" : "windows"} · $connected connected${attention > 0 ? " · $attention ${attention == 1 ? "needs" : "need"} attention" : ""}'
      : '$total 个窗口 · $connected 个已连接${attention > 0 ? " · $attention 个需处理" : ""}';
  String terminalWindowsForServer(int total, int connected) => _en
      ? '$total ${total == 1 ? "window" : "windows"} · $connected connected'
      : '$total 个窗口 · $connected 个已连接';
  String selectedWindows(int count) =>
      _en ? '$count selected' : '已选择 $count 个窗口';
  String selectedWindowsHint(int total) => _en
      ? 'Choose actions for the selected windows · $total total'
      : '对选中的窗口执行操作 · 共 $total 个';
  String selectedServers(int count) =>
      _en ? '$count selected' : '已选择 $count 台服务器';
  String viewAllTerminalWindows(int totalCount) => _en
      ? 'View all $totalCount ${totalCount == 1 ? "window" : "windows"}'
      : '查看全部 $totalCount 个窗口';
  String get exitSelection => _en ? 'Exit selection' : '退出选择';
  String get selectAll => _en ? 'Select all' : '全选';
  String get closeSelectedWindows => _en ? 'Close selected windows' : '关闭选中窗口';
  String get connectionHistory => _en ? 'Connection history' : '连接历史';
  String get noOpenWindows => _en ? 'No open terminal windows' : '暂无打开的终端窗口';
  String get openWindowsHint => _en
      ? 'Opened terminals will appear here after connecting to a server.'
      : '连接服务器后，打开的终端会显示在这里。';
  String get enterWindow => _en ? 'Enter window' : '进入窗口';
  String get renameTerminalWindow => _en ? 'Rename window' : '重命名窗口';
  String get windowActions => _en ? 'Window actions' : '窗口操作';
  String get closeWindow => _en ? 'Close window' : '关闭窗口';
  String get sessionMode => _en ? 'Mode' : '模式';
  String get tmuxSession => _en ? 'tmux' : 'tmux';
  String get plainSshSession => _en ? 'SSH' : 'SSH';
  String get createdAt => _en ? 'Created' : '创建';
  String get autoDestroy => _en ? 'Auto delete' : '销毁';
  String get memoryUsage => _en ? 'Memory' : '内存';
  String get notAvailable => _en ? 'N/A' : '不适用';
  String autoDestroyAfter(String duration) =>
      _en ? 'after disconnect: $duration' : '断开后 $duration';
  String autoDestroyAt(String time) => _en ? 'around $time' : '预计 $time';
  String durationMinutes(int minutes) => _en ? '$minutes min' : '$minutes 分钟';
  String durationSeconds(int seconds) => _en ? '$seconds sec' : '$seconds 秒';
  String get connected => _en ? 'Connected' : '已连接';
  String get connecting => _en ? 'Connecting' : '连接中';
  String get connectionError => _en ? 'Connection error' : '连接错误';
  String get disconnected => _en ? 'Disconnected' : '已断开';
  String closeWindowTitle(String name) =>
      _en ? 'Close "$name"?' : '确定关闭 "$name" 吗？';
  String get closeTerminalWindow => _en ? 'Close terminal window' : '关闭终端窗口';
  String get staleTmuxHint => _en
      ? 'If an abnormal tmux session remains on the server, run:'
      : '如果服务器上残留异常 tmux 会话，可手动执行：';
  String get copyCommand => _en ? 'Copy command' : '复制命令';
  String get copiedCleanupCommand =>
      _en ? 'Server cleanup command copied' : '已复制服务器清理命令';
  String closeSelectedContent(int count) => _en
      ? 'Close $count selected terminal ${count == 1 ? "window" : "windows"}?'
      : '确定关闭选中的 $count 个终端窗口吗？';

  String get developerLogs => _en ? 'Developer logs' : '开发日志';
  String get copyFilteredLogs => _en ? 'Copy filtered logs' : '复制当前筛选日志';
  String get clearLogs => _en ? 'Clear logs' : '清空日志';
  String get noLogs => _en ? 'No logs' : '暂无日志';
  String get noLogsForLevel => _en ? 'No logs for this level' : '当前等级暂无日志';
  String get copiedFilteredLogs => _en ? 'Filtered logs copied' : '已复制当前筛选日志';
  String get logsCleared => _en ? 'Logs cleared' : '已清空日志';
  String get copySingleLog => _en ? 'Copy this log' : '复制单条日志';
  String get expandFullLog => _en ? 'Tap to expand full log' : '点击展开完整日志';
  String get copiedSingleLog => _en ? 'Log copied' : '已复制单条日志';

  String get agentTraceTitle => _en ? 'Agent Trace' : 'Agent 执行轨迹';
  String get agentTraceLoadFailedTitle =>
      _en ? 'Failed to load trace' : '无法加载执行轨迹';
  String get agentTraceLoadFailedMessage =>
      _en ? 'Trace data could not be loaded. Try again.' : '无法读取执行轨迹数据，请重试。';
  String get agentTraceOverview => _en ? 'Overview' : '执行概览';
  String agentTraceEventCount(int count) =>
      _en ? '$count events' : '$count 个事件';
  String get agentTraceNoMatchingTitle =>
      _en ? 'No matching events' : '没有匹配的事件';
  String get agentTraceNoMatchingMessage =>
      _en ? 'No events match this filter.' : '当前筛选条件下没有事件。';
  String get agentTraceEmptyTitle =>
      _en ? 'No persisted trace events found for this run.' : '未找到本次运行保存的执行轨迹。';
  String get agentTraceFilterAll => _en ? 'All' : '全部';
  String get agentTraceFilterTools => _en ? 'Tools' : '工具';
  String get agentTraceFilterApprovals => _en ? 'Approvals' : '审批';
  String get agentTraceFilterBlocked => _en ? 'Blocked' : '已拦截';
  String get agentTraceFilterErrors => _en ? 'Errors' : '错误';
  String get agentTraceMetricStatus => _en ? 'Status' : '状态';
  String get agentTraceMetricRun => _en ? 'Run' : '运行 ID';
  String get agentTraceMetricModel => _en ? 'Model' : '模型';
  String get agentTraceMetricHelper => _en ? 'Helper' : '辅助模型';
  String get agentTraceMetricAudit => _en ? 'Audit' : '审计模型';
  String get agentTraceMetricElapsed => _en ? 'Elapsed' : '耗时';
  String get agentTraceMetricPrompt => _en ? 'Prompt' : '输入 Token';
  String get agentTraceMetricCompletion => _en ? 'Completion' : '输出 Token';
  String get agentTraceMetricTotal => _en ? 'Total' : '总 Token';
  String get agentTraceMetricTools => _en ? 'Tools' : '工具调用';
  String get agentTraceMetricCacheHits => _en ? 'Cache hits' : '缓存命中';
  String get agentTraceMetricDedupBlocked => _en ? 'Dedup blocked' : '去重拦截';
  String get agentTraceMetricApprovals => _en ? 'Approvals' : '审批';
  String get agentTraceMetricApproved => _en ? 'Approved' : '已批准';
  String get agentTraceMetricAudits => _en ? 'Audits' : '安全审计';
  String get agentTraceMetricHelperFanout => _en ? 'Helper fanout' : '辅助 Agent';
  String get agentTraceSelectedTools => _en ? 'Selected tools' : '已选工具';
  String get agentTraceMemorySources => _en ? 'Memory sources' : '记忆来源';
  String get agentTraceFinalReason => _en ? 'Final reason' : '最终原因';
  String get agentTraceCopyRaw => _en ? 'Copy raw' : '复制原始内容';
  String get agentTraceCopied => _en ? 'Trace content copied' : '已复制轨迹原始内容';
  String get agentTraceTruncated => _en ? 'truncated' : '已截断';
  String get agentTraceStatusSuccess => _en ? 'Success' : '成功';
  String get agentTraceStatusFailed => _en ? 'Failed' : '失败';
  String get agentRunCompleted => _en ? 'Run completed' : '运行完成';
  String get agentRunNeedsAttention => _en ? 'Run needs attention' : '运行需处理';
  String agentRunTools(int count) =>
      _en ? '$count ${count == 1 ? 'tool' : 'tools'}' : '$count 个工具';
  String agentRunApprovals(int approved, int total) =>
      _en ? '$approved/$total approvals' : '$approved/$total 次审批';
  String agentRunBlocked(int count) => _en ? '$count blocked' : '$count 次阻断';
  String get agentTraceOutcomeCancelled => _en ? 'Cancelled by user' : '用户已取消';
  String get agentTraceOutcomeModelError =>
      _en ? 'Model request failed' : '模型请求失败';
  String get agentTraceOutcomeToolError =>
      _en ? 'Tool execution failed' : '工具执行失败';
  String get agentTraceOutcomeApprovalRejected =>
      _en ? 'User rejected approval' : '用户拒绝审批';
  String get agentTraceOutcomeApprovalUnavailable =>
      _en ? 'Approval UI unavailable' : '审批界面不可用';
  String get agentTraceOutcomeBudgetAuditRejected =>
      _en ? 'Tool budget audit rejected' : '工具预算审计未通过';
  String get agentTraceOutcomeLoopGuardBlocked =>
      _en ? 'Tool loop guard blocked execution' : '工具循环保护已拦截执行';
  String get agentTraceOutcomePlanModeBlocked =>
      _en ? 'Plan Mode blocked execution' : '规划模式已拦截执行';
  String get agentTraceOutcomePlanExecutionBlocked =>
      _en ? 'Plan execution gate blocked execution' : '计划执行门禁已拦截执行';
  String get agentTraceOutcomeAgentLoopStopped =>
      _en ? 'Agent loop stopped' : 'Agent 循环已停止';
  String get agentTraceOutcomeUnknown =>
      _en ? 'Run ended with an unknown result' : '运行结果未知';

  String agentTraceOutcomeLabel(String value) {
    switch (value.trim()) {
      case 'success':
      case 'completed':
        return agentTraceStatusSuccess;
      case 'cancelled':
        return agentTraceOutcomeCancelled;
      case 'modelError':
        return agentTraceOutcomeModelError;
      case 'toolError':
        return agentTraceOutcomeToolError;
      case 'approvalRejected':
        return agentTraceOutcomeApprovalRejected;
      case 'approvalUnavailable':
        return agentTraceOutcomeApprovalUnavailable;
      case 'budgetAuditRejected':
        return agentTraceOutcomeBudgetAuditRejected;
      case 'loopGuardBlocked':
        return agentTraceOutcomeLoopGuardBlocked;
      case 'planModeBlocked':
        return agentTraceOutcomePlanModeBlocked;
      case 'planExecutionBlocked':
        return agentTraceOutcomePlanExecutionBlocked;
      case 'agentLoopStopped':
        return agentTraceOutcomeAgentLoopStopped;
      default:
        return agentTraceOutcomeUnknown;
    }
  }

  String get connectionHistoryHint => _en
      ? 'History of terminal sessions and tmux cleanups.'
      : '查看最近的终端会话、连接结果和 tmux 清理命令。';
  String connectionHistoryCount(int count) => _en
      ? '$count recent ${count == 1 ? "session" : "sessions"}'
      : '最近 $count 条会话记录';
  String get loadingConnectionHistory =>
      _en ? 'Loading connection history…' : '正在加载连接历史…';
  String get connectionHistoryLoadFailed =>
      _en ? 'Could not load connection history' : '无法加载连接历史';
  String get connectionHistoryLoadFailedHint =>
      _en ? 'Unable to read session history. Retry.' : '暂时无法读取已保存的会话记录，请重试。';
  String get noConnectionHistory =>
      _en ? 'No connection history yet' : '暂无连接历史';
  String get noConnectionHistoryHint => _en
      ? 'Recent terminal sessions will appear here.'
      : '最近打开的终端会话及其连接状态会显示在这里。';
  String historyUpdatedAt(String time) => _en ? 'Updated $time' : '更新于 $time';
  String get deleteHistoryRecord => _en ? 'Delete history record' : '删除历史记录';
  String get deleteHistoryRecordFailed => _en
      ? 'Could not delete this history record. Try again.'
      : '无法删除这条历史记录，请重试。';
  String get copyCleanupCommandFailed =>
      _en ? 'Could not copy the cleanup command. Try again.' : '无法复制清理命令，请重试。';

  String get backgroundConnectionSettings => _en ? 'Background access' : '后台运行';
  String get enableBackgroundPermission =>
      _en ? 'Keep SSH connected in the background' : '让 SSH 在后台保持连接';
  String get backgroundPermissionGuide => _en
      ? 'Android battery optimization may drop connections. Configure background access to keep SSH alive.'
      : 'Android 可能会为了省电暂停后台网络。请检查以下设置，减少 SSH 会话和文件传输意外断开的情况。';
  String get backgroundChecklistTitle => _en ? 'Recommended settings' : '建议设置';
  String get allowBackgroundActivity =>
      _en ? 'Allow background activity' : '允许后台活动';
  String get allowNotifications => _en ? 'Allow notifications' : '允许发送通知';
  String get relaxBatteryRestrictions =>
      _en ? 'Remove battery restrictions' : '放宽电池限制';
  String get adjustPowerLimit => _en ? 'Review battery settings' : '检查电池设置';
  String get openAppSettings => _en ? 'Open app settings' : '打开应用设置';
  String get settings => _en ? 'Settings' : '设置';
  String get backgroundGuideNote => _en
      ? 'Settings vary by device. Unresolved battery limits will prompt on next launch.'
      : '不同设备的设置名称可能不同。你可以暂时继续；如果限制仍然存在，下次启动时会再次提醒。';
  String get enterApp => _en ? 'Continue for now' : '暂时继续';
  String get continueToApp => _en ? 'Continue to app' : '进入应用';
  String get powerLimitExempt =>
      _en ? 'Battery restrictions are relaxed' : '已放宽电池限制';
  String get powerLimitUnknown =>
      _en ? 'Battery restriction status needs review' : '需要检查电池限制状态';
}
