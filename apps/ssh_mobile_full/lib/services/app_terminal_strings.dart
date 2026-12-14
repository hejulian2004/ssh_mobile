// Client support for app terminal strings.
part of 'app_settings.dart';

class TerminalStrings {
  final AppLanguage language;

  const TerminalStrings(this.language);

  /// Select English copy for the active locale.
  bool get _en => language == AppLanguage.en;

  /// Localized connected label.
  String get connected => _en ? 'Connected' : '已连接';

  /// Localized connecting label.
  String get connecting => _en ? 'Connecting' : '连接中';

  /// Localized disconnected label.
  String get disconnected => _en ? 'Disconnected' : '已断开';

  /// Localized font size label.
  String get fontSize => _en ? 'Font' : '字号';

  /// Localized default terminal label.
  String get defaultTerminal => _en ? 'SSH Terminal' : 'SSH 终端';

  /// Localized current server label.
  String get currentServer => _en ? 'current server' : '当前服务器';

  /// Localized unknown label.
  String get unknown => _en ? 'unknown' : '未知错误';

  /// Localized smaller font label.
  String get smallerFont => _en ? 'Smaller Font' : '缩小字号';

  /// Localized larger font label.
  String get largerFont => _en ? 'Larger Font' : '放大字号';

  /// Localized switch to light mode label.
  String get switchToLightMode => _en ? 'Light Mode' : '切换到浅色主题';

  /// Localized switch to dark mode label.
  String get switchToDarkMode => _en ? 'Dark Mode' : '切换到深色主题';

  /// Localized new window label.
  String get newWindow => _en ? 'New Window' : '新建终端窗口';

  /// Localized rename window label.
  String get renameWindow => _en ? 'Rename Window' : '重命名窗口';

  /// Localized switch window label.
  String get switchWindow => _en ? 'Switch Window' : '切换终端窗口';

  /// Localized disconnect label.
  String get disconnect => _en ? 'Disconnect' : '断开连接';

  /// Localized reconnect label.
  String get reconnect => _en ? 'Reconnect' : '重连';

  /// Localized reconnecting label.
  String get reconnecting => _en ? 'Reconnecting...' : '正在重连...';

  /// Localized connecting session label.
  String get connectingSession => _en ? 'Connecting to the terminal' : '正在连接终端';

  /// Localized connecting session hint.
  String get connectingSessionHint =>
      _en ? 'Negotiating secure session. Please wait.' : '正在协商安全会话，通常只需片刻。';

  /// Localized connection interrupted label.
  String get connectionInterrupted =>
      _en ? 'Terminal connection interrupted' : '终端连接已中断';

  /// Localized connection interrupted hint.
  String get connectionInterruptedHint => _en
      ? 'Terminal output preserved. Reconnect to resume.'
      : '终端输出已保留，可重新连接后继续当前会话。';

  /// Localized terminal connection error label.
  String get terminalConnectionError =>
      _en ? 'Could not connect to the terminal' : '无法连接终端';

  /// Localized terminal connection error status label.
  String get terminalConnectionErrorStatus => _en ? 'Error' : '错误';

  /// Localized terminal connection error hint.
  String get terminalConnectionErrorHint => _en
      ? 'Check server and network status, then retry.'
      : '请检查服务器和网络状态，然后重试连接。';

  /// Localized manage windows label.
  String get manageWindows => _en ? 'Manage Windows' : '管理窗口';

  /// Localized close window label.
  String get closeWindow => _en ? 'Close window' : '关闭窗口';

  /// Localized restoring terminal output label.
  String get restoringTerminalOutput =>
      _en ? 'Restoring terminal output…' : '正在恢复终端输出…';

  /// Localized close disconnected label.
  String get closeDisconnected => _en ? 'Close Disconnected' : '关闭已断开的窗口';

  /// Localized open new window label.
  String get openNewWindow => _en ? 'Open New Window' : '打开新窗口';

  /// Localized create from message.
  String createFrom(String name) =>
      _en ? 'Create new window from "$name"?' : '使用 "$name" 创建新的 SSH 窗口？';

  /// Localized cancel label.
  String get cancel => _en ? 'Cancel' : '取消';

  /// Localized edit server label.
  String get editServer => _en ? 'Edit server' : '编辑服务器';

  /// Localized add server label.
  String get addServer => _en ? 'Add server' : '新增服务器';

  /// Localized create label.
  String get create => _en ? 'Create' : '创建';

  /// Localized connecting to message.
  String connectingTo(String name) =>
      _en ? 'Connecting to $name' : '正在连接 $name';

  /// Localized opening new window label.
  String get openingNewWindow =>
      _en ? 'Opening new window...' : '正在打开新的 SSH 窗口...';

  /// Localized connection failed message.
  String connectionFailed(String message) =>
      _en ? 'Connection failed: $message' : '连接失败：$message';

  /// Localized tmux missing hint message.
  String tmuxMissingHint(String text) => _en
      ? 'Connection failed: $text\nPlease install tmux manually on the server and try again.'
      : '连接失败：$text\n请先在服务器上手动安装 tmux 后再重试。';

  /// Localized current window label.
  String get currentWindow => _en ? 'Current window' : '当前窗口';

  /// Localized save label.
  String get save => _en ? 'Save' : '保存';

  /// Localized window name label.
  String get windowName => _en ? 'Window name' : '窗口名称';

  /// Localized duplicate window name label.
  String get duplicateWindowName =>
      _en ? 'Window name already exists' : '窗口名称已存在';

  /// Localized add shortcut label.
  String get addShortcut => _en ? 'Add Command' : '添加快捷命令';

  /// Localized complex keyboard label.
  String get complexKeyboard => _en ? 'Advanced Keyboard' : '复杂键盘';

  /// Localized advanced keyboard hint.
  String get advancedKeyboardHint => _en
      ? 'Navigation, controls, function keys, and multiline.'
      : '集中使用导航键、控制键、功能键和多行输入。';

  /// Localized windows keyboard label.
  String get windowsKeyboard => _en ? 'Windows Keyboard' : 'Windows 键盘';

  /// Localized windows keyboard hint.
  String get windowsKeyboardHint => _en
      ? 'Full PC layout with F1-F12, modifiers, symbols, and multiline commands.'
      : '包含 F1-F12、修饰键、Shell 特殊符号与复杂命令编辑。';

  /// Localized keyboard compose mode label.
  String get keyboardComposeMode => _en ? 'Compose' : '编辑输入';

  /// Localized keyboard direct mode label.
  String get keyboardDirectMode => _en ? 'Direct' : '直接发送';

  /// Localized customize quick keys label.
  String get customizeQuickKeys => _en ? 'Customize quick keys' : '自定义快捷键';

  /// Localized keyboard letters label.
  String get keyboardLetters => _en ? 'Letters' : '字母';

  /// Localized keyboard navigation label.
  String get keyboardNavigation => _en ? 'Navigation' : '导航';

  /// Localized keyboard space label.
  String get keyboardSpace => _en ? 'Space' : '空格';

  /// Localized keyboard backspace label.
  String get keyboardBackspace => _en ? 'Backspace' : '退格';

  /// Localized keyboard enter label.
  String get keyboardEnter => _en ? 'Enter' : '回车';

  /// Localized quick keys title.
  String get quickKeysTitle => _en ? 'Customize Quick Keys' : '自定义快捷栏';

  /// Localized quick keys hint.
  String get quickKeysHint => _en
      ? 'Choose built-in keys shown beside Ctrl and Alt. Custom commands remain visible.'
      : '选择显示在 Ctrl、Alt 旁的内置键；自定义命令始终保留。';

  /// Localized quick keys at least one label.
  String get quickKeysAtLeastOne =>
      _en ? 'Keep at least one built-in quick key.' : '至少保留一个内置快捷键。';

  /// Localized reset quick keys label.
  String get resetQuickKeys => _en ? 'Reset defaults' : '恢复默认';

  /// Complete when the socket closes.
  String get done => _en ? 'Done' : '完成';

  /// Localized shell symbols label.
  String get shellSymbols => _en ? 'Shell Symbols' : 'Shell 符号';

  /// Localized control shortcuts label.
  String get controlShortcuts => _en ? 'Control Keys' : '控制快捷键';

  /// Localized more keys label.
  String get moreKeys => _en ? 'More Shortcuts' : '更多快捷键';

  /// Localized more keys hint.
  String get moreKeysHint =>
      _en ? 'Shell navigation and control keys.' : '常用的 Shell 导航键与控制键。';

  /// Localized multiline hint.
  String get multilineHint =>
      _en ? 'Paste or type multiline input' : '粘贴或输入多行文本';

  /// Localized command composer label.
  String get commandComposer => _en ? 'Command composer' : '命令编辑器';

  /// Localized command composer hint.
  String get commandComposerHint => _en
      ? 'Enter sends · Shift+Enter adds a line · Up/Down recalls sent commands'
      : 'Enter 发送 · Shift+Enter 换行 · 上下方向键浏览已发送命令';

  /// Localized paste into command label.
  String get pasteIntoCommand => _en ? 'Paste into command' : '粘贴到命令编辑器';

  /// Localized clear command label.
  String get clearCommand => _en ? 'Clear command' : '清空命令';

  /// Forward outgoing SSH bytes to the native socket.
  String get send => _en ? 'Send' : '发送';

  /// Localized label.
  String get label => _en ? 'Label' : '标签';

  /// Localized command label.
  String get command => _en ? 'Command' : '命令';

  /// Localized add label.
  String get add => _en ? 'Add' : '添加';

  /// Localized remove shortcut label.
  String get removeShortcut => _en ? 'Remove Shortcut' : '删除快捷命令';

  /// Localized remove shortcut content message.
  String removeShortcutContent(String label) =>
      _en ? 'Remove "$label"?' : '删除 "$label"？';

  /// Revoke the selected Finder registration.
  String get remove => _en ? 'Remove' : '删除';

  /// Localized select copy label.
  String get selectCopy => _en ? 'Select Copy' : '选择复制';

  /// Localized copy label.
  String get copy => _en ? 'Copy' : '复制';

  /// Localized paste label.
  String get paste => _en ? 'Paste' : '粘贴';

  /// Localized close disconnected title.
  String get closeDisconnectedTitle =>
      _en ? 'Close disconnected window' : '关闭已断开的窗口';

  /// Localized disconnect content message.
  String disconnectContent(String name) =>
      _en ? 'Disconnect "$name"?' : '断开 "$name"？';

  /// Localized close disconnected content message.
  String closeDisconnectedContent(String name) => _en
      ? '"$name" is already disconnected. Close this window?'
      : '"$name" 已经断开。关闭这个窗口吗？';

  /// Localized copy all label.
  String get copyAll => _en ? 'Copy all' : '复制全部';

  /// Localized terminal output label.
  String get terminalOutput => _en ? 'Terminal output' : '终端输出';

  /// Localized terminal output snapshot label.
  String get terminalOutputSnapshot => _en ? 'Output Snapshot' : '终端输出快照';

  /// Localized terminal output selection hint.
  String get terminalOutputSelectionHint =>
      _en ? 'Select text to copy output.' : '选择任意文本可复制部分输出。';

  /// Localized read only label.
  String get readOnly => _en ? 'Read-only' : '只读';

  /// Localized copying terminal output label.
  String get copyingTerminalOutput => _en ? 'Copying output...' : '正在复制终端输出…';

  /// Localized copy terminal output failed label.
  String get copyTerminalOutputFailed =>
      _en ? 'Failed to copy output. Retry.' : '无法复制终端输出，请重试。';

  /// Localized terminal output summary message.
  String terminalOutputSummary(int lineCount, int characterCount) {
    if (!_en) return '$lineCount 行 · $characterCount 个字符';
    final lines = lineCount == 1 ? 'line' : 'lines';
    final characters = characterCount == 1 ? 'character' : 'characters';
    return '$lineCount $lines · $characterCount $characters';
  }

  /// Localized more actions label.
  String get moreActions => _en ? 'More Actions' : '更多操作';

  /// Localized terminal appearance label.
  String get terminalAppearance => _en ? 'Terminal appearance' : '终端外观';

  /// Localized navigation shell label.
  String get navigationShell => _en ? 'Navigation' : '导航与 Shell';

  /// Localized edit control label.
  String get editControl => _en ? 'Edit/Control' : '编辑与控制';

  /// Localized function keys label.
  String get functionKeys => _en ? 'Function Keys' : '功能键';
}
