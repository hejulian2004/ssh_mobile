// Grouped device-list view, permission banner, and empty state for Flow Link's
// minimalist macOS desktop console.

import 'package:app_ui/app_ui.dart';
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';

import 'flow_link_sidebar.dart';
import 'flow_link_theme.dart';
import 'flow_link_window_chrome.dart';
import 'input_app_strings.dart';

/// Render state snapshot and live phase readers for [FlowLinkDevicesView].
typedef FlowLinkDevicesState = ({
  bool loading,
  bool initFailed,
  bool unsupportedWayland,
  FlowLinkPermissionStatus permissions,
  List<LanPeerViewState> paired,
  List<LanPeerViewState> nearby,
  CollaborationPhase Function(String peerId) phaseFor,
  bool Function(String peerId) reconnectingFor,
});

/// User-triggered callbacks wired from the parent console to [FlowLinkDevicesView].
typedef FlowLinkDevicesActions = ({
  ValueChanged<String> onRequestPermission,
  ValueChanged<LanPeerViewState> onOpenCollaboration,
  ValueChanged<LanPeerViewState> onPair,
  ValueChanged<LanPeerViewState> onUnpair,
  VoidCallback onManualAdd,
  VoidCallback onScan,
});

/// Displays readiness banners, paired computers, nearby LAN peers, and the
/// empty-state card inside a centered max-width column.
final class FlowLinkDevicesView extends StatelessWidget {
  /// Creates the devices view wired to parent session and pairing callbacks.
  const FlowLinkDevicesView({
    super.key,
    required this.strings,
    required this.state,
    required this.actions,
  });

  /// Active localization bundle.
  final InputAppStrings strings;

  /// Current loading, permission, device-list, and phase-lookup state.
  final FlowLinkDevicesState state;

  /// Action callbacks invoked by banners, rows, and empty-state buttons.
  final FlowLinkDevicesActions actions;

  /// Builds the loading/error state or centered list of banners and peer groups.
  @override
  Widget build(BuildContext context) {
    final palette = FlowLinkPalette.of(context);
    if (state.initFailed) {
      return Center(child: Text(strings.lanShareInitializationFailed));
    }
    if (state.loading) {
      return const Center(child: AppLoadingIndicator(strokeWidth: 2));
    }
    final paired = state.paired;
    final nearby = state.nearby;
    final permissions = state.permissions;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: [
            if (state.unsupportedWayland) ...[
              _noticeBanner(
                context,
                color: palette.danger,
                icon: Icons.warning_amber_rounded,
                title: strings.linuxWaylandNotice,
              ),
              const SizedBox(height: 16),
            ],
            if (permissions.supported && !permissions.allGranted) ...[
              _permissionsBanner(context, palette),
              const SizedBox(height: 18),
            ],
            if (paired.isEmpty && nearby.isEmpty) _emptyCard(context, palette),
            if (paired.isNotEmpty) ...[
              MacGroupedSection(
                title: strings.pairedDevicesSection,
                trailing: Text(
                  '${paired.length}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.subtleText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                children: [
                  for (final peer in paired) _pairedRow(palette, peer),
                ],
              ),
              const SizedBox(height: 20),
            ],
            if (nearby.isNotEmpty)
              MacGroupedSection(
                title: strings.discoveredDevicesSection,
                trailing: TextButton(
                  onPressed: actions.onScan,
                  child: Text(strings.lanShareScan),
                ),
                children: [
                  for (final peer in nearby) _nearbyRow(palette, peer),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Renders the actionable banner prompting missing macOS input permissions.
  Widget _permissionsBanner(BuildContext context, FlowLinkPalette palette) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.warning.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.warning.withValues(alpha: 0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 16, color: palette.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.permissionsRequiredTitle,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              strings.permissionsRequiredBody,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!state.permissions.listenGranted)
                  OutlinedButton(
                    onPressed: () => actions.onRequestPermission('listen'),
                    child: Text(strings.permissionInputMonitoring),
                  ),
                if (!state.permissions.postGranted)
                  OutlinedButton(
                    onPressed: () => actions.onRequestPermission('post'),
                    child: Text(strings.permissionAccessibility),
                  ),
              ],
            ),
          ],
        ),
      );

  /// Renders a calm single-line warning banner.
  Widget _noticeBanner(
    BuildContext context, {
    required Color color,
    required IconData icon,
    required String title,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: color),
          ),
        ),
      ],
    ),
  );

  /// Renders the signature empty-state card with direct scan and manual CTAs.
  Widget _emptyCard(BuildContext context, FlowLinkPalette palette) => Container(
    padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 28),
    decoration: BoxDecoration(
      color: palette.cardBackground,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: palette.hairline),
    ),
    child: Column(
      children: [
        const MacDisplayLinkGlyph(),
        const SizedBox(height: 18),
        Text(
          strings.lanShareNoDevices,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(
            strings.emptyDevicesHint,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: actions.onManualAdd,
              icon: const Icon(Icons.add_link, size: 15),
              label: Text(strings.manualAdd),
            ),
            OutlinedButton.icon(
              onPressed: actions.onScan,
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: Text(strings.refreshDiscovery),
            ),
          ],
        ),
      ],
    ),
  );

  /// Renders one trusted paired computer row inside a grouped card.
  Widget _pairedRow(FlowLinkPalette palette, LanPeerViewState peer) {
    final status = _phaseMeta(
      palette,
      state.phaseFor(peer.deviceId),
      state.reconnectingFor(peer.deviceId),
      peer.isOnline,
    );
    final endpoint = peer.discovery == null
        ? ''
        : '${peer.discovery!.ip} · ${peer.discovery!.controlPort}';
    return InkWell(
      onTap: () => actions.onOpenCollaboration(peer),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            _deviceGlyph(palette, peer.discovery?.os, active: peer.isOnline),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    peer.displayAlias,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (endpoint.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      endpoint,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.subtleText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            MacStatusPill(color: status.color, label: status.label),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => actions.onOpenCollaboration(peer),
              child: Text(strings.configureSharing),
            ),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_horiz_rounded,
                size: 17,
                color: palette.subtleText,
              ),
              onSelected: (value) {
                if (value == 'unpair') actions.onUnpair(peer);
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'unpair',
                  child: Text(strings.lanShareForgetDevice),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Renders one nearby unpaired computer row inside a grouped card.
  Widget _nearbyRow(FlowLinkPalette palette, LanPeerViewState peer) {
    final discovery = peer.discovery;
    final meta = discovery == null
        ? (peer.isOnline ? strings.lanShareOnline : strings.lanShareOffline)
        : '${discovery.ip} · ${discovery.controlPort}';
    return InkWell(
      onTap: () => actions.onPair(peer),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            _deviceGlyph(palette, discovery?.os, active: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    peer.displayAlias,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.subtleText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: () => actions.onPair(peer),
              child: Text(strings.pairDevice),
            ),
          ],
        ),
      ),
    );
  }

  /// Renders a restrained rounded-square device icon badge keyed by OS.
  Widget _deviceGlyph(
    FlowLinkPalette palette,
    String? os, {
    required bool active,
  }) {
    final lower = (os ?? '').toLowerCase();
    final icon = lower.contains('mac')
        ? Icons.laptop_mac_rounded
        : lower.contains('win')
        ? Icons.desktop_windows_rounded
        : Icons.computer_rounded;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: active
            ? palette.accent.withValues(alpha: 0.12)
            : palette.controlBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: active
              ? palette.accent.withValues(alpha: 0.22)
              : palette.hairline,
        ),
      ),
      child: Icon(
        icon,
        size: 17,
        color: active ? palette.accent : palette.subtleText,
      ),
    );
  }

  /// Returns localized status text and color for a paired computer pill.
  ({String label, Color color}) _phaseMeta(
    FlowLinkPalette palette,
    CollaborationPhase phase,
    bool reconnecting,
    bool online,
  ) {
    if (reconnecting) {
      return (label: strings.statusReconnecting, color: palette.warning);
    }
    return switch (phase) {
      CollaborationPhase.controlling || CollaborationPhase.crossing => (
        label: strings.statusControlling,
        color: palette.accent,
      ),
      CollaborationPhase.receiving => (
        label: strings.statusReceiving,
        color: palette.positive,
      ),
      CollaborationPhase.ready ||
      CollaborationPhase.local ||
      CollaborationPhase.standby => (
        label: strings.statusReady,
        color: palette.positive,
      ),
      CollaborationPhase.connecting => (
        label: strings.statusReconnecting,
        color: palette.warning,
      ),
      _ => (
        label: online ? strings.lanShareOnline : strings.lanShareOffline,
        color: online ? palette.positive : palette.subtleText,
      ),
    };
  }
}
