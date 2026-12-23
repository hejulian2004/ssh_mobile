// Client support for feature settings strings.
part of 'app_settings.dart';

mixin _AppFeatureSettingsStrings on _AppLanguageStrings {
  // AI chat
  String get newChat => _en ? 'New chat' : '新对话';

  /// Localized branch label.
  String get branch => _en ? 'Branch' : '分支';

  /// Localized execute approved plan label.
  String get executeApprovedPlan =>
      _en ? 'Execute the approved plan.' : '执行已批准的计划。';

  /// Localized copy reply label.
  String get copyReply => _en ? 'Copy reply' : '复制回复';

  /// Localized select and copy label.
  String get selectAndCopy => _en ? 'Select and copy' : '选择复制';

  /// Localized edit and resend label.
  String get editAndResend => _en ? 'Edit and resend' : '编辑并重发';

  /// Localized regenerate label.
  String get regenerate => _en ? 'Regenerate' : '重新生成';

  /// Localized create branch label.
  String get createBranch => _en ? 'Create branch' : '创建分支';

  /// Localized continue label.
  String get continue_ => _en ? 'Continue' : '继续生成';

  /// Localized reply copied label.
  String get replyCopied => _en ? 'Reply copied' : '已复制回复';

  /// Localized copy all label.
  String get copyAll => _en ? 'Copy all' : '复制全文';

  // Settings and feature configuration
  /// 设置中进入模型和执行环境配置的入口名称。
  String get aiAndAgent => _en ? 'AI & Agent' : 'AI 与 Agent';

  /// 解释该入口可以调整模型与 Agent 的运行环境。
  String get aiAndAgentHint =>
      _en ? 'Model, API key and cloud gateway' : '模型、API 密钥与云端网关';

  /// 用于打开当前客户端的版本信息。
  String get aboutClient => _en ? 'About SSH Mobile' : '关于 SSH Mobile';

  /// Localized appearance label.
  String get appearance => _en ? 'Appearance' : '外观';

  /// Localized tools and automation label.
  String get toolsAndAutomation => _en ? 'Tools & Automation' : '工具与自动化';

  /// Localized AI skills hint.
  String get aiSkillsHint => _en
      ? 'Manage custom AI prompts, workflows, and references'
      : '管理自定义 AI 提示词、工作流及规则说明';

  /// Localized MCP server label.
  String get mcpServer => _en ? 'MCP Server' : 'MCP Server';

  /// Localized MCP server hint.
  String get mcpServerHint => _en
      ? 'Streamable HTTP server for CLI agent integrations.'
      : '供 Codex、Claude Code、Gemini CLI 使用的本地 Streamable HTTP 端点。';

  /// Localized MCP host label.
  String get mcpHost => _en ? 'Host' : '主机';

  /// Localized MCP port label.
  String get mcpPort => _en ? 'Port' : '端口';

  /// Localized MCP server token label.
  String get mcpServerToken => _en ? 'Token' : 'Token';

  /// Localized MCP client configuration label.
  String get mcpClientConfiguration => _en ? 'Client configuration' : '客户端配置';

  /// Localized MCP check port label.
  String get mcpCheckPort => _en ? 'Check port' : '检查端口';

  /// Localized MCP restart label.
  String get mcpRestart => _en ? 'Restart Server' : '重启 MCP Server';

  /// Localized MCP regenerate token label.
  String get mcpRegenerateToken => _en ? 'Regenerate Token' : '重新生成 Token';

  /// Localized MCP copy codex label.
  String get mcpCopyCodex => _en ? 'Copy Codex' : '复制 Codex 配置';

  /// Localized MCP copy claude label.
  String get mcpCopyClaude => _en ? 'Copy Claude' : '复制 Claude 命令';

  /// Localized MCP copy gemini label.
  String get mcpCopyGemini => _en ? 'Copy Gemini' : '复制 Gemini 配置';

  /// Localized MCP approval mode label.
  String get mcpApprovalMode =>
      _en ? 'External MCP approval mode' : '外部 MCP 审核模式';

  /// Localized MCP review configured tools label.
  String get mcpReviewConfiguredTools =>
      _en ? 'Dangerous operations require review' : '危险操作二次审核';

  /// Localized MCP review configured tools hint.
  String get mcpReviewConfiguredToolsHint => _en
      ? 'Tools selected in the Local MCP Console enter the SSH Mobile approval queue when a call is risky.'
      : '在本地 MCP 控制台选中的 Tool，在本次调用确实有风险时进入 SSH Mobile 审批队列。';

  /// Localized MCP trusted agent label.
  String get mcpTrustedAgent =>
      _en ? 'Full access (trusted Agent)' : '完整权限（信任 Agent）';

  /// Localized MCP trusted agent hint.
  String get mcpTrustedAgentHint => _en
      ? 'Selected exposed tools execute without interactive SSH Mobile review.'
      : '在本地 MCP 控制台选中的对外 Tool 不再进入 SSH Mobile 的交互式二次审核。';

  /// Localized MCP trusted agent active label.
  String get mcpTrustedAgentActive =>
      _en ? 'Automatic execution enabled' : '已启用自动执行';

  /// Localized MCP trusted agent active hint.
  String get mcpTrustedAgentActiveHint => _en
      ? 'This setting applies immediately to new external MCP calls.'
      : '此设置立即作用于新的外部 MCP 调用。';

  /// Localized MCP trusted agent safety boundary label.
  String get mcpTrustedAgentSafetyBoundary => _en
      ? 'Loopback authentication, target binding, input validation, secret filtering, blocked paths, and destructive command restrictions remain active.'
      : '回环监听、身份验证、目标绑定、参数校验、秘密过滤、敏感路径和危险命令限制仍然有效。';

  /// Localized MCP secondary review tools label.
  String get mcpSecondaryReviewTools =>
      _en ? 'Tools requiring secondary review' : '需要二次审核的 Tools';

  /// Localized MCP secondary review tools hint.
  String get mcpSecondaryReviewToolsHint => _en
      ? 'Configure external exposure and secondary review per Tool in the Local MCP Console.'
      : '请在本地 MCP 控制台按 Tool 配置对外暴露和二次审核。';

  /// Localized MCP no review tools label.
  String get mcpNoReviewTools =>
      _en ? 'No reviewable tools available.' : '当前没有可配置的审核 Tool。';

  /// Localized MCP tool policy console title.
  String get mcpToolPolicyConsoleTitle => _en
      ? 'Configure Tool policy in Local MCP Console'
      : '在本地 MCP 控制台配置 Tool 策略';

  /// Localized MCP tool policy console hint.
  String get mcpToolPolicyConsoleHint => _en
      ? 'External exposure and secondary review are configured per Tool there.'
      : 'Tool 的对外暴露和二次审核统一在本地 MCP 控制台逐项配置。';

  /// Localized MCP tool policy console details label.
  String get mcpToolPolicyConsoleDetails => _en
      ? 'Hard hidden and blocked rules remain enforced and cannot be enabled here.'
      : '永久隐藏和阻断规则仍然有效，不能通过控制台绕过。';

  /// Localized MCP tool policy title.
  String get mcpToolPolicyTitle =>
      _en ? 'Tool exposure and review' : 'Tool 暴露与二次审核';

  /// Localized MCP tool policy hint.
  String get mcpToolPolicyHint => _en
      ? 'Exposure is shared across modes; review settings apply only in review mode.'
      : '两种模式共用对外暴露配置；二次审核设置仅在审核模式生效。';

  /// Localized MCP expose externally label.
  String get mcpExposeExternally => _en ? 'Expose externally' : '对外暴露';

  /// Localized MCP secondary review label.
  String get mcpSecondaryReview => _en ? 'Secondary review' : '二次审核';

  /// Localized MCP review required label.
  String get mcpReviewRequired =>
      _en ? 'Review configuration required' : '需先配置二次审核';

  /// Localized MCP executable label.
  String get mcpExecutable => _en ? 'Executable' : '可直接执行';

  /// Localized MCP no configurable tools label.
  String get mcpNoConfigurableTools =>
      _en ? 'No configurable tools available.' : '当前没有可配置的 Tool。';

  /// Localized MCP not exposed label.
  String get mcpNotExposed => _en ? 'Not exposed' : '未对外暴露';

  /// Localized MCP hidden label.
  String get mcpHidden => _en ? 'Hidden' : '隐藏';

  /// Localized MCP hard hidden label.
  String get mcpHardHidden => _en ? 'Hidden by hard rule' : '硬规则隐藏';

  /// Localized MCP blocked label.
  String get mcpBlocked => _en ? 'Blocked' : '已阻断';

  /// Localized MCP review not applicable label.
  String get mcpReviewNotApplicable => _en ? 'No dynamic review' : '无需动态审核';

  /// Localized MCP hard boundary hint.
  String get mcpHardBoundaryHint => _en
      ? 'This Tool is hidden or blocked by a hard security rule and cannot be enabled.'
      : '该 Tool 由硬安全规则隐藏或阻断，不能通过配置启用。';

  /// Localized MCP trusted agent warning title.
  String get mcpTrustedAgentWarningTitle =>
      _en ? 'Enable full access for external Agents?' : '启用外部 Agent 完整权限？';

  /// Localized MCP trusted agent warning body label.
  String get mcpTrustedAgentWarningBody => _en
      ? 'External Agents may execute write and deletion tools continuously. Codex, Claude Code, or another MCP client may enable automatic approval. SSH Mobile still blocks hidden tools, sensitive paths, invalid targets, and other hard-prohibited operations. Existing pending approvals will be rejected. This takes effect immediately.'
      : '外部 Agent 可能连续执行写入和删除类 Tool。Codex、Claude Code 或其他 MCP Client 可能启用自动批准。SSH Mobile 仍会阻止隐藏 Tool、敏感路径、无效目标和其他硬性禁止操作。当前待审批请求会被拒绝。本设置立即生效。';

  /// Localized MCP enable trusted agent label.
  String get mcpEnableTrustedAgent => _en ? 'Enable full access' : '启用完整权限';

  /// Localized MCP port available label.
  String get mcpPortAvailable => _en ? 'Port is available' : '端口可用';

  /// Localized MCP port occupied label.
  String get mcpPortOccupied =>
      _en ? 'Port in use. Choose another.' : '端口已被占用，请选择其他端口。';

  /// Localized MCP port invalid message.
  String get mcpPortInvalidMessage =>
      _en ? 'Port must be between 1024 and 65535.' : '端口必须在 1024 到 65535 之间。';

  /// Localized MCP port restart needed label.
  String get mcpPortRestartNeeded =>
      _en ? 'Port changes require restart.' : '端口变更需要重启 MCP Server。';

  /// Localized MCP stopped label.
  String get mcpStopped => _en ? 'MCP Server stopped' : 'MCP Server 已停止';

  /// Localized MCP checking port label.
  String get mcpCheckingPort => _en ? 'Checking port...' : '正在检查端口...';

  /// Localized MCP starting label.
  String get mcpStarting =>
      _en ? 'Starting MCP Server...' : '正在启动 MCP Server...';

  /// Localized MCP running at message.
  String mcpRunningAt(String url) => _en ? 'Running at $url' : '运行中：$url';

  /// Localized MCP failed label.
  String get mcpFailed => _en ? 'MCP Server failed' : 'MCP Server 启动失败';

  /// Localized MCP token regenerated label.
  String get mcpTokenRegenerated =>
      _en ? 'MCP token regenerated' : 'MCP Token 已重新生成';

  /// Localized MCP copied label.
  String get mcpCopied => _en ? 'MCP config copied' : 'MCP 配置已复制';

  /// Localized MCP approval queue title.
  String get mcpApprovalQueueTitle => _en ? 'MCP approvals' : 'MCP 审批队列';

  /// Localized MCP approval queue subtitle.
  String get mcpApprovalQueueSubtitle =>
      _en ? 'Review external MCP actions before execution' : '执行外部 MCP 操作前进行审核';

  /// Localized MCP no pending approvals label.
  String get mcpNoPendingApprovals => _en ? 'No pending approvals' : '暂无待审批操作';

  /// Localized MCP approval queue empty message.
  String get mcpApprovalQueueEmptyMessage => _en
      ? 'Write-capable MCP calls will appear here before they run.'
      : '需要写入或改变状态的 MCP 请求会在执行前显示在这里。';

  /// Localized MCP approval target label.
  String get mcpApprovalTarget => _en ? 'Target' : '目标';

  /// Localized MCP approval reason label.
  String get mcpApprovalReason => _en ? 'Reason' : '原因';

  /// Localized MCP approval requested label.
  String get mcpApprovalRequested => _en ? 'Requested' : '请求时间';

  /// Localized MCP approval path label.
  String get mcpApprovalPath => _en ? 'Path' : '路径';

  /// Localized MCP approval bytes label.
  String get mcpApprovalBytes => _en ? 'Bytes' : '字节';

  /// Localized MCP approval command label.
  String get mcpApprovalCommand => _en ? 'Command' : '命令';

  /// Localized MCP approval preview label.
  String get mcpApprovalPreview => _en ? 'Preview' : '预览';

  /// Localized MCP approval approve label.
  String get mcpApprovalApprove => _en ? 'Approve' : '批准';

  /// Localized MCP approval executing label.
  String get mcpApprovalExecuting => _en ? 'Executing…' : '执行中…';

  /// Localized MCP approval waiting label.
  String get mcpApprovalWaiting => _en ? 'Waiting for review' : '等待审核';

  /// Localized MCP recent activity label.
  String get mcpRecentActivity => _en ? 'Recent activity' : '最近活动';

  /// Localized MCP activity subtitle.
  String get mcpActivitySubtitle =>
      _en ? 'Redacted MCP server activity' : '已脱敏的 MCP Server 活动记录';

  /// Localized MCP activity all label.
  String get mcpActivityAll => _en ? 'All' : '全部';

  /// Localized MCP activity clear label.
  String get mcpActivityClear => _en ? 'Clear activity' : '清空活动';

  /// Localized MCP activity empty label.
  String get mcpActivityEmpty => _en ? 'No activity recorded.' : '暂无活动记录。';

  /// Localized MCP activity clear title.
  String get mcpActivityClearTitle =>
      _en ? 'Clear MCP activity?' : '清空 MCP 活动记录？';

  /// Localized MCP activity clear message.
  String get mcpActivityClearMessage => _en
      ? 'This only removes local, redacted activity metadata.'
      : '这只会移除本机保存的脱敏活动元数据。';

  /// Localized MCP activity success label.
  String get mcpActivitySuccess => _en ? 'Success' : '成功';

  /// Localized MCP activity denied label.
  String get mcpActivityDenied => _en ? 'Denied' : '已拒绝';

  /// Localized MCP activity failed label.
  String get mcpActivityFailed => _en ? 'Failed' : '失败';

  /// Localized security label.
  String get security => _en ? 'Security & privacy' : '安全与隐私';

  /// Localized credential cache label.
  String get credentialCache => _en ? 'Cache SSH credentials' : '缓存 SSH 凭证到内存';

  /// Localized credential cache hint.
  String get credentialCacheHint => _en
      ? 'Cache credentials this session to reduce keychain prompts.'
      : '在本次会话内缓存密码、私钥和 API Key，可减少重复的密钥链弹窗。';

  /// Localized credential cache timeout label.
  String get credentialCacheTimeout => _en ? 'Cache timeout' : '缓存时长';

  /// Localized notification server names label.
  String get notificationServerNames =>
      _en ? 'Show server names in background notifications' : '后台通知显示服务器名';

  /// Localized notification server names hint.
  String get notificationServerNamesHint => _en
      ? 'Off by default to prevent server exposure on lock screen.'
      : '默认关闭。保持关闭可避免在锁屏通知中暴露服务器名称。';

  /// Localized data backup label.
  String get dataBackup => _en ? 'Data backup' : '数据备份';

  /// Localized SFTP limits label.
  String get sftpLimits => _en ? 'SFTP file limits' : 'SFTP 文件限制';

  /// Localized SFTP settings label.
  String get sftpSettings => _en ? 'SFTP settings' : 'SFTP 设置';

  /// Localized SFTP limits hint.
  String get sftpLimitsHint => _en
      ? 'Client limits for file download, preview, and edit.'
      : '用于客户端下载、预览和编辑的内存保护限制。';

  /// Localized SFTP download limit label.
  String get sftpDownloadLimit => _en ? 'Download Limit' : '下载限制';

  /// Localized SFTP text preview limit label.
  String get sftpTextPreviewLimit => _en ? 'Text Preview' : '文本预览限制';

  /// Localized SFTP rich preview limit label.
  String get sftpRichPreviewLimit => _en ? 'Image/PDF Preview' : '图片/PDF 预览限制';

  /// Localized SFTP edit limit label.
  String get sftpEditLimit => _en ? 'Text Edit' : '文本编辑限制';

  /// Localized SFTP limit dialog hint.
  String get sftpLimitDialogHint => _en
      ? 'Enter a size in MB. Decimal values are allowed.'
      : '请输入 MB 单位大小，支持小数。';

  /// Localized SFTP limit invalid label.
  String get sftpLimitInvalid =>
      _en ? 'Enter a value greater than 0.' : '请输入大于 0 的数值。';

  /// Localized SFTP limit range message.
  String sftpLimitRange(String min, String max) =>
      _en ? 'Allowed range: $min - $max' : '允许范围：$min - $max';

  /// Localized terminal appearance label.
  String get terminalAppearance => _en ? 'Terminal appearance' : '终端外观';

  /// Localized terminal appearance hint.
  String get terminalAppearanceHint =>
      _en ? 'Theme and font used by terminal sessions.' : '终端会话使用的配色和字体。';

  /// Localized open MCP settings label.
  String get openMcpSettings => _en ? 'MCP settings' : 'MCP 设置';

  /// Localized open MCP console label.
  String get openMcpConsole => _en ? 'Open console' : '打开控制台';

  /// Localized open AI skills label.
  String get openAiSkills => _en ? 'AI Skills' : 'AI Skills';

  /// Localized more actions label.
  String get moreActions => _en ? 'More actions' : '更多操作';

  /// Localized feature settings label.
  String get featureSettings => _en ? 'Feature settings' : '功能设置';

  /// Localized export app data label.
  String get exportAppData => _en ? 'Export app data' : '导出应用数据';

  /// Localized import app data label.
  String get importAppData => _en ? 'Import app data' : '导入应用数据';

  /// Localized export complete label.
  String get exportComplete => _en ? 'Export complete' : '导出完成';

  /// Localized import complete label.
  String get importComplete => _en ? 'Import complete' : '导入完成';

  /// Localized import action label.
  String get importAction => _en ? 'Import' : '导入';

  /// Localized import app data warning.
  String get importAppDataWarning => _en
      ? 'Importing replaces servers, window history, AI chats, settings, and skills. Keys must be reconfigured. Continue?'
      : '导入会替换当前设备上的服务器、窗口历史、AI 聊天、AI 设置和自定义 Skills。密码、私钥和 API Key 需要重新配置。是否继续？';

  /// Localized backup contains secrets label.
  String get backupContainsSecrets => _en
      ? 'Passwords, keys, and API tokens are not exported. Reconfigure after import.'
      : '密码、私钥和 API Key 不会导出，导入后需要重新配置。';

  /// Localized export failed message.
  String exportFailed(Object error) =>
      _en ? 'Export failed: $error' : '导出失败：$error';

  /// Localized import failed message.
  String importFailed(Object error) =>
      _en ? 'Import failed: $error' : '导入失败：$error';

  /// Localized developer mode label.
  String get developerMode => _en ? 'Developer Mode' : '开发者模式';

  /// Localized developer mode hint.
  String get developerModeHint => _en
      ? 'Show performance metrics and debugging information.'
      : '显示性能指标和调试信息。';

  /// Localized developer panel label.
  String get developerPanel => _en ? 'Developer Panel' : '开发者面板';

  /// Localized developer panel floating label.
  String get developerPanelFloating =>
      _en ? 'Show as floating ball' : '浮窗显示开发者面板';

  /// Localized developer panel floating hint.
  String get developerPanelFloatingHint => _en
      ? 'View the developer panel as a floating ball on every page.'
      : '在各页面以悬浮球形式查看开发者面板。';

  /// Localized lightweight mode label.
  String get lightweightMode => _en ? 'Lightweight Mode' : '轻量模式';

  /// Localized lightweight mode hint.
  String get lightweightModeHint => _en
      ? 'Keep only keyboard/mouse sharing and LAN pairing, hiding Servers, SFTP, AI, and Admin.'
      : '仅保留键鼠共享与局域网设备配对等必要功能，隐藏服务器、SFTP、AI 与运维页。';

  /// Localized input-sharing background keep-alive label.
  String get inputSharingAutoConnect =>
      _en ? 'Keep keyboard & mouse sharing connected' : '自动保持键鼠共享连接';

  /// Localized input-sharing background keep-alive hint.
  String get inputSharingAutoConnectHint => _en
      ? 'Automatically connect in the background and retry after disconnects, sleep, or network changes.'
      : '在后台自动连接已授权设备，并在断链、休眠唤醒或切网后自动重试恢复。';
}
