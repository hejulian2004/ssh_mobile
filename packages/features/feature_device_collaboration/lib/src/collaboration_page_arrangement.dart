// Local OS display arrangement state, countdown timer, and actions for
// CollaborationPage.
part of 'collaboration_page.dart';

/// Wires local OS display editing, countdown refreshes, and write outcomes.
extension _CollaborationPageArrangement on _CollaborationPageState {
  /// Starts or stops the 1-second UI tick matching the active confirmation window.
  void _syncCountdownTimer() {
    final pending = widget.port.pendingDisplayArrangement;
    if (pending == null || pending.peerId != widget.peerId) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      return;
    }
    if (_countdownTimer != null) return;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.port.pendingDisplayArrangement == null) {
        _countdownTimer?.cancel();
        _countdownTimer = null;
        if (!_busy) _reload();
      }
      // Trigger rebuild solely to update the remaining countdown seconds text.
      _updateState(() {});
    });
  }

  /// Computes whole remaining confirmation seconds, clamped at zero.
  int _remainingSeconds(CollaborationPendingArrangement? pending) {
    if (pending == null || pending.peerId != widget.peerId) return 0;
    final remainingMs = pending.expiresAt
        .difference(DateTime.now())
        .inMilliseconds;
    if (remainingMs <= 0) return 0;
    return (remainingMs / 1000).ceil();
  }

  /// Builds the optional local-display arrangement bundle for the settings card.
  CollaborationLocalArrangement _localArrangement(
    CollaborationSettings settings,
  ) {
    final pending = widget.port.pendingDisplayArrangement;
    final scopedPending = pending != null && pending.peerId == widget.peerId
        ? pending
        : null;
    return (
      mode: _arrangementMode,
      displays: _draftDisplays ?? settings.displays,
      busy: _busy,
      pending: scopedPending,
      remainingSeconds: _remainingSeconds(scopedPending),
      callbacks: (
        onModeChanged: (next) => _updateState(() {
          _arrangementMode = next;
          _displayError = null;
          if (next == CollaborationArrangementMode.peerEdge) {
            _draftDisplays = null;
          }
        }),
        onApply: () => _applyDisplays(settings),
        onDiscard: () => _updateState(() {
          _draftDisplays = null;
          _displayError = null;
        }),
        onConfirm: _confirmDisplays,
        onRevert: _revertDisplays,
      ),
      onDisplaysChanged: (next) => _updateState(() {
        _draftDisplays = next;
        _displayError = null;
      }),
    );
  }

  /// Renders a bounded local display write error line.
  Widget _displayErrorLine(String message) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  /// Translates [outcome] into localized user guidance.
  String? _displayOutcomeMessage(
    CollaborationDisplayWriteOutcome outcome,
  ) => switch (outcome) {
    CollaborationDisplayWriteOutcome.ok ||
    CollaborationDisplayWriteOutcome.none => null,
    CollaborationDisplayWriteOutcome.stale => label(
      '显示器连接状态已变化，请刷新后重试。',
      'Connected displays changed. Refresh and try again.',
    ),
    CollaborationDisplayWriteOutcome.invalid => label(
      '显示器排布无效（不能重叠或断开，且主显示器必须固定在原点）。',
      'Invalid display layout (no overlaps or gaps; primary stays at origin).',
    ),
    CollaborationDisplayWriteOutcome.unsupported => label(
      '当前平台暂不支持调整本机显示器位置。',
      'Local display arrangement is not supported on this platform.',
    ),
    CollaborationDisplayWriteOutcome.failed => label(
      '写入系统显示器排布失败，已保留原设置。',
      'Failed to apply the OS display layout. Original layout kept.',
    ),
  };

  /// Submits the draft monitor origins to the OS with 15-second auto-revert.
  Future<void> _applyDisplays(CollaborationSettings settings) async {
    final draft = _draftDisplays;
    if (draft == null) return;
    final origins = [
      for (final d in draft)
        (id: d.id, x: d.x, y: d.y, width: d.width, height: d.height),
    ];
    await _run(() async {
      final outcome = await widget.port.applyDisplayArrangement(
        widget.peerId,
        origins,
      );
      if (mounted) {
        _updateState(() {
          _displayError = _displayOutcomeMessage(outcome);
          if (outcome == CollaborationDisplayWriteOutcome.ok) {
            _draftDisplays = null;
          }
        });
      }
      _syncCountdownTimer();
      await _load(keepDraft: outcome != CollaborationDisplayWriteOutcome.ok);
      return CollaborationResult.ok;
    });
  }

  /// Confirms the pending OS display arrangement and reloads any reassigned edge.
  Future<void> _confirmDisplays() => _run(() async {
    final confirmed = await widget.port.confirmDisplayArrangement(
      widget.peerId,
    );
    if (mounted) {
      _updateState(() {
        _draftDisplays = null;
        if (confirmed) {
          _displayError = null;
          _arrangementMode = CollaborationArrangementMode.peerEdge;
        } else {
          _displayError = _displayOutcomeMessage(
            CollaborationDisplayWriteOutcome.failed,
          );
        }
      });
    }
    _syncCountdownTimer();
    await _load();
    return CollaborationResult.ok;
  });

  /// Reverts the pending OS display arrangement and reloads original coordinates.
  Future<void> _revertDisplays() => _run(() async {
    final outcome = await widget.port.revertDisplayArrangement();
    if (mounted) {
      _updateState(() {
        _draftDisplays = null;
        _displayError = _displayOutcomeMessage(outcome);
      });
    }
    _syncCountdownTimer();
    await _load();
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
