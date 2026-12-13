part of '../lan_share_screen.dart';

extension _LanShareHistory on _LanShareScreenState {
  Widget _buildHistoryView(
    BuildContext context,
    LanShareStrings strings,
    LanShareViewModel vm,
  ) {
    if (vm.history.isEmpty) {
      return AppEmptyState(
        icon: Icons.history_rounded,
        title: strings.lanShareTransferHistory,
        message: strings.lanShareNoHistory,
      );
    }

    final Map<String, List<LanMessage>> grouped = {};

    for (final msg in vm.history) {
      final otherId = msg.isIncoming ? msg.senderId : msg.receiverId;
      if (otherId.isEmpty) continue;
      grouped.putIfAbsent(otherId, () => []).add(msg);
    }

    final sessions = [
      for (final entry in grouped.entries)
        _historySession(entry.key, entry.value, vm),
    ];

    sessions.sort(
      (a, b) => b.lastMessage.createdAt.compareTo(a.lastMessage.createdAt),
    );

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: sessions.length,
      itemBuilder: (context, index) =>
          _historyTile(context, strings, vm, sessions[index]),
    );
  }

  _ChatSession _historySession(
    String otherId,
    List<LanMessage> msgs,
    LanShareViewModel vm,
  ) {
    final lastMsg = msgs.first;
    final peerState = vm.peerStateFor(otherId);
    final onlineDev = peerState?.discovery;
    var alias = 'Unknown Device';
    var osName = 'Unknown OS';
    if (peerState != null) {
      alias = peerState.displayAlias;
      osName = onlineDev?.os ?? osName;
    } else {
      alias = _historyAliasWithoutPeer(msgs, lastMsg, vm);
    }
    return _ChatSession(
      deviceId: otherId,
      alias: alias,
      osName: osName,
      lastMessage: lastMsg,
      isOnline: vm.isDeviceConnected(otherId),
    );
  }

  String _historyAliasWithoutPeer(
    List<LanMessage> msgs,
    LanMessage lastMsg,
    LanShareViewModel vm,
  ) {
    for (final message in msgs) {
      if (message.isIncoming) return message.senderAlias;
    }
    return lastMsg.senderAlias != vm.discoveryService.currentDeviceAlias
        ? lastMsg.senderAlias
        : 'Device';
  }

  Widget _historyTile(
    BuildContext context,
    LanShareStrings strings,
    LanShareViewModel vm,
    _ChatSession session,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GestureDetector(
        onTap: () => _openHistorySession(context, strings, vm, session),
        child: AppSectionCard(
          title: session.alias,
          subtitle:
              '${_formatDateTime(session.lastMessage.createdAt)}${session.lastMessage.transportRouteSuffix(directLabel: strings.lanRouteDirect, relayLabel: strings.lanRouteRelay)}',
          icon: session.isOnline
              ? Icons.online_prediction_rounded
              : Icons.devices_other_rounded,
          trailing: _historyTrailing(context, strings, vm, session),
        ),
      ),
    );
  }

  Future<void> _openHistorySession(
    BuildContext context,
    LanShareStrings strings,
    LanShareViewModel vm,
    _ChatSession session,
  ) async {
    final paired = await vm.isDevicePaired(session.deviceId);
    if (!context.mounted) return;
    if (paired) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LanShareFeatureScope(
            child: LanChatScreen(
              targetDeviceId: session.deviceId,
              initialAlias: session.alias,
            ),
          ),
        ),
      );
      return;
    }
    final targetDevice = vm.peerStateFor(session.deviceId)?.discovery;
    if (targetDevice == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.lanShareOffline)));
      return;
    }
    await _requestPairingWithFeedback(context, vm, targetDevice, strings);
  }

  Widget _historyTrailing(
    BuildContext context,
    LanShareStrings strings,
    LanShareViewModel vm,
    _ChatSession session,
  ) {
    final statusColors = AppStatusColors.of(context);
    final statusColor = session.isOnline
        ? statusColors.success
        : statusColors.neutral;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: AppSpacing.sm,
          height: AppSpacing.sm,
          decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          session.isOnline ? strings.lanShareOnline : strings.lanShareOffline,
          style: context.typography.metadata.copyWith(
            color: statusColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        if (_activeDeleteDeviceId == session.deviceId) ...[
          IconButton(
            icon: const Icon(Icons.close_rounded),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () {
              _refreshView(() {
                _activeDeleteDeviceId = null;
              });
            },
          ),
          const SizedBox(width: 12),
          IconButton(
            icon: Icon(
              Icons.delete_forever_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () =>
                _confirmClearHistory(context, strings, vm, session),
          ),
        ] else ...[
          IconButton(
            icon: const Icon(Icons.expand_more_rounded),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () {
              _refreshView(() {
                _activeDeleteDeviceId = session.deviceId;
              });
            },
          ),
        ],
      ],
    );
  }

  Future<void> _confirmClearHistory(
    BuildContext context,
    LanShareStrings strings,
    LanShareViewModel vm,
    _ChatSession session,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog.alert(
        title: Text(strings.lanShareClearChatHistory),
        content: Text(strings.deleteConnectionConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await vm.clearChatHistory(session.deviceId);
      if (!mounted) return;
      _refreshView(() {
        _activeDeleteDeviceId = null;
      });
    }
  }

  String _formatDateTime(DateTime dateTime) {
    final year = dateTime.year;
    final month = dateTime.month.toString().padLeft(2, '0');
    final day = dateTime.day.toString().padLeft(2, '0');
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute';
  }
}
