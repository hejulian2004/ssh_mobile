// One settings row for each input permission the host has not granted.
import 'package:material_ui/material_ui.dart';

import 'collaboration_port.dart';

/// One row for each input permission the host still has to grant.
class CollaborationPermissionRows extends StatelessWidget {
  const CollaborationPermissionRows({
    required this.settings,
    required this.busy,
    required this.onOpen,
    required this.onRefresh,
  });

  final CollaborationSettings settings;
  final bool busy;
  final Future<void> Function(String kind) onOpen;
  final Future<void> Function() onRefresh;

  /// Shows the closed grants, or one generic row when the host only says no.
  @override
  Widget build(BuildContext context) {
    final kinds = settings.missing.isNotEmpty
        ? settings.missing
        : settings.permitted
        ? const <String>[]
        : const ['access'];
    if (kinds.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (var i = 0; i < kinds.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _PermissionRow(
            kind: kinds[i],
            busy: busy,
            onOpen: onOpen,
            onRefresh: onRefresh,
          ),
        ],
        const SizedBox(height: 18),
      ],
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.kind,
    required this.busy,
    required this.onOpen,
    required this.onRefresh,
  });

  final String kind;
  final bool busy;
  final Future<void> Function(String kind) onOpen;
  final Future<void> Function() onRefresh;

  /// Opens only the system list named by this row.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    final (zhTitle, enTitle, zhDetail, enDetail) = switch (kind) {
      'listen' => (
        '输入监控',
        'Input Monitoring',
        '点按打开系统设置中的输入监控。允许后重新打开应用。',
        'Opens Input Monitoring in System Settings. Allow it, then reopen the app.',
      ),
      'post' => (
        '辅助功能',
        'Accessibility',
        '点按打开系统设置中的辅助功能。允许后重新打开应用。',
        'Opens Accessibility in System Settings. Allow it, then reopen the app.',
      ),
      _ => (
        '允许系统输入权限',
        'Allow system input access',
        '点按打开系统设置并允许这项权限，然后重新打开应用。',
        'Opens System Settings for this permission. Allow it, then reopen the app.',
      ),
    };
    final title = chinese ? zhTitle : enTitle;
    final detail = chinese ? zhDetail : enDetail;
    return Material(
      color: colors.tertiaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.tertiary.withValues(alpha: 0.28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : () => onOpen(kind),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.tertiary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.lock_open_outlined,
                  size: 18,
                  color: colors.onTertiaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onTertiaryContainer,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onTertiaryContainer.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: chinese ? '刷新' : 'Refresh',
                onPressed: busy ? null : () => onRefresh(),
                icon: Icon(Icons.refresh, color: colors.onTertiaryContainer),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
