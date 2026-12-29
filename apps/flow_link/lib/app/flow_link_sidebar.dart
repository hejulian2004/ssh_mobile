// Quiet left sidebar rail for Flow Link displaying this computer's live LAN
// identity, console navigation, and macOS permission readiness rows.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'flow_link_theme.dart';
import 'flow_link_window_chrome.dart';
import 'input_app_strings.dart';

/// Active section displayed in Flow Link's right-hand detail canvas.
enum FlowLinkSection {
  /// Paired and nearby LAN devices.
  devices,

  /// Application preferences and allowed subnets.
  settings,
}

/// Snapshot of system permissions required for desktop keyboard/mouse sharing.
@immutable
final class FlowLinkPermissionStatus {
  /// Creates a permission snapshot for the current host session.
  const FlowLinkPermissionStatus({
    required this.supported,
    required this.missing,
  });

  /// Whether the host platform reports desktop input permission states.
  final bool supported;

  /// Missing permission identifiers (e.g., `listen`, `post`).
  final List<String> missing;

  /// True when Input Monitoring is currently allowed.
  bool get listenGranted => !missing.contains('listen');

  /// True when Accessibility / event injection is currently allowed.
  bool get postGranted => !missing.contains('post');

  /// True when every required input-sharing permission is granted.
  bool get allGranted => supported && missing.isEmpty;
}

/// Identity, active destination, badge count, and permission snapshot rendered
/// in [FlowLinkSidebar].
typedef FlowLinkSidebarState = ({
  String deviceAlias,
  String localEndpoint,
  FlowLinkSection section,
  int pairedCount,
  FlowLinkPermissionStatus permissions,
});

/// Navigation and permission-request callbacks wired to [FlowLinkSidebar].
typedef FlowLinkSidebarCallbacks = ({
  ValueChanged<FlowLinkSection> onSelectSection,
  ValueChanged<String> onRequestPermission,
});

/// Fixed-width translucent-style desktop navigation rail.
final class FlowLinkSidebar extends StatelessWidget {
  /// Creates the left sidebar bound to live device and permission state.
  const FlowLinkSidebar({
    super.key,
    required this.strings,
    required this.state,
    required this.callbacks,
  });

  /// Active localization bundle.
  final InputAppStrings strings;

  /// Current local computer metadata, selected section, and permissions.
  final FlowLinkSidebarState state;

  /// Section switch and OS permission request handlers.
  final FlowLinkSidebarCallbacks callbacks;

  /// Builds the fixed-width sidebar with local node info, navigation, and
  /// footer permission readiness rows.
  @override
  Widget build(BuildContext context) {
    final palette = FlowLinkPalette.of(context);
    final topPad = Platform.isMacOS ? 40.0 : 18.0;
    final permissions = state.permissions;
    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: palette.sidebarBackground,
        border: Border(right: BorderSide(color: palette.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(12, topPad, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionLabel(context, strings.thisMacSection),
          const SizedBox(height: 6),
          _localComputerCard(context, palette),
          const SizedBox(height: 22),
          _sectionLabel(context, strings.navigationSection),
          const SizedBox(height: 6),
          MacSidebarNavItem(
            item: (
              icon: Icons.devices_rounded,
              label: strings.devicesNavLabel,
              selected: state.section == FlowLinkSection.devices,
              badge: state.pairedCount > 0
                  ? Text(
                      '${state.pairedCount}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: palette.subtleText,
                      ),
                    )
                  : null,
            ),
            onTap: () => callbacks.onSelectSection(FlowLinkSection.devices),
          ),
          const SizedBox(height: 2),
          MacSidebarNavItem(
            item: (
              icon: Icons.tune_rounded,
              label: strings.lanShareSettings,
              selected: state.section == FlowLinkSection.settings,
              badge: null,
            ),
            onTap: () => callbacks.onSelectSection(FlowLinkSection.settings),
          ),
          const Spacer(),
          if (permissions.supported) ...[
            _sectionLabel(context, strings.permissionsSection),
            const SizedBox(height: 6),
            _permissionRow(palette, (
              label: strings.permissionInputMonitoring,
              granted: permissions.listenGranted,
              kind: 'listen',
            )),
            const SizedBox(height: 4),
            _permissionRow(palette, (
              label: strings.permissionAccessibility,
              granted: permissions.postGranted,
              kind: 'post',
            )),
          ],
        ],
      ),
    );
  }

  /// Renders a compact macOS sidebar section eyebrow.
  Widget _sectionLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Text(text, style: Theme.of(context).textTheme.labelSmall),
  );

  /// Renders the signature quiet local-node card with live LAN port readout.
  Widget _localComputerCard(BuildContext context, FlowLinkPalette palette) =>
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.cardBackground.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: palette.hairline),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(
                Platform.isMacOS
                    ? Icons.laptop_mac_rounded
                    : Icons.desktop_windows_rounded,
                size: 17,
                color: palette.accent,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          state.deviceAlias,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Container(
                        width: 6.5,
                        height: 6.5,
                        decoration: BoxDecoration(
                          color: palette.positive,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    state.localEndpoint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.subtleText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  /// Renders one clickable permission readiness row in the sidebar footer.
  Widget _permissionRow(
    FlowLinkPalette palette,
    ({String label, bool granted, String kind}) item,
  ) {
    final statusColor = item.granted ? palette.positive : palette.warning;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: item.granted
            ? null
            : () => callbacks.onRequestPermission(item.kind),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Row(
            children: [
              Icon(
                item.granted ? Icons.check_circle_rounded : Icons.error_rounded,
                size: 14,
                color: statusColor,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                item.granted
                    ? strings.permissionGranted
                    : strings.permissionActionGrant,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: item.granted ? palette.subtleText : palette.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
