// Directional control and live session cards for desktop keyboard/mouse sharing.
import 'package:material_ui/material_ui.dart';

/// Displays the two directional control cards side-by-side on desktop widths.
class CollaborationRoleGrid extends StatelessWidget {
  const CollaborationRoleGrid({
    super.key,
    required this.controlPeerCard,
    required this.allowPeerCard,
  });

  final Widget controlPeerCard;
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

/// Shows who supplies input, who receives it, optional live phase, and action.
class CollaborationRoleCard extends StatelessWidget {
  const CollaborationRoleCard({
    required this.controller,
    required this.controlled,
    this.detail,
    this.action,
  });

  final CollaborationRoleSide controller;
  final CollaborationRoleSide controlled;
  final String? detail;
  final Widget? action;

  /// Renders the directional role pair inside a themed rounded surface card.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final highlighted = detail != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlighted
            ? colors.primaryContainer.withValues(alpha: 0.35)
            : colors.surfaceContainerLow,
        border: Border.all(
          color: highlighted
              ? colors.primary.withValues(alpha: 0.45)
              : colors.outlineVariant.withValues(alpha: 0.7),
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _RoleColumn(
                    title: controller.label,
                    name: controller.name,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: _RoleColumn(
                    title: controlled.label,
                    name: controlled.name,
                  ),
                ),
              ],
            ),
            if (detail != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  detail!,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: action),
            ],
          ],
        ),
      ),
    );
  }
}

/// One role eyebrow and truncated computer name inside [CollaborationRoleCard].
class _RoleColumn extends StatelessWidget {
  const _RoleColumn({required this.title, required this.name});

  final String title;
  final String name;

  /// Builds the stacked eyebrow and title for one side of the direction pair.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
