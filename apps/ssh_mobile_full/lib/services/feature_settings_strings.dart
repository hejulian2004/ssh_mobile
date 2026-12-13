part of 'app_settings.dart';

mixin _AppFeatureSettingsStrings on _AppLanguageStrings {
  // AI chat
  String get newChat => _en ? 'New chat' : '新对话';
  String get branch => _en ? 'Branch' : '分支';
  String get executeApprovedPlan =>
      _en ? 'Execute the approved plan.' : '执行已批准的计划。';
  String get copyReply => _en ? 'Copy reply' : '复制回复';
  String get selectAndCopy => _en ? 'Select and copy' : '选择复制';
  String get editAndResend => _en ? 'Edit and resend' : '编辑并重发';
  String get regenerate => _en ? 'Regenerate' : '重新生成';
  String get createBranch => _en ? 'Create branch' : '创建分支';
  String get continue_ => _en ? 'Continue' : '继续生成';
  String get replyCopied => _en ? 'Reply copied' : '已复制回复';
  String get copyAll => _en ? 'Copy all' : '复制全文';

  // Settings and feature configuration
  /// 设置中进入模型和执行环境配置的入口名称。
  String get aiAndAgent => _en ? 'AI & Agent' : 'AI 与 Agent';

  /// 解释该入口可以调整模型与 Agent 的运行环境。
  String get aiAndAgentHint =>
      _en ? 'Model, API key and cloud gateway' : '模型、API 密钥与云端网关';

  /// 用于打开当前客户端的版本信息。
  String get aboutClient => _en ? 'About SSH Mobile' : '关于 SSH Mobile';

  String get appearance => _en ? 'Appearance' : '外观';
  String get toolsAndAutomation => _en ? 'Tools & Automation' : '工具与自动化';
  String get aiSkillsHint => _en
      ? 'Manage custom AI prompts, workflows, and references'
      : '管理自定义 AI 提示词、工作流及规则说明';
  String get mcpServer => _en ? 'MCP Server' : 'MCP Server';
  String get mcpServerHint => _en
      ? 'Streamable HTTP server for CLI agent integrations.'
      : '供 Codex、Claude Code、Gemini CLI 使用的本地 Streamable HTTP 端点。';
  String get mcpHost => _en ? 'Host' : '主机';
  String get mcpPort => _en ? 'Port' : '端口';
  String get mcpServerToken => _en ? 'Token' : 'Token';
  String get mcpClientConfiguration => _en ? 'Client configuration' : '客户端配置';
  String get mcpCheckPort => _en ? 'Check port' : '检查端口';
  String get mcpRestart => _en ? 'Restart Server' : '重启 MCP Server';
  String get mcpRegenerateToken => _en ? 'Regenerate Token' : '重新生成 Token';
  String get mcpCopyCodex => _en ? 'Copy Codex' : '复制 Codex 配置';
  String get mcpCopyClaude => _en ? 'Copy Claude' : '复制 Claude 命令';
  String get mcpCopyGemini => _en ? 'Copy Gemini' : '复制 Gemini 配置';
  String get mcpApprovalMode =>
      _en ? 'External MCP approval mode' : '外部 MCP 审核模式';
  String get mcpReviewConfiguredTools =>
      _en ? 'Dangerous operations require review' : '危险操作二次审核';
  String get mcpReviewConfiguredToolsHint => _en
      ? 'Tools selected in the Local MCP Console enter the SSH Mobile approval queue when a call is risky.'
      : '在本地 MCP 控制台选中的 Tool，在本次调用确实有风险时进入 SSH Mobile 审批队列。';
  String get mcpTrustedAgent =>
      _en ? 'Full access (trusted Agent)' : '完整权限（信任 Agent）';
  String get mcpTrustedAgentHint => _en
      ? 'Selected exposed tools execute without interactive SSH Mobile review.'
      : '在本地 MCP 控制台选中的对外 Tool 不再进入 SSH Mobile 的交互式二次审核。';
  String get mcpTrustedAgentActive =>
      _en ? 'Automatic execution enabled' : '已启用自动执行';
  String get mcpTrustedAgentActiveHint => _en
      ? 'This setting applies immediately to new external MCP calls.'
      : '此设置立即作用于新的外部 MCP 调用。';
  String get mcpTrustedAgentSafetyBoundary => _en
      ? 'Loopback authentication, target binding, input validation, secret filtering, blocked paths, and destructive command restrictions remain active.'
      : '回环监听、身份验证、目标绑定、参数校验、秘密过滤、敏感路径和危险命令限制仍然有效。';
  String get mcpSecondaryReviewTools =>
      _en ? 'Tools requiring secondary review' : '需要二次审核的 Tools';
  String get mcpSecondaryReviewToolsHint => _en
      ? 'Configure external exposure and secondary review per Tool in the Local MCP Console.'
      : '请在本地 MCP 控制台按 Tool 配置对外暴露和二次审核。';
  String get mcpNoReviewTools =>
      _en ? 'No reviewable tools available.' : '当前没有可配置的审核 Tool。';
  String get mcpToolPolicyConsoleTitle => _en
      ? 'Configure Tool policy in Local MCP Console'
      : '在本地 MCP 控制台配置 Tool 策略';
  String get mcpToolPolicyConsoleHint => _en
      ? 'External exposure and secondary review are configured per Tool there.'
      : 'Tool 的对外暴露和二次审核统一在本地 MCP 控制台逐项配置。';
  String get mcpToolPolicyConsoleDetails => _en
      ? 'Hard hidden and blocked rules remain enforced and cannot be enabled here.'
      : '永久隐藏和阻断规则仍然有效，不能通过控制台绕过。';
  String get mcpToolPolicyTitle =>
      _en ? 'Tool exposure and review' : 'Tool 暴露与二次审核';
  String get mcpToolPolicyHint => _en
      ? 'Exposure is shared across modes; review settings apply only in review mode.'
      : '两种模式共用对外暴露配置；二次审核设置仅在审核模式生效。';
  String get mcpExposeExternally => _en ? 'Expose externally' : '对外暴露';
  String get mcpSecondaryReview => _en ? 'Secondary review' : '二次审核';
  String get mcpReviewRequired =>
      _en ? 'Review configuration required' : '需先配置二次审核';
  String get mcpExecutable => _en ? 'Executable' : '可直接执行';
  String get mcpNoConfigurableTools =>
      _en ? 'No configurable tools available.' : '当前没有可配置的 Tool。';
  String get mcpNotExposed => _en ? 'Not exposed' : '未对外暴露';
  String get mcpHidden => _en ? 'Hidden' : '隐藏';
  String get mcpHardHidden => _en ? 'Hidden by hard rule' : '硬规则隐藏';
  String get mcpBlocked => _en ? 'Blocked' : '已阻断';
  String get mcpReviewNotApplicable => _en ? 'No dynamic review' : '无需动态审核';
  String get mcpHardBoundaryHint => _en
      ? 'This Tool is hidden or blocked by a hard security rule and cannot be enabled.'
      : '该 Tool 由硬安全规则隐藏或阻断，不能通过配置启用。';
  String get mcpTrustedAgentWarningTitle =>
      _en ? 'Enable full access for external Agents?' : '启用外部 Agent 完整权限？';
  String get mcpTrustedAgentWarningBody => _en
      ? 'External Agents may execute write and deletion tools continuously. Codex, Claude Code, or another MCP client may enable automatic approval. SSH Mobile still blocks hidden tools, sensitive paths, invalid targets, and other hard-prohibited operations. Existing pending approvals will be rejected. This takes effect immediately.'
      : '外部 Agent 可能连续执行写入和删除类 Tool。Codex、Claude Code 或其他 MCP Client 可能启用自动批准。SSH Mobile 仍会阻止隐藏 Tool、敏感路径、无效目标和其他硬性禁止操作。当前待审批请求会被拒绝。本设置立即生效。';
  String get mcpEnableTrustedAgent => _en ? 'Enable full access' : '启用完整权限';
  String get mcpPortAvailable => _en ? 'Port is available' : '端口可用';
  String get mcpPortOccupied =>
      _en ? 'Port in use. Choose another.' : '端口已被占用，请选择其他端口。';
  String get mcpPortInvalidMessage =>
      _en ? 'Port must be between 1024 and 65535.' : '端口必须在 1024 到 65535 之间。';
  String get mcpPortRestartNeeded =>
      _en ? 'Port changes require restart.' : '端口变更需要重启 MCP Server。';
  String get mcpStopped => _en ? 'MCP Server stopped' : 'MCP Server 已停止';
  String get mcpCheckingPort => _en ? 'Checking port...' : '正在检查端口...';
  String get mcpStarting =>
      _en ? 'Starting MCP Server...' : '正在启动 MCP Server...';
  String mcpRunningAt(String url) => _en ? 'Running at $url' : '运行中：$url';
  String get mcpFailed => _en ? 'MCP Server failed' : 'MCP Server 启动失败';
  String get mcpTokenRegenerated =>
      _en ? 'MCP token regenerated' : 'MCP Token 已重新生成';
  String get mcpCopied => _en ? 'MCP config copied' : 'MCP 配置已复制';
  String get mcpApprovalQueueTitle => _en ? 'MCP approvals' : 'MCP 审批队列';
  String get mcpApprovalQueueSubtitle =>
      _en ? 'Review external MCP actions before execution' : '执行外部 MCP 操作前进行审核';
  String get mcpNoPendingApprovals => _en ? 'No pending approvals' : '暂无待审批操作';
  String get mcpApprovalQueueEmptyMessage => _en
      ? 'Write-capable MCP calls will appear here before they run.'
      : '需要写入或改变状态的 MCP 请求会在执行前显示在这里。';
  String get mcpApprovalTarget => _en ? 'Target' : '目标';
  String get mcpApprovalReason => _en ? 'Reason' : '原因';
  String get mcpApprovalRequested => _en ? 'Requested' : '请求时间';
  String get mcpApprovalPath => _en ? 'Path' : '路径';
  String get mcpApprovalBytes => _en ? 'Bytes' : '字节';
  String get mcpApprovalCommand => _en ? 'Command' : '命令';
  String get mcpApprovalPreview => _en ? 'Preview' : '预览';
  String get mcpApprovalApprove => _en ? 'Approve' : '批准';
  String get mcpApprovalExecuting => _en ? 'Executing…' : '执行中…';
  String get mcpApprovalWaiting => _en ? 'Waiting for review' : '等待审核';
  String get mcpRecentActivity => _en ? 'Recent activity' : '最近活动';
  String get mcpActivitySubtitle =>
      _en ? 'Redacted MCP server activity' : '已脱敏的 MCP Server 活动记录';
  String get mcpActivityAll => _en ? 'All' : '全部';
  String get mcpActivityClear => _en ? 'Clear activity' : '清空活动';
  String get mcpActivityEmpty => _en ? 'No activity recorded.' : '暂无活动记录。';
  String get mcpActivityClearTitle =>
      _en ? 'Clear MCP activity?' : '清空 MCP 活动记录？';
  String get mcpActivityClearMessage => _en
      ? 'This only removes local, redacted activity metadata.'
      : '这只会移除本机保存的脱敏活动元数据。';
  String get mcpActivitySuccess => _en ? 'Success' : '成功';
  String get mcpActivityDenied => _en ? 'Denied' : '已拒绝';
  String get mcpActivityFailed => _en ? 'Failed' : '失败';
  String get security => _en ? 'Security & privacy' : '安全与隐私';
  String get credentialCache => _en ? 'Cache SSH credentials' : '缓存 SSH 凭证到内存';
  String get credentialCacheHint => _en
      ? 'Cache credentials this session to reduce keychain prompts.'
      : '在本次会话内缓存密码、私钥和 API Key，可减少重复的密钥链弹窗。';
  String get credentialCacheTimeout => _en ? 'Cache timeout' : '缓存时长';
  String get notificationServerNames =>
      _en ? 'Show server names in background notifications' : '后台通知显示服务器名';
  String get notificationServerNamesHint => _en
      ? 'Off by default to prevent server exposure on lock screen.'
      : '默认关闭。保持关闭可避免在锁屏通知中暴露服务器名称。';
  String get dataBackup => _en ? 'Data backup' : '数据备份';
  String get sftpLimits => _en ? 'SFTP file limits' : 'SFTP 文件限制';
  String get sftpSettings => _en ? 'SFTP settings' : 'SFTP 设置';
  String get sftpLimitsHint => _en
      ? 'Client limits for file download, preview, and edit.'
      : '用于客户端下载、预览和编辑的内存保护限制。';
  String get sftpDownloadLimit => _en ? 'Download Limit' : '下载限制';
  String get sftpTextPreviewLimit => _en ? 'Text Preview' : '文本预览限制';
  String get sftpRichPreviewLimit => _en ? 'Image/PDF Preview' : '图片/PDF 预览限制';
  String get sftpEditLimit => _en ? 'Text Edit' : '文本编辑限制';
  String get sftpLimitDialogHint => _en
      ? 'Enter a size in MB. Decimal values are allowed.'
      : '请输入 MB 单位大小，支持小数。';
  String get sftpLimitInvalid =>
      _en ? 'Enter a value greater than 0.' : '请输入大于 0 的数值。';
  String sftpLimitRange(String min, String max) =>
      _en ? 'Allowed range: $min - $max' : '允许范围：$min - $max';
  String get terminalAppearance => _en ? 'Terminal appearance' : '终端外观';
  String get terminalAppearanceHint =>
      _en ? 'Theme and font used by terminal sessions.' : '终端会话使用的配色和字体。';
  String get lanShareSettings => _en ? 'LAN Share Settings' : '局域网共享设置';
  String get lanDeviceAlias => _en ? 'Device alias / name' : '设备昵称 / 名称';
  String get lanDeviceId => _en ? 'Persistent device identifier' : '固定设备标识符';
  String get lanRelayServer => _en ? 'Public relay server' : '公网中继服务器';
  String get lanRelayClear => _en ? 'Clear enrollment' : '清除注册';
  String get lanRelayConnect => _en ? 'Connect' : '连接';
  String get lanRelayConnecting => _en ? 'Connecting…' : '连接中…';
  String get lanRelayDisconnect => _en ? 'Disconnect' : '断开连接';
  String get lanRelayEnrollmentRequired => _en ? 'Enrollment required' : '需要注册';
  String get lanRelayEnrollmentToken =>
      _en ? 'Temporary enrollment token' : '临时注册 Token';
  String get lanRelayEnrollmentTokenHint =>
      _en ? 'Required for first enrollment; never saved' : '首次注册需要；不会保存';
  String get lanRelayFailed => _en ? 'Connection failed' : '连接失败';
  String get lanRouteDirect => _en ? 'Direct' : '直连';
  String get lanRouteRelay => _en ? 'Relay' : '中继';
  String get lanRouteUnknown => _en ? 'Route pending' : '路线待定';
  String get lanPermissions => _en ? 'Permissions' : '权限';
  String get lanNotificationPermission =>
      _en ? 'Background notification permission' : '后台通知权限';
  String get lanCameraPermission =>
      _en ? 'Camera permission (scan QR code)' : '相机权限（扫描二维码）';
  String get openMcpSettings => _en ? 'MCP settings' : 'MCP 设置';
  String get openMcpConsole => _en ? 'Open console' : '打开控制台';
  String get openAiSkills => _en ? 'AI Skills' : 'AI Skills';
  String get moreActions => _en ? 'More actions' : '更多操作';
  String get featureSettings => _en ? 'Feature settings' : '功能设置';
  String get exportAppData => _en ? 'Export app data' : '导出应用数据';
  String get importAppData => _en ? 'Import app data' : '导入应用数据';
  String get exportComplete => _en ? 'Export complete' : '导出完成';
  String get importComplete => _en ? 'Import complete' : '导入完成';
  String get importAction => _en ? 'Import' : '导入';
  String get importAppDataWarning => _en
      ? 'Importing replaces servers, window history, AI chats, settings, and skills. Keys must be reconfigured. Continue?'
      : '导入会替换当前设备上的服务器、窗口历史、AI 聊天、AI 设置和自定义 Skills。密码、私钥和 API Key 需要重新配置。是否继续？';
  String get backupContainsSecrets => _en
      ? 'Passwords, keys, and API tokens are not exported. Reconfigure after import.'
      : '密码、私钥和 API Key 不会导出，导入后需要重新配置。';
  String exportFailed(Object error) =>
      _en ? 'Export failed: $error' : '导出失败：$error';
  String importFailed(Object error) =>
      _en ? 'Import failed: $error' : '导入失败：$error';
  String get developerMode => _en ? 'Developer Mode' : '开发者模式';
  String get developerModeHint => _en
      ? 'Show performance metrics and debugging information.'
      : '显示性能指标和调试信息。';
  String get developerPanel => _en ? 'Developer Panel' : '开发者面板';
  String get developerPanelFloating =>
      _en ? 'Show as floating ball' : '浮窗显示开发者面板';
  String get developerPanelFloatingHint => _en
      ? 'View the developer panel as a floating ball on every page.'
      : '在各页面以悬浮球形式查看开发者面板。';
}
