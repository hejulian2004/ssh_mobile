import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'collaboration_port.dart';
import 'display_arrangement.dart';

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

  @override
  State<CollaborationPage> createState() => _CollaborationPageState();
}

class _CollaborationPageState extends State<CollaborationPage> {
  CollaborationSettings? _settings;
  CollaborationLayout? _draft;
  bool _busy = true;
  bool _loadError = false;
  CollaborationResult _result = CollaborationResult.ok;

  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';
  String label(String chinese, String english) => _zh ? chinese : english;

  @override
  void initState() {
    super.initState();
    _run(() async {
      await _load();
      return CollaborationResult.ok;
    });
  }

  Future<void> _load({bool keepDraft = false}) async {
    final settings = await widget.port.settings(widget.peerId);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _loadError = false;
      if (keepDraft && _draft != null) return;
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

  Future<void> _authorize() async {
    final layout = _draft;
    if (layout == null) return;
    if (_settings?.authorized != true) {
      final confirmed = await AppConfirmDialog.show(
        context,
        title: label('授权键鼠共享', 'Allow keyboard and mouse sharing'),
        content: label(
          '允许「${widget.peerName}」在你登录且 SSH Mobile 运行时，通过同一局域网控制本机。你可随时停止或撤销授权。',
          'Allow ${widget.peerName} to use this desktop over your local network while you are signed in and SSH Mobile is running. You can end a session or revoke access at any time.',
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

  Widget _content(CollaborationSettings settings) {
    final phase = widget.port.phaseFor(widget.peerId);
    final layout = _draft;
    final active = _sessionActive(phase);
    final localName = label('本机', 'This computer');
    final controllerHere = _localIsController(phase);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 36),
      children: [
        if (active)
          _rolePair(
            controller: controllerHere ? localName : widget.peerName,
            controlled: controllerHere ? widget.peerName : localName,
            detail: _phase(phase),
            action: FilledButton.tonalIcon(
              onPressed: _busy ? null : () => _endSession(),
              icon: const Icon(Icons.stop_outlined),
              label: Text(label('结束', 'End')),
            ),
          )
        else ...[
          _rolePair(
            controller: localName,
            controlled: widget.peerName,
            action: _startButton(settings, layout),
          ),
          const SizedBox(height: 12),
          _rolePair(
            controller: widget.peerName,
            controlled: localName,
            action: _allowButton(settings, layout),
          ),
        ],
        if (!settings.permitted) ...[
          const SizedBox(height: 16),
          _permissionTile(),
        ],
        const SizedBox(height: 16),
        _displayField(settings, layout, active),
        if (layout == null)
          Text(label('选择一块当前连接的显示器。', 'Select a connected display.'))
        else
          _layoutEditor(layout, active),
        const SizedBox(height: 12),
        Text(
          label(
            '指针越过选定边缘后，主控设备的键鼠会切到被控设备。Ctrl + Alt + Esc 收回控制。',
            'Move the pointer through the selected edge to switch the controller onto the controlled computer. Ctrl + Alt + Esc takes control back.',
          ),
        ),
        const SizedBox(height: 16),
        if (_busy) const LinearProgressIndicator(),
        if (_result != CollaborationResult.ok) _resultLine(),
        if (settings.authorized)
          TextButton(
            onPressed: _busy ? null : () => _revoke(),
            child: Text(label('撤销授权', 'Revoke access')),
          ),
      ],
    );
  }

  /// This computer supplies the keyboard unless it is receiving the peer's.
  bool _localIsController(CollaborationPhase phase) =>
      phase != CollaborationPhase.receiving;

  /// Shows who is using the keyboard and who is receiving it.
  Widget _rolePair({
    required String controller,
    required String controlled,
    String? detail,
    Widget? action,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _roleLine(label('主控设备', 'Controller'), controller),
            const SizedBox(height: 8),
            _roleLine(label('被控设备', 'Controlled'), controlled),
            if (detail != null) ...[const SizedBox(height: 8), Text(detail)],
            if (action != null) ...[const SizedBox(height: 12), action],
          ],
        ),
      ),
    );
  }

  /// One role label beside the computer that fills it.
  Widget _roleLine(String title, String name) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        Text(name, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }

  /// Starts a session where this computer controls the peer.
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
    final ready = !_busy && settings.permitted && layout != null;
    return OutlinedButton(
      onPressed: ready ? _authorize : null,
      child: Text(
        settings.authorized ? label('保存', 'Save') : label('允许', 'Allow'),
      ),
    );
  }

  bool _sessionActive(CollaborationPhase phase) => switch (phase) {
    CollaborationPhase.connecting ||
    CollaborationPhase.local ||
    CollaborationPhase.crossing ||
    CollaborationPhase.controlling ||
    CollaborationPhase.receiving ||
    CollaborationPhase.standby => true,
    _ => false,
  };

  Widget _permissionTile() {
    return ListTile(
      tileColor: Theme.of(context).colorScheme.secondaryContainer,
      leading: const Icon(Icons.lock_open_outlined),
      title: Text(label('允许系统输入权限', 'Allow system input access')),
      subtitle: Text(
        label(
          '开启系统输入权限，返回这里刷新。',
          'Grant input access in your system settings, then refresh.',
        ),
      ),
      trailing: IconButton(
        tooltip: label('刷新', 'Refresh'),
        onPressed: _busy ? null : () => _reload(),
        icon: const Icon(Icons.refresh),
      ),
      onTap: _busy ? null : () => _requestAccess(),
    );
  }

  Future<void> _reload() => _run(() async {
    await _load(keepDraft: true);
    return CollaborationResult.ok;
  });

  Future<void> _requestAccess() => _run(() async {
    await widget.port.requestPermission();
    await _load(keepDraft: true);
    return CollaborationResult.ok;
  });

  Widget _displayField(
    CollaborationSettings settings,
    CollaborationLayout? layout,
    bool active,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: layout?.displayId,
      key: ValueKey(layout?.displayId),
      decoration: InputDecoration(
        labelText: label('本机跨屏显示器', 'Local display'),
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final display in settings.displays)
          DropdownMenuItem(
            value: display.id,
            child: Text(
              '${display.label} · ${display.width} × ${display.height}',
            ),
          ),
      ],
      onChanged: _locked(active)
          ? null
          : (id) {
              if (id == null) return;
              setState(() => _draft = _replacedDisplay(layout, id));
            },
    );
  }

  CollaborationLayout _replacedDisplay(CollaborationLayout? layout, String id) {
    return CollaborationLayout(
      displayId: id,
      edge: layout?.edge ?? CollaborationEdge.right,
      low: layout?.low ?? 0,
      high: layout?.high ?? 65535,
      shortcuts: layout?.shortcuts ?? CollaborationShortcuts.semantic,
    );
  }

  Widget _layoutEditor(CollaborationLayout layout, bool active) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        DisplayArrangement(
          layout: layout,
          labels: DisplayArrangementLabels(
            localName: label('本机', 'This computer'),
            peerName: widget.peerName,
            hint: label('拖动对端屏幕调整相对位置', 'Drag the other display into position'),
          ),
          // Dragging updates the saved edge and the span along that edge.
          onChanged: _locked(active)
              ? null
              : (next) => setState(() => _draft = next),
        ),
        const SizedBox(height: 12),
        _edgeChoices(layout, active),
        const SizedBox(height: 12),
        _shortcutChoices(layout, active),
      ],
    );
  }

  Widget _edgeChoices(CollaborationLayout layout, bool active) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (edge, name) in [
          (CollaborationEdge.left, label('左侧', 'Left')),
          (CollaborationEdge.right, label('右侧', 'Right')),
          (CollaborationEdge.top, label('上方', 'Above')),
          (CollaborationEdge.bottom, label('下方', 'Below')),
        ])
          ChoiceChip(
            label: Text(name),
            selected: layout.edge == edge,
            onSelected: _locked(active)
                ? null
                : (_) => setState(() {
                    _draft = CollaborationLayout(
                      displayId: layout.displayId,
                      edge: edge,
                      shortcuts: layout.shortcuts,
                    );
                  }),
          ),
      ],
    );
  }

  Widget _shortcutChoices(CollaborationLayout layout, bool active) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (mode, name) in [
          (CollaborationShortcuts.semantic, label('自动映射', 'Match shortcuts')),
          (CollaborationShortcuts.physical, label('物理按键', 'Physical keys')),
        ])
          ChoiceChip(
            label: Text(name),
            selected: layout.shortcuts == mode,
            onSelected: _locked(active)
                ? null
                : (_) => setState(() {
                    _draft = CollaborationLayout(
                      displayId: layout.displayId,
                      edge: layout.edge,
                      low: layout.low,
                      high: layout.high,
                      shortcuts: mode,
                    );
                  }),
          ),
      ],
    );
  }

  Widget _resultLine() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        _resultMessage(),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }

  bool _locked(bool active) => _busy || active;

  Future<void> _endSession() => _run(() async {
    await widget.port.stop(widget.peerId);
    return CollaborationResult.ok;
  });

  Future<void> _revoke() => _run(() async {
    await widget.port.revoke(widget.peerId);
    await _load(keepDraft: true);
    return CollaborationResult.ok;
  });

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
    CollaborationResult.route => label(
      '无法建立局域网直连，请确认对端在线且支持键鼠共享。',
      'Could not connect directly. Check that the other computer is online and supports input sharing.',
    ),
    CollaborationResult.busy => label(
      '另一台设备已启用共享，请先结束会话。',
      'Input sharing is already enabled for another computer. End that session first.',
    ),
  };
}
