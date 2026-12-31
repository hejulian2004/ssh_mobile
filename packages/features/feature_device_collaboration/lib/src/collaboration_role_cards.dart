// Live bridge status and session control cards for desktop input sharing.
import 'package:material_ui/material_ui.dart';

import 'collaboration_studio_theme.dart';

/// Displays the two directional control cards side-by-side on desktop widths.
class CollaborationRoleGrid extends StatelessWidget {
  /// Creates a responsive two-card layout for directional control roles.
  const CollaborationRoleGrid({
    super.key,
    required this.controlPeerCard,
    required this.allowPeerCard,
  });

  /// Card showing the local-to-peer direction.
  final Widget controlPeerCard;

  /// Card showing the peer-to-local direction.
  final Widget allowPeerCard;

  /// Places the two directional cards in a row when space permits, or stacks them.
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 560) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: controlPeerCard),
              const SizedBox(width: 14),
              Expanded(child: allowPeerCard),
            ],
          );
        }
        return Column(
          children: [
            controlPeerCard,
            const SizedBox(height: 12),
            allowPeerCard,
          ],
        );
      },
    );
  }
}

/// One side of a directional input-sharing pair.
typedef CollaborationRoleSide = ({String label, String name});

/// Visual status tone rendered on [CollaborationRoleCard].
enum CollaborationBridgeTone { idle, active, reconnecting }

/// Live status badge, tone, and action controls for [CollaborationRoleCard].
typedef CollaborationBridgeStatus = ({
  String? detail,
  Widget? action,
  CollaborationBridgeTone tone,
});

/// Shows the paired computers, live bridge state badge, and session actions.
class CollaborationRoleCard extends StatelessWidget {
  /// Creates a live bridge status card for the paired desktop endpoints.
  const CollaborationRoleCard({
    super.key,
    required this.controller,
    required this.controlled,
    this.status = (
      detail: null,
      action: null,
      tone: CollaborationBridgeTone.idle,
    ),
  });

  /// Local endpoint label and name.
  final CollaborationRoleSide controller;

  /// Paired remote endpoint label and name.
  final CollaborationRoleSide controlled;

  /// Live status detail, semantic tone, and action widget.
  final CollaborationBridgeStatus status;

  /// Renders the bridge topology header, live status pill, and action bar.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = CollaborationStudioTokens.of(context);
    final tone = status.tone;
    final detail = status.detail;
    final action = status.action;
    final accent = switch (tone) {
      CollaborationBridgeTone.active => tokens.liveAccent,
      CollaborationBridgeTone.reconnecting => tokens.warningAccent,
      CollaborationBridgeTone.idle => colors.onSurfaceVariant,
    };
    final borderColor = tone == CollaborationBridgeTone.idle
        ? tokens.cardBorder
        : accent.withValues(alpha: 0.45);
    return DecoratedBox(
      decoration: tokens.cardDecoration(borderColor: borderColor),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _EndpointTile(
                    icon: Icons.desktop_windows_rounded,
                    side: controller,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: _BridgeLinkIcon(
                    accent: accent,
                    active: tone != CollaborationBridgeTone.idle,
                    tokens: tokens,
                  ),
                ),
                Expanded(
                  child: _EndpointTile(
                    icon: Icons.laptop_mac_rounded,
                    side: controlled,
                    alignEnd: true,
                  ),
                ),
              ],
            ),
            if (detail != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: tokens.isDark ? 0.16 : 0.1),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.55),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        detail,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 18),
              Divider(height: 1, color: tokens.cardBorder),
              const SizedBox(height: 16),
              action,
            ],
          ],
        ),
      ),
    );
  }
}

/// Small medallion icon connecting the local and paired endpoint columns.
class _BridgeLinkIcon extends StatelessWidget {
  const _BridgeLinkIcon({
    required this.accent,
    required this.active,
    required this.tokens,
  });

  final Color accent;
  final bool active;
  final CollaborationStudioTokens tokens;

  /// Builds the centered bidirectional bridge icon badge.
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: active
            ? accent.withValues(alpha: tokens.isDark ? 0.18 : 0.12)
            : tokens.subtleFill,
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? accent.withValues(alpha: 0.35) : tokens.cardBorder,
        ),
      ),
      child: Icon(Icons.swap_horiz_rounded, size: 17, color: accent),
    );
  }
}

/// One endpoint identity block inside [CollaborationRoleCard].
class _EndpointTile extends StatelessWidget {
  const _EndpointTile({
    required this.icon,
    required this.side,
    this.alignEnd = false,
  });

  final IconData icon;
  final CollaborationRoleSide side;
  final bool alignEnd;

  /// Builds the eyebrow, device icon, and truncated computer name.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final align = alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: align,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!alignEnd) ...[
              Icon(icon, size: 13, color: colors.onSurfaceVariant),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                side.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.2,
                ),
              ),
            ),
            if (alignEnd) ...[
              const SizedBox(width: 5),
              Icon(icon, size: 13, color: colors.onSurfaceVariant),
            ],
          ],
        ),
        const SizedBox(height: 5),
        Text(
          side.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: alignEnd ? TextAlign.end : TextAlign.start,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}
