// Explicit hotspot consent and manual joins. Credentials stay in this dialog.
part of '../lan_share_screen.dart';

/// A dialog never changes an existing Wi-Fi profile or starts a network on open.
class _NearbyNetworkDialog extends StatefulWidget {
  const _NearbyNetworkDialog(this.vm, this.strings);
  final LanShareViewModel vm;
  final LanShareStrings strings;

  /// Build a private reveal state per presentation.
  @override
  State<_NearbyNetworkDialog> createState() => _NearbyNetworkDialogState();
}

class _NearbyNetworkDialogState extends State<_NearbyNetworkDialog>
    with WidgetsBindingObserver {
  bool _reveal = false;

  /// Hide credentials before the application is backgrounded.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Never restore a visible password after resuming.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _reveal) {
      setState(() {
        _reveal = false;
      });
    }
  }

  /// Stop pending creation if the user dismisses the request.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final network = widget.vm.nearby?.network;
    if (network != null && network.starting) unawaited(network.stop());
    super.dispose();
  }

  /// Show the system-assisted path even on platforms with no creation API.
  @override
  Widget build(BuildContext context) {
    final network = widget.vm.nearby?.network;
    if (network == null) return _dialog();
    return ListenableBuilder(listenable: network, builder: (_, _) => _dialog());
  }

  /// Only explicit actions may create a network, reveal its key, or stop it.
  Widget _dialog() {
    final vm = widget.vm;
    final network = vm.nearby?.network;
    final lease = network?.lease;
    final s = widget.strings;
    return AppDialog.alert(
      layout: const AppAlertLayout(scrollable: true),
      title: Text(s.hotspotTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.hotspotJoin),
          if (network != null) ...[
            const SizedBox(height: 12),
            Text(s.hotspotWarning),
            if (network.failed)
              Text(
                s.hotspotFailure,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (lease != null) ...[
              const SizedBox(height: 12),
              Text(lease.ssid, style: Theme.of(context).textTheme.titleMedium),
              if (_reveal) Text(lease.password),
              TextButton(
                onPressed: () => setState(() {
                  _reveal = !_reveal;
                }),
                child: Text(s.hotspotReveal(_reveal)),
              ),
            ],
            if (network.starting) const LinearProgressIndicator(),
            OutlinedButton(
              onPressed: () async {
                setState(() {
                  _reveal = false;
                });
                if (lease != null || network.starting) {
                  await network.stop();
                } else {
                  await network.create(
                    busy: () => vm.history.any(
                      (m) =>
                          m.status == LanTransferStatus.transferring ||
                          m.status == LanTransferStatus.connecting,
                    ),
                  );
                }
              },
              child: Text(s.hotspotAction(network.starting || lease != null)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
