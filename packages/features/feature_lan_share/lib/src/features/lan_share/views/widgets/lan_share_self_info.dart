import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/lan_share_ports.dart';

class LanSelfDeviceInfoBar extends StatelessWidget {
  const LanSelfDeviceInfoBar({
    super.key,
    required this.alias,
    required this.strings,
    required this.interfaces,
    required this.onSelect,
    required this.onRefresh,
    this.customIp,
    this.selection,
    this.refreshing = false,
  });
  final String alias;
  final LanShareStrings strings;
  final Future<Map<String, String>> interfaces;
  final String? customIp;
  final LanShareLocalAddressSelectionResult? selection;
  final bool refreshing;
  final VoidCallback onSelect;
  final VoidCallback onRefresh;
  Widget _addressLine(
    BuildContext context,
    AsyncSnapshot<Map<String, String>> snapshot,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return RichText(
      maxLines: 1,
      text: TextSpan(
        children: _selfDeviceSpans(
          _SelfDeviceSpanStyle(
            theme: theme,
            colors: colors,
            strings: strings,
            alias: alias,
          ),
          ipMap: snapshot.data ?? {},
          customIp: customIp,
          selection: selection,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.primary.withValues(alpha: 0.18)),
        ),
        child: Row(
          children: [
            Icon(
              Icons.perm_device_info_rounded,
              size: 16,
              color: colors.primary.withValues(alpha: 0.75),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: onSelect,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 4,
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: FutureBuilder<Map<String, String>>(
                      future: interfaces,
                      builder: _addressLine,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: refreshing ? null : onRefresh,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: refreshing
                    ? AppLoadingIndicator(
                        size: 14,
                        strokeWidth: 1.5,
                        color: colors.primary.withValues(alpha: 0.7),
                      )
                    : Icon(
                        Icons.refresh_rounded,
                        size: 16,
                        color: colors.primary.withValues(alpha: 0.6),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _SelfDeviceSpanStyle {
  const _SelfDeviceSpanStyle({
    required this.theme,
    required this.colors,
    required this.strings,
    required this.alias,
  });

  final ThemeData theme;
  final ColorScheme colors;
  final LanShareStrings strings;
  final String alias;
}

List<InlineSpan> _selfDeviceSpans(
  _SelfDeviceSpanStyle style, {
  required Map<String, String> ipMap,
  required String? customIp,
  required LanShareLocalAddressSelectionResult? selection,
}) {
  final theme = style.theme;
  final colors = style.colors;
  final strings = style.strings;
  final label = strings.isEnglish ? 'This Device: ' : '本机设备：';
  final automaticIp = selection is LanShareLocalAddressSelected
      ? selection.candidate.address
      : null;
  final spans = <InlineSpan>[
    TextSpan(
      text: label,
      style: theme.textTheme.labelSmall?.copyWith(
        color: colors.primary.withValues(alpha: 0.7),
        fontWeight: FontWeight.w500,
      ),
    ),
    TextSpan(
      text: style.alias,
      style: theme.textTheme.labelMedium?.copyWith(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
  ];
  final ips = ipMap.keys.toList();
  if (ips.isEmpty) {
    spans.add(
      TextSpan(
        text: '  ${strings.isEnglish ? "Loading…" : "获取中…"}',
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    return spans;
  }
  spans.add(const TextSpan(text: '  '));
  for (var i = 0; i < ips.length; i++) {
    final ip = ips[i];
    final isSelected =
        customIp == ip || (customIp == null && automaticIp == ip);
    spans.add(
      TextSpan(
        text: ip,
        style: theme.textTheme.labelSmall?.copyWith(
          color: isSelected ? colors.primary : colors.onSurfaceVariant,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
    if (isSelected) {
      spans.add(
        TextSpan(
          text: '(${strings.isEnglish ? "active" : "使用中"})',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.primary,
            fontSize: 9,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }
    if (i < ips.length - 1) {
      spans.add(
        TextSpan(
          text: ' · ',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant.withValues(alpha: 0.5),
          ),
        ),
      );
    }
  }
  return spans;
}
