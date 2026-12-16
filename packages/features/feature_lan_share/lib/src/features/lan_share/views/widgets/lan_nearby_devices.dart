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

class _NearbyDevicesState extends State<_NearbyDevices> {
  NearbyDescriptor? _pending;
  NearbyIssue? _error;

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
          if (problem != null) _errorBanner(context, problem),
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

  /// Shows only actionable nearby errors; normal on/off state lives in header icons.
  Widget _errorBanner(BuildContext context, NearbyIssue problem) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          widget.strings.nearbyProblem(problem),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}

/// Top-right hotspot icon button reflecting whether a temporary hotspot is live.
Widget _nearbyHotspotButton(
  BuildContext context,
  LanShareViewModel vm,
  LanShareStrings strings,
) {
  final owner = vm.nearby!;
  final network = owner.network;
  // Builds the icon button with active styling when a temporary hotspot is live.
  Widget buildButton(bool active) => IconButton(
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(34, 34),
      padding: const EdgeInsets.all(6),
    ),
    isSelected: active,
    tooltip: active ? strings.hotspotActive : strings.hotspotTitle,
    icon: const Icon(Icons.wifi_tethering_rounded, size: 20),
    selectedIcon: Icon(
      Icons.wifi_tethering_rounded,
      size: 20,
      color: Theme.of(context).colorScheme.primary,
    ),
    onPressed: () => _openNearbyHotspot(context, vm, strings),
  );
  if (network == null) return buildButton(false);
  return ListenableBuilder(
    listenable: network,
    builder: (_, _) => buildButton(network.lease != null),
  );
}

/// Stops BLE discovery before opening the system-assisted hotspot dialog.
Future<void> _openNearbyHotspot(
  BuildContext context,
  LanShareViewModel vm,
  LanShareStrings strings,
) async {
  await vm.nearby?.stop();
  if (!context.mounted) return;
  await AppDialog.present<void>(
    context: context,
    builder: (_) => _NearbyNetworkDialog(vm, strings),
  );
}
