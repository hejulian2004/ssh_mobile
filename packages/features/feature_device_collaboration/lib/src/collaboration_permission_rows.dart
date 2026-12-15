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
    return Column(
      children: [
        for (final kind in kinds) ...[
          const SizedBox(height: 16),
          _PermissionRow(
            kind: kind,
            busy: busy,
            onOpen: onOpen,
            onRefresh: onRefresh,
          ),
        ],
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
    return ListTile(
      tileColor: Theme.of(context).colorScheme.secondaryContainer,
      leading: const Icon(Icons.lock_open_outlined),
      title: Text(title),
      subtitle: Text(detail),
      trailing: IconButton(
        tooltip: chinese ? '刷新' : 'Refresh',
        onPressed: busy ? null : () => onRefresh(),
        icon: const Icon(Icons.refresh),
      ),
      onTap: busy ? null : () => onOpen(kind),
    );
  }
}
