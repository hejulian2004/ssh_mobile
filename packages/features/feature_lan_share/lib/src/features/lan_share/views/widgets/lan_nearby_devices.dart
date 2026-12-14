// Foreground-only radio controls and nearby observations on the devices tab.
part of '../lan_share_screen.dart';

/// Keep unverified observations out of LAN state while rendering one list.
typedef _NearbyResults = ({
  Map<String, NearbyDescriptor> linked,
  List<NearbyDescriptor> other,
  NearbyDescriptor? pending,
  ValueChanged<NearbyDescriptor> select,
});

/// The page borrows discovery while visible. Transfers belong to the receiver.
class _NearbyDevices extends StatefulWidget {
  const _NearbyDevices({
    required this.vm,
    required this.strings,
    required this.content,
    required this.open,
  });

  /// This panel is only mounted by a receiver with a radio.
  LanNearbyCoordinator get owner => vm.nearby!;
  final LanShareViewModel vm;
  final LanShareStrings strings;
  final Widget Function(_NearbyResults) content;
  final ValueChanged<LanDiscoveredPeer> open;

  /// Creates one foreground lifecycle observer.
  @override
  State<_NearbyDevices> createState() => _NearbyDevicesState();
}

class _NearbyDevicesState extends State<_NearbyDevices>
    with WidgetsBindingObserver {
  NearbyDescriptor? _pending;
  NearbyIssue? _error;

  /// Listen only while the device tab is mounted.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// System permission dialogs may briefly mark a visible app inactive.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(widget.owner.stop());
    }
  }

  /// Stop when navigation covers the list even if Flutter keeps it mounted.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) {
      final owner = widget.owner;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(owner.stop());
      });
    }
  }

  /// Release the discovery window without notifying descendants mid-unmount.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final owner = widget.owner;
    scheduleMicrotask(owner.stop);
    super.dispose();
  }

  /// Resolve only on selection and ignore completions after stop or navigation.
  Future<void> _select(NearbyDescriptor hint) async {
    if (_pending != null) return;
    setState(() {
      _pending = hint;
      _error = null;
    });
    try {
      final peer = await widget.vm.resolveNearby(hint);
      if (mounted && widget.owner.contains(hint)) widget.open(peer);
    } on Object catch (error) {
      if (mounted && widget.owner.contains(hint)) {
        _error = error is NearbyIssue ? error : NearbyIssue.unreachable;
      }
    } finally {
      if (mounted) {
        setState(() {
          _pending = null;
        });
      }
    }
  }

  /// Project previously verified peers onto their existing cards.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.owner,
    builder: (context, _) {
      final owner = widget.owner;
      final active = owner.remaining > 0 || owner.starting;
      final problem = owner.issue ?? (active ? _error : null);
      final peers = widget.vm.peerStates;
      final linked = <String, NearbyDescriptor>{};
      final other = <NearbyDescriptor>[];
      for (final hint in owner.observations) {
        final match = peers
            .where(
              (peer) =>
                  peer.trust != null &&
                  hint.matches(peer.peerId, peer.trust!.certificateFingerprint),
            )
            .firstOrNull;
        if (match == null) {
          other.add(hint);
        } else {
          linked[match.peerId] = hint;
        }
      }
      other.sort((a, b) => a.alias.compareTo(b.alias));
      return Column(
        children: [
          _controls(context, active, problem),
          Expanded(
            child: widget.content((
              linked: linked,
              other: other,
              pending: _pending,
              select: _select,
            )),
          ),
        ],
      );
    },
  );

  /// Present independent discovery actions together, with a single status line.
  Widget _controls(BuildContext context, bool active, NearbyIssue? problem) {
    final owner = widget.owner;
    final strings = widget.strings;
    final theme = Theme.of(context);
    final network = owner.network;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 300),
                      child: _methods(active),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (network == null)
                  _hotspot(false, constraints.maxWidth)
                else
                  ListenableBuilder(
                    listenable: network,
                    builder: (_, _) =>
                        _hotspot(network.lease != null, constraints.maxWidth),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            problem == null
                ? strings.nearbyStatus(owner.remaining, owner.starting)
                : strings.nearbyProblem(problem),
            style: theme.textTheme.bodySmall?.copyWith(
              color: problem == null
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }

  /// Toggling either method leaves the other unchanged.
  Widget _methods(bool active) {
    final vm = widget.vm;
    final owner = widget.owner;
    final strings = widget.strings;
    return Row(
      children: [
        Expanded(
          child: _toggle(
            label: strings.localDiscovery,
            icon: Icons.wifi_rounded,
            enabled: vm.isScanning,
            onTap: () {
              if (vm.isScanning) {
                vm.stopScanning();
              } else {
                vm.startScanning();
              }
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _toggle(
            label: strings.bluetoothDiscovery,
            icon: active
                ? Icons.bluetooth_searching_rounded
                : Icons.bluetooth_rounded,
            enabled: active,
            onTap: () {
              setState(() {
                _error = null;
              });
              unawaited(active ? owner.stop() : vm.startNearby());
            },
          ),
        ),
      ],
    );
  }

  /// Match both tap targets without implying that the methods are exclusive.
  Widget _toggle({
    required String label,
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      toggled: enabled,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          textStyle: Theme.of(context).textTheme.labelLarge,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: enabled
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
          backgroundColor: enabled
              ? colors.primaryContainer
              : colors.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Flexible(child: Text(label, textAlign: TextAlign.center)),
            if (enabled) ...[
              const SizedBox(width: 4),
              const Icon(Icons.check_rounded, size: 15),
            ],
          ],
        ),
      ),
    );
  }

  /// A hotspot remains manageable after the discovery window has closed.
  Widget _hotspot(bool active, double width) {
    final strings = widget.strings;
    final tooltip = active ? strings.hotspotActive : strings.hotspotTitle;
    final scaled = MediaQuery.textScalerOf(context).scale(14);
    if (width < (strings.isEnglish ? 378 : 323) || scaled > 17) {
      return IconButton(
        isSelected: active,
        tooltip: tooltip,
        icon: const Icon(Icons.wifi_tethering_rounded),
        selectedIcon: Icon(
          Icons.wifi_tethering_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
        onPressed: _openHotspot,
      );
    }
    return Tooltip(
      message: tooltip,
      child: TextButton.icon(
        onPressed: _openHotspot,
        style: TextButton.styleFrom(
          textStyle: Theme.of(context).textTheme.labelLarge,
        ),
        icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
        label: Text(active ? strings.hotspotActive : strings.hotspotShort),
      ),
    );
  }

  /// Leave discovery before opening a system-assisted network flow.
  Future<void> _openHotspot() async {
    await widget.owner.stop();
    if (!mounted) return;
    await AppDialog.present<void>(
      context: context,
      builder: (_) => _NearbyNetworkDialog(widget.vm, widget.strings),
    );
  }
}
