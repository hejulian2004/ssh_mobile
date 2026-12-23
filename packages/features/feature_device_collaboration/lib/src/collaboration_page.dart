// Presents display placement, permission prompts and peer session controls.
import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'collaboration_permission_rows.dart';
import 'collaboration_port.dart';
import 'collaboration_role_cards.dart';
import 'collaboration_settings_card.dart';

class CollaborationPage extends StatefulWidget {
  const CollaborationPage({
    super.key,
    required this.port,
    required this.peerId,
    required this.peerName,
  });

  final CollaborationPort port;
  final String peerId;
  final String peerName;

  /// Creates route-local state for the selected peer.
  @override
  State<CollaborationPage> createState() => _CollaborationPageState();
}

class _CollaborationPageState extends State<CollaborationPage>
    with WidgetsBindingObserver {
  CollaborationSettings? _settings;
  CollaborationLayout? _draft;
  bool _busy = true;
  bool _loadError = false;
  CollaborationResult _result = CollaborationResult.ok;
  CollaborationPhase _lastPhase = CollaborationPhase.off;

  /// Selects Chinese copy for Chinese locales.
  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

  /// Chooses the localized label for this route.
  String label(String chinese, String english) => _zh ? chinese : english;

  /// Observes session and app changes before loading the initial settings.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastPhase = widget.port.phaseFor(widget.peerId);
    widget.port.addListener(_onPortChanged);
    _run(() async {
      await _load();
      return CollaborationResult.ok;
    });
  }

  /// Removes observers when leaving the collaboration route.
  @override
  void dispose() {
    widget.port.removeListener(_onPortChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Refreshes displays when the native session detaches or re-attaches
  /// (such as during a monitor hot-plug).
  void _onPortChanged() {
    final phase = widget.port.phaseFor(widget.peerId);
    final changed =
        phase == _lastPhase ||
        phase == CollaborationPhase.off ||
        _lastPhase == CollaborationPhase.off;
    final recovered =
        _sessionActive(phase) && _result != CollaborationResult.ok;
    _lastPhase = phase;
    if (recovered && mounted) {
      setState(() => _result = CollaborationResult.ok);
    }
    if (changed && !_busy && mounted) {
      _reload();
    }
  }

  /// Re-checks system permissions when returning from System Settings so
  /// newly granted permission banners disappear automatically.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_busy &&
        _settings != null &&
        (!_settings!.permitted || _settings!.missing.isNotEmpty)) {
      _reload();
    }
  }

  /// Keeps a draft on refresh only while its display is still connected.
  Future<void> _load({bool keepDraft = false}) async {
    final settings = await widget.port.settings(widget.peerId);
    if (!mounted) return;
    setState(() {
      final previous = _settings?.layout;
      _settings = settings;
      _loadError = false;
      if (keepDraft &&
          _draft != null &&
          settings.displays.any((d) => d.id == _draft!.displayId)) {
        final saved = settings.layout;
        if (previous != null && saved != null && saved != previous) {
          _draft = _draft!.mergePeerSettings(previous, saved);
        }
        return;
      }
      final saved = settings.layout;
      if (saved != null &&
          settings.displays.any((d) => d.id == saved.displayId)) {
        _draft = saved;
      } else if (saved == null && settings.displays.isNotEmpty) {
        _draft = CollaborationLayout(
          displayId: settings.displays.first.id,
          edge: CollaborationEdge.right,
        );
      } else {
        _draft = null;
      }
    });
  }

  /// Tracks busy state and converts failed actions into a bounded UI result.
  Future<void> _run(Future<CollaborationResult> Function() action) async {
    setState(() => _busy = true);
    try {
      final result = await action();
      if (mounted) setState(() => _result = result);
    } catch (_) {
      if (mounted) {
        setState(() {
          _result = CollaborationResult.unavailable;
          _loadError = _settings == null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Confirms first-time access before saving the selected layout.
  Future<void> _authorize() async {
    final layout = _draft;
    if (layout == null) return;
    if (_settings?.authorized != true) {
      final confirmed = await AppConfirmDialog.show(
        context,
        title: label('授权键鼠共享', 'Allow keyboard and mouse sharing'),
        content: label(
          '允许「${widget.peerName}」在你登录且 SSH Mobile 运行时，通过局域网或设置中启用的蓝牙控制本机。你可随时停止或撤销授权。',
          'Allow ${widget.peerName} to use this desktop over your local network or Bluetooth (if enabled in Settings) while you are signed in and SSH Mobile is running. You can end a session or revoke access at any time.',
        ),
        cancelLabel: label('取消', 'Cancel'),
        confirmLabel: label('允许此设备', 'Allow this device'),
      );
      if (!mounted || !confirmed) return;
    }
    await _run(() async {
      final result = await widget.port.authorize(widget.peerId, layout);
      await _load(keepDraft: true);
      return result;
    });
  }

  /// Shows the initial load state or the selected peer's settings.
  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return Scaffold(
      appBar: AppBar(title: Text(label('键鼠共享', 'Keyboard and mouse'))),
      body: settings == null
          ? Center(
              child: _loadError
                  ? OutlinedButton(
                      onPressed: () => _run(() async {
                        await _load();
                        return CollaborationResult.ok;
                      }),
                      child: Text(label('重新读取显示器', 'Reload displays')),
                    )
                  : const AppLoadingIndicator(),
            )
          : ListenableBuilder(
              listenable: widget.port,
              builder: (context, _) => _content(settings),
            ),
    );
  }

  /// Builds the permission, display and session controls from current settings.
  Widget _content(CollaborationSettings settings) {
    final phase = widget.port.phaseFor(widget.peerId);
    final reconnecting = widget.port.reconnectingFor(widget.peerId);
    final layout = _draft;
    final active = _sessionActive(phase);
    final localName = label('本机', 'This computer');
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
          children: [
            CollaborationPermissionRows(
              settings: settings,
              busy: _busy,
              onOpen: _requestAccess,
              onRefresh: _reload,
            ),
            if (_busy) ...[
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(4)),
                child: LinearProgressIndicator(minHeight: 3),
              ),
              const SizedBox(height: 12),
            ],
            if (_result != CollaborationResult.ok) _resultLine(),
            CollaborationRoleCard(
              controller: (
                label: label('本机', 'This computer'),
                name: localName,
              ),
              controlled: (
                label: label('已配对设备', 'Paired device'),
                name: widget.peerName,
              ),
              detail: _roleDetail(phase, active, reconnecting),
              action: _roleAction(settings, layout, active, reconnecting),
            ),
            const SizedBox(height: 18),
            CollaborationSettingsCard(
              data: (
                settings: settings,
                layout: layout,
                peerName: widget.peerName,
                locked: _busy || active,
              ),
              onChanged: (next) => setState(() => _draft = next),
            ),
            if (settings.authorized) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => _revoke(),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                  label: Text(label('撤销授权', 'Revoke access')),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Builds the status line displayed inside the role card.
  String? _roleDetail(
    CollaborationPhase phase,
    bool active,
    bool reconnecting,
  ) {
    if (active) {
      return phase == CollaborationPhase.connecting && reconnecting
          ? label('正在自动重连…', 'Reconnecting automatically…')
          : _phase(phase);
    }
    if (reconnecting) {
      return label('正在后台自动重连…', 'Reconnecting in the background…');
    }
    return null;
  }

  /// Builds the primary role card actions for active, reconnecting, and idle states.
  Widget _roleAction(
    CollaborationSettings settings,
    CollaborationLayout? layout,
    bool active,
    bool reconnecting,
  ) {
    if (active) {
      return FilledButton.tonalIcon(
        onPressed: _busy ? null : _endSession,
        icon: const Icon(Icons.stop_rounded),
        label: Text(label('结束', 'End')),
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        if (reconnecting) ...[
          _retryButton(settings, layout),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _endSession,
            icon: const Icon(Icons.stop_rounded),
            label: Text(label('停止重连', 'Stop reconnecting')),
          ),
        ] else
          _startButton(settings, layout),
        _allowButton(settings, layout),
        if (widget.port.bluetoothEnabled && settings.authorized)
          OutlinedButton.icon(
            onPressed: _busy || !settings.permitted || layout == null
                ? null
                : () => _run(
                    () => widget.port.pairAndStart(widget.peerId, layout),
                  ),
            icon: const Icon(Icons.bluetooth_searching),
            label: Text(label('蓝牙配对并连接', 'Pair and connect via Bluetooth')),
          ),
      ],
    );
  }

  /// Triggers an immediate reconnect attempt while keep-alive is backing off.
  Widget _retryButton(
    CollaborationSettings settings,
    CollaborationLayout? layout,
  ) {
    final ready =
        !_busy && settings.permitted && settings.authorized && layout != null;
    return FilledButton.icon(
      onPressed: ready
          ? () => _run(() => widget.port.start(widget.peerId, layout))
          : null,
      icon: const Icon(Icons.refresh_rounded),
      label: Text(label('立即重试', 'Retry now')),
    );
  }

  /// Starts bidirectional keyboard/mouse sharing with the peer.
  Widget _startButton(
    CollaborationSettings settings,
    CollaborationLayout? layout,
  ) {
    final ready =
        !_busy && settings.permitted && settings.authorized && layout != null;
    return FilledButton.icon(
      onPressed: ready
          ? () => _run(() => widget.port.start(widget.peerId, layout))
          : null,
      icon: const Icon(Icons.keyboard),
      label: Text(label('开始', 'Start')),
    );
  }

  /// Saves the layout and allows the peer to control this computer.
  Widget _allowButton(
    CollaborationSettings settings,
    CollaborationLayout? layout,
  ) {
    final dirty = !settings.authorized || layout != settings.layout;
    final ready = !_busy && settings.permitted && layout != null && dirty;
    return OutlinedButton(
      onPressed: ready ? _authorize : null,
      child: Text(
        settings.authorized ? label('保存', 'Save') : label('允许', 'Allow'),
      ),
    );
  }

  /// Identifies phases in which the user can end an existing session.
  bool _sessionActive(CollaborationPhase phase) => switch (phase) {
    CollaborationPhase.connecting ||
    CollaborationPhase.local ||
    CollaborationPhase.crossing ||
    CollaborationPhase.controlling ||
    CollaborationPhase.receiving ||
    CollaborationPhase.standby => true,
    _ => false,
  };

  /// Refreshes settings without losing a valid unsaved layout.
  Future<void> _reload() => _run(() async {
    await _load(keepDraft: true);
    return CollaborationResult.ok;
  });

  /// Requests one system permission and refreshes the permission list.
  Future<void> _requestAccess(String kind) => _run(() async {
    await widget.port.requestPermission(kind);
    await _load(keepDraft: true);
    return CollaborationResult.ok;
  });

  /// Displays the latest action error in the theme's error color.
  Widget _resultLine() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        _resultMessage(),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }

  /// Stops sharing without revoking the saved grant.
  Future<void> _endSession() => _run(() async {
    await widget.port.stop(widget.peerId);
    return CollaborationResult.ok;
  });

  /// Removes access and reloads the peer's authorization state.
  Future<void> _revoke() => _run(() async {
    await widget.port.revoke(widget.peerId);
    await _load(keepDraft: true);
    return CollaborationResult.ok;
  });

  /// Describes the current connection or focus state in the active locale.
  String _phase(CollaborationPhase phase) => switch (phase) {
    CollaborationPhase.off => label('已暂停', 'Paused'),
    CollaborationPhase.ready => label('可接收', 'Ready to receive'),
    CollaborationPhase.connecting => label('正在直连', 'Connecting'),
    CollaborationPhase.local => label('控制本机', 'Controlling this computer'),
    CollaborationPhase.crossing => label('正在跨屏', 'Switching displays'),
    CollaborationPhase.controlling => label(
      '控制对端',
      'Controlling the other computer',
    ),
    CollaborationPhase.receiving => label('正在接收键鼠', 'Receiving input'),
    CollaborationPhase.standby => label('会话已连接', 'Session connected'),
    CollaborationPhase.disconnected => label('会话已断开', 'Session disconnected'),
  };

  /// Maps the last operation result to guidance for the user.
  String _resultMessage() => switch (_result) {
    CollaborationResult.ok => '',
    CollaborationResult.unavailable => label(
      '键鼠共享不可用，请检查桌面状态。',
      'Input sharing is unavailable. Check that the desktop is unlocked.',
    ),
    CollaborationResult.permission => label(
      '请先授予系统输入权限。',
      'Grant system input access first.',
    ),
    CollaborationResult.layout => label(
      '选定显示器已变化，请重新选择。',
      'The selected display has changed. Select a display again.',
    ),
    CollaborationResult.trust => label(
      '请在两台设备上授权键鼠共享。',
      'Allow keyboard and mouse sharing on both computers.',
    ),
    CollaborationResult.cancelled => label(
      '已取消蓝牙配对。',
      'Bluetooth pairing cancelled.',
    ),
    CollaborationResult.pairing => label(
      '蓝牙配对失败。请确认两台电脑已开启蓝牙，对方可被发现，再重试。',
      'Bluetooth pairing failed. Turn on Bluetooth on both computers and make the other computer discoverable.',
    ),
    CollaborationResult.route => label(
      '无法连接，请检查两端的键鼠共享设置、蓝牙配对或局域网连接。',
      'Could not connect directly. Check sharing settings, Bluetooth pairing or the LAN on both computers.',
    ),
    CollaborationResult.busy => label(
      '另一台设备已启用共享，请先结束会话。',
      'Input sharing is already enabled for another computer. End that session first.',
    ),
  };
}
