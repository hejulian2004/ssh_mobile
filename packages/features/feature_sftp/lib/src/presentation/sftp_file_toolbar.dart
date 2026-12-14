part of 'sftp_screen.dart';

class _SftpFileToolbar extends StatelessWidget {
  final ({String currentPath, bool disabled, SftpStrings strings}) location;
  final ({bool searching, VoidCallback onSearch}) search;
  final ({
    ValueChanged<String> onAncestor,
    VoidCallback onParent,
    VoidCallback onPath,
    VoidCallback onRefresh,
  })
  navigation;
  final ({
    VoidCallback onUpload,
    VoidCallback onDisconnect,
    VoidCallback onSettings,
  })
  operations;
  const _SftpFileToolbar({
    required this.location,
    required this.search,
    required this.navigation,
    required this.operations,
  });

  /// Dispatch only known actions and absolute ancestor paths from this menu.
  void _selectAction(String value) {
    if (value.startsWith('/')) {
      navigation.onAncestor(value);
      return;
    }
    switch (value) {
      case 'history':
        navigation.onPath();
      case 'parent':
        navigation.onParent();
      case 'settings':
        operations.onSettings();
      case 'disconnect':
        operations.onDisconnect();
      case 'refresh':
        navigation.onRefresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final uploadDisabledBackground = colors.onSurface.withValues(alpha: 0.12);
    final uploadDisabledForeground = colors.onSurface.withValues(alpha: 0.38);
    return DecoratedBox(
      key: const ValueKey('sftp-file-toolbar'),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.88),
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final expanded = constraints.maxWidth >= 720 && textScale < 1.5;
          final path =
              expanded &&
                  location.currentPath.startsWith('/') &&
                  location.currentPath.lastIndexOf('/') > 0
              ? _SftpBreadcrumbs(
                  path: location.currentPath,
                  strings: location.strings,
                  onAncestor: location.disabled ? null : navigation.onAncestor,
                  onEdit: location.disabled ? null : navigation.onPath,
                )
              : _SftpPathButton(
                  strings: location.strings,
                  path: location.currentPath,
                  enabled: !location.disabled,
                  onPressed: navigation.onPath,
                );
          final parent = _SftpToolbarIconButton(
            key: const ValueKey('sftp-parent-directory'),
            tooltip: location.strings.parentDirectory,
            icon: Icons.arrow_upward_rounded,
            onPressed: location.disabled ? null : navigation.onParent,
          );
          final history = _SftpToolbarIconButton(
            key: const ValueKey('sftp-path-history'),
            tooltip: location.strings.pathHistory,
            icon: Icons.history_rounded,
            onPressed: location.disabled ? null : navigation.onPath,
          );
          final refresh = _SftpToolbarIconButton(
            key: const ValueKey('sftp-refresh-directory'),
            tooltip: location.strings.refresh,
            icon: Icons.refresh_rounded,
            onPressed: location.disabled ? null : navigation.onRefresh,
          );
          final searchButton = _SftpToolbarIconButton(
            key: const ValueKey('sftp-search'),
            tooltip: search.searching
                ? MaterialLocalizations.of(context).closeButtonTooltip
                : location.strings.searchDirectory,
            icon: search.searching ? Icons.close_rounded : Icons.search_rounded,
            onPressed: search.onSearch,
          );
          final more = PopupMenuButton<String>(
            key: const ValueKey('sftp-more'),
            tooltip: location.strings.moreActions,
            onSelected: _selectAction,
            itemBuilder: (_) => [
              if (!expanded && constraints.maxWidth < 310)
                PopupMenuItem(
                  value: 'parent',
                  enabled: !location.disabled,
                  child: Text(location.strings.parentDirectory),
                ),
              if (!expanded &&
                  location.currentPath.startsWith('/') &&
                  location.currentPath.lastIndexOf('/') > 0)
                for (final prefix in _ancestorPaths(location.currentPath))
                  PopupMenuItem(
                    value: prefix,
                    enabled: !location.disabled,
                    child: Text(
                      prefix,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              if (!expanded)
                PopupMenuItem(
                  value: 'history',
                  enabled: !location.disabled,
                  child: Text(location.strings.pathHistory),
                ),
              if (!expanded)
                PopupMenuItem(
                  value: 'refresh',
                  enabled: !location.disabled,
                  child: Text(location.strings.refresh),
                ),
              PopupMenuItem(
                value: 'settings',
                child: Text(location.strings.sftpSettings),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                key: const ValueKey('sftp-disconnect'),
                value: 'disconnect',
                child: Text(
                  location.strings.disconnect,
                  style: TextStyle(color: colors.error),
                ),
              ),
            ],
          );
          final upload = ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: FilledButton.icon(
              key: const ValueKey('sftp-upload-file'),
              onPressed: location.disabled ? null : operations.onUpload,
              style: FilledButton.styleFrom(
                backgroundColor: colors.secondary,
                foregroundColor: colors.onSecondary,
                disabledBackgroundColor: uploadDisabledBackground,
                disabledForegroundColor: uploadDisabledForeground,
              ),
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(
                location.strings.uploadFile,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          );
          final compactUpload = SizedBox.square(
            dimension: 48,
            child: IconButton.filled(
              key: const ValueKey('sftp-upload-file'),
              tooltip: location.strings.uploadFile,
              onPressed: location.disabled ? null : operations.onUpload,
              style: IconButton.styleFrom(
                backgroundColor: colors.secondary,
                foregroundColor: colors.onSecondary,
                disabledBackgroundColor: uploadDisabledBackground,
                disabledForegroundColor: uploadDisabledForeground,
              ),
              icon: const Icon(Icons.upload_file_rounded),
            ),
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              expanded ? 12 : 8,
              12,
              expanded ? 12 : 8,
            ),
            child: expanded
                ? Row(
                    children: [
                      parent,
                      const SizedBox(width: 8),
                      Expanded(child: path),
                      const SizedBox(width: 8),
                      history,
                      const SizedBox(width: 4),
                      refresh,
                      const SizedBox(width: 8),
                      upload,
                      const SizedBox(width: 4),
                      searchButton,
                      const SizedBox(width: 4),
                      more,
                    ],
                  )
                : Row(
                    children: [
                      if (constraints.maxWidth >= 310) parent,
                      Expanded(child: path),
                      searchButton,
                      compactUpload,
                      more,
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// 生成可直接跳转的父目录绝对路径。
Iterable<String> _ancestorPaths(String path) sync* {
  yield '/';
  for (final match in RegExp(r'[^/]+/').allMatches(path)) {
    yield path.substring(0, match.end - 1);
  }
}

class _SftpPathButton extends StatelessWidget {
  const _SftpPathButton({
    required this.strings,
    required this.path,
    required this.enabled,
    required this.onPressed,
  });

  final SftpStrings strings;
  final String path;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final action = enabled ? onPressed : null;
    return Semantics(
      key: const ValueKey('sftp-path-button'),
      container: true,
      button: true,
      enabled: enabled,
      label: '${strings.inputPath}: $path',
      onTap: action,
      child: ExcludeSemantics(
        child: Material(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            side: BorderSide(color: colors.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_open_rounded,
                      size: 20,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: OverflowScrollText(
                        path,
                        selectable: false,
                        maxLines: 1,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (MediaQuery.sizeOf(context).width >= 370) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SftpToolbarIconButton extends StatelessWidget {
  const _SftpToolbarIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
  }
}

/// 只使用当前远程路径的原始前缀，不用本机路径规则转换。
class _SftpBreadcrumbs extends StatelessWidget {
  final String path;
  final SftpStrings strings;
  final ValueChanged<String>? onAncestor;
  final VoidCallback? onEdit;
  const _SftpBreadcrumbs({
    required this.path,
    required this.strings,
    required this.onAncestor,
    required this.onEdit,
  });

  /// 将路径段映射到祖先目录，保留手动输入入口。
  @override
  Widget build(BuildContext context) {
    final parts = RegExp(r'[^/]+').allMatches(path).toList();
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: Row(
              children: [
                IconButton(
                  tooltip: '/',
                  onPressed: onAncestor == null ? null : () => onAncestor!('/'),
                  icon: const Icon(Icons.folder_open_rounded),
                ),
                for (final part in parts) ...[
                  const Icon(Icons.chevron_right, size: 16),
                  TextButton(
                    onPressed: part == parts.last
                        ? onEdit
                        : onAncestor == null
                        ? null
                        : () => onAncestor!(path.substring(0, part.end)),
                    child: Text(part.group(0)!),
                  ),
                ],
              ],
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('sftp-path-button'),
          tooltip: strings.inputPath,
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
    );
  }
}
