part of '../lan_share_screen.dart';

extension _LanShareDevices on _LanShareScreenState {
  Widget _buildRadarView(
    BuildContext context,
    LanShareStrings strings,
    LanShareViewModel vm,
  ) {
    final owner = vm.nearby;
    if (owner == null) return _lanCards(strings, vm);
    return _NearbyDevices(
      vm: vm,
      strings: strings,
      content: (results) => _lanCards(strings, vm, nearby: results),
      open: (peer) {
        if (vm.peerStateFor(peer.deviceId)?.isTrusted == true) {
          _openTrustedPeer(context, peer.deviceId, peer.alias);
        } else {
          unawaited(_requestPairingWithFeedback(context, vm, peer, strings));
        }
      },
    );
  }

  /// Opens input sharing directly in lightweight mode, or device chat in full mode.
  void _openTrustedPeer(BuildContext context, String id, String alias) {
    if (widget.lightweightMode) {
      final inputSharing = context.read<LanShareInputSharingPort?>();
      if (inputSharing != null && inputSharing.canConfigureInputSharing(id)) {
        unawaited(inputSharing.openInputSharing(id, alias));
      }
      return;
    }
    _openChat(context, id, alias);
  }

  /// Reuse the existing device chat after a pinned TLS observation.
  void _openChat(BuildContext context, String id, String alias) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LanShareFeatureScope(
          child: LanChatScreen(targetDeviceId: id, initialAlias: alias),
        ),
      ),
    );
  }

  /// Ordinary LAN cards retain their ordering and explicit unpair controls.
  Widget _lanCards(
    LanShareStrings strings,
    LanShareViewModel vm, {
    _NearbyResults? nearby,
  }) {
    final peers = vm.peerStates;
    final other = nearby?.other ?? const <NearbyDescriptor>[];
    if (peers.isEmpty && other.isEmpty) {
      return _emptyDiscovery(strings, vm);
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 52),
      itemCount: peers.length + other.length,
      itemBuilder: (context, index) {
        if (index < other.length) {
          final hint = other[index];
          return _nearbyCard(strings, hint, nearby!);
        }
        final state = peers[index - other.length];
        final hint = nearby?.linked[state.peerId];
        final device = state.discovery;
        return Provider<NearbyDescriptor?>.value(
          key: ValueKey(state.peerId),
          value: hint,
          child: LanPeerDeviceCard(
            peer: state,
            strings: strings,
            isConnecting: vm.isPairingConnecting(state.peerId),
            onCancel: () => vm.cancelPairingConnection(state.peerId),
            onUnpair: state.isTrusted
                ? () async {
                    if (!await confirmLanPeerUnpair(context, state, strings) ||
                        !context.mounted) {
                      return;
                    }
                    final result = await lanUiIgnored(
                      vm.forgetDevice(state.peerId),
                    );
                    if (result.failure != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(strings.lanDeviceUnpairFailed)),
                      );
                    }
                  }
                : null,
            onTap: () async {
              if (widget.lightweightMode &&
                  state.isTrusted &&
                  device == null &&
                  hint != null &&
                  nearby != null) {
                nearby.select(hint);
              } else if (state.isTrusted) {
                _openTrustedPeer(context, state.peerId, state.displayAlias);
              } else if (device != null) {
                await _requestPairingWithFeedback(context, vm, device, strings);
              }
            },
          ),
        );
      },
    );
  }

  /// Explain the current discovery state and offer a retry on LAN errors.
  Widget _emptyDiscovery(LanShareStrings strings, LanShareViewModel vm) {
    final owner = vm.nearby;
    if (owner != null && (owner.remaining > 0 || owner.starting)) {
      return AppEmptyState(
        icon: Icons.bluetooth_searching_rounded,
        title: strings.nearbySearching,
        message: strings.nearbyOtherDevice,
      );
    }
    final failed = !vm.isScanning && vm.lastScanError != null;
    final message = switch ((failed, vm.isScanning)) {
      (true, _) => strings.localScanFailed,
      (_, false) =>
        owner == null
            ? strings.lanShareRadarStoppedHint
            : strings.discoveryPaused,
      _ => owner == null ? strings.lanShareRadarHint : strings.localScanHint,
    };
    return AppEmptyState(
      icon: failed ? Icons.wifi_off_rounded : Icons.radar_rounded,
      title: strings.lanShareNoDevices,
      message: message,
      action: failed
          ? TextButton.icon(
              onPressed: () => vm.startScanning(),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(strings.localRetry),
            )
          : null,
    );
  }

  /// Unverified observations share the list geometry without online or trust badges.
  Widget _nearbyCard(
    LanShareStrings strings,
    NearbyDescriptor hint,
    _NearbyResults results,
  ) {
    final waiting = identical(results.pending, hint);
    return InkWell(
      key: ValueKey(hint.nonce),
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      onTap: results.pending == null ? () => results.select(hint) : null,
      child: LanDeviceRow(
        device: (name: hint.alias, icon: Icons.bluetooth_rounded),
        details: Text(strings.deviceNetworkLabel(hint.os)),
        trailing: waiting
            ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
            : const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}
