// Reusable macOS System Settings-style grouped containers, sidebar rows,
// status pills, and empty-state illustration for Flow Link.

import 'package:material_ui/material_ui.dart';

import 'flow_link_theme.dart';

/// Grouped inset card with optional uppercase/small section header and trailing
/// metadata or action button, separated internally by crisp 1px hairlines.
final class MacGroupedSection extends StatelessWidget {
  /// Creates a grouped card wrapping [children] with hairline dividers.
  const MacGroupedSection({
    super.key,
    this.title,
    this.trailing,
    required this.children,
  });

  /// Optional section header displayed above the card.
  final String? title;

  /// Optional compact count or action aligned to the right of [title].
  final Widget? trailing;

  /// Rows rendered sequentially inside the rounded inset container.
  final List<Widget> children;

  /// Builds the optional section heading above a hairline-bordered card.
  @override
  Widget build(BuildContext context) {
    final palette = FlowLinkPalette.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 14,
            endIndent: 14,
            color: palette.hairline,
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null || trailing != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 7),
            child: Row(
              children: [
                if (title != null)
                  Text(
                    title!,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.subtleText,
                    ),
                  ),
                const Spacer(),
                ?trailing,
              ],
            ),
          ),
        Material(
          color: palette.cardBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: palette.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ],
    );
  }
}

/// Visual specification for one [MacSidebarNavItem] row.
typedef MacSidebarNavItemData = ({
  IconData icon,
  String label,
  bool selected,
  Widget? badge,
});

/// Interactive row inside a macOS left sidebar navigation rail.
final class MacSidebarNavItem extends StatelessWidget {
  /// Creates a sidebar item highlighting cleanly when [item.selected] is true.
  const MacSidebarNavItem({super.key, required this.item, required this.onTap});

  /// Icon, label, active state, and optional trailing badge.
  final MacSidebarNavItemData item;

  /// Invoked when clicked.
  final VoidCallback onTap;

  /// Builds the clickable rounded sidebar destination row.
  @override
  Widget build(BuildContext context) {
    final palette = FlowLinkPalette.of(context);
    final selected = item.selected;
    final fg = selected
        ? Theme.of(context).colorScheme.onSurface
        : palette.subtleText;
    return Material(
      color: selected ? palette.selectionFill : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Icon(
                item.icon,
                size: 16,
                color: selected ? palette.accent : palette.subtleText,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
              ?item.badge,
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact circular dot + status label used on device cards and sidebar.
final class MacStatusPill extends StatelessWidget {
  /// Creates a status indicator using [color] and short [label].
  const MacStatusPill({super.key, required this.color, required this.label});

  /// Semantic status color.
  final Color color;

  /// Concise status string.
  final String label;

  /// Builds the tinted pill badge pairing a dot with [label].
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    ),
  );
}

/// Quiet toolbar icon button framed in subtle hover background for macOS headers.
final class MacToolbarIconButton extends StatelessWidget {
  /// Creates a compact desktop toolbar action.
  const MacToolbarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  /// Button icon.
  final IconData icon;

  /// Accessibility and hover tooltip.
  final String tooltip;

  /// Callback when tapped; null disables the button.
  final VoidCallback? onPressed;

  /// Builds the tooltip-wrapped toolbar icon button with muted disabled state.
  @override
  Widget build(BuildContext context) {
    final palette = FlowLinkPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onPressed,
          child: SizedBox(
            width: 30,
            height: 28,
            child: Icon(
              icon,
              size: 16.5,
              color: onPressed == null
                  ? palette.subtleText.withValues(alpha: 0.45)
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal dual-display link illustration anchoring the empty device list.
final class MacDisplayLinkGlyph extends StatelessWidget {
  /// Creates the signature twin-screen cursor-link graphic.
  const MacDisplayLinkGlyph({super.key});

  /// Builds the twin-display vector glyph indicating cross-screen control.
  @override
  Widget build(BuildContext context) {
    final palette = FlowLinkPalette.of(context);
    return SizedBox(
      width: 148,
      height: 54,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _displayFrame(palette, active: true),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                _linkDot(palette.accent.withValues(alpha: 0.45)),
                const SizedBox(width: 4),
                Icon(Icons.near_me_rounded, size: 14, color: palette.accent),
                const SizedBox(width: 4),
                _linkDot(palette.accent.withValues(alpha: 0.45)),
              ],
            ),
          ),
          _displayFrame(palette, active: false),
        ],
      ),
    );
  }

  /// Renders one miniature bezel silhouette representing a computer display.
  Widget _displayFrame(FlowLinkPalette palette, {required bool active}) =>
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 50,
            height: 34,
            decoration: BoxDecoration(
              color: active
                  ? palette.accent.withValues(alpha: 0.08)
                  : palette.controlBackground,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active
                    ? palette.accent.withValues(alpha: 0.45)
                    : palette.hairline,
                width: 1.2,
              ),
            ),
            child: Center(
              child: Container(
                width: 18,
                height: 2,
                decoration: BoxDecoration(
                  color: active
                      ? palette.accent.withValues(alpha: 0.45)
                      : palette.subtleText.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Container(
            width: 16,
            height: 2.5,
            decoration: BoxDecoration(
              color: palette.hairline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      );

  /// Renders one small dotted-path connector bead between displays.
  Widget _linkDot(Color color) => Container(
    width: 3.5,
    height: 3.5,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
