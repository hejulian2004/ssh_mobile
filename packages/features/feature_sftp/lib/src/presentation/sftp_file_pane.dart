part of 'sftp_screen.dart';

class _FilePane extends StatelessWidget {
  final SftpStrings strings;
  final SftpViewModel sftp;

  const _FilePane({required this.strings, required this.sftp});

  @override
  Widget build(BuildContext context) {
    final snapshot = context.select<SftpViewModel, _SftpPaneStatusSnapshot>(
      _SftpPaneStatusSnapshot.from,
    );

    if (snapshot.state == SftpConnectionState.disconnected) {
      return _SftpEmptyState(strings: strings);
    }

    return _DirectoryPane(
      key: ValueKey((snapshot.connectionId, snapshot.currentPath)),
      pane: this,
      snapshot: snapshot,
    );
  }
}

class _SftpDirectoryErrorCard extends StatelessWidget {
  const _SftpDirectoryErrorCard({
    required this.strings,
    required this.message,
    required this.onRetry,
    required this.dense,
  });

  final SftpStrings strings;
  final String message;
  final VoidCallback onRetry;
  final bool dense;

  /// 朗读目录加载失败原因，同时提供重试入口。
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return Semantics(
      key: const ValueKey('sftp-directory-error'),
      container: true,
      liveRegion: true,
      explicitChildNodes: true,
      label:
          '${strings.directoryLoadFailed}. ${message.isEmpty ? strings.directoryLoadFailedHint : message}',
      child: Card(
        color: Color.alphaBlend(
          colors.error.withValues(alpha: 0.08),
          colors.surfaceContainerLow,
        ),
        margin: dense
            ? const EdgeInsets.symmetric(horizontal: 8)
            : const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 520 || textScale >= 1.5;
            final details = ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!dense)
                    AppIconBadge(
                      icon: Icons.cloud_off_rounded,
                      size: 40,
                      iconSize: 20,
                      color: colors.error,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          strings.directoryLoadFailed,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.error,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (!dense) const SizedBox(height: 3),
                        Text(
                          message.isEmpty
                              ? strings.directoryLoadFailedHint
                              : message,
                          maxLines: dense ? 1 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
            final retry = FilledButton.tonalIcon(
              key: const ValueKey('sftp-directory-retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(strings.retry),
            );
            return Padding(
              padding: dense
                  ? const EdgeInsets.symmetric(horizontal: 4)
                  : const EdgeInsets.all(14),
              child: compact && !dense
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        details,
                        const SizedBox(height: 12),
                        Align(alignment: Alignment.centerRight, child: retry),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: details),
                        const SizedBox(width: 16),
                        retry,
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

enum _EntryOrder { name, size, date }

enum _EntryKind { files, folders }

/// 搜索和排序只影响当前目录的视图，切换服务器或路径时重置。
class _DirectoryPane extends StatefulWidget {
  final _FilePane pane;
  final _SftpPaneStatusSnapshot snapshot;
  const _DirectoryPane({super.key, required this.pane, required this.snapshot});

  /// 按目录维护独立的搜索和筛选状态。
  @override
  State<_DirectoryPane> createState() => _DirectoryPaneState();
}

class _DirectoryPaneState extends State<_DirectoryPane> {
  final _queryController = TextEditingController();
  final _queryFocus = FocusNode();

  /// 释放搜索栏拥有的输入控制器和焦点。
  @override
  void dispose() {
    _queryController.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  bool searching = false;
  String query = '';
  _EntryOrder? order;
  _EntryKind? kind;

  /// 退出搜索时清空查询，重新显示目录内容。
  void toggleSearch() => setState(() {
    searching = !searching;
    _queryController.clear();
    query = '';
    order = null;
    kind = null;
  });

  /// 按键盘压缩后的可用高度分配工具栏与文件区域。
  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final strings = widget.pane.strings;
    final sftp = widget.pane.sftp;
    return LayoutBuilder(
      builder: (context, box) {
        final short = box.maxHeight < 430;
        final replaceToolbar = short && searching;
        // 高度不足时允许控件区域单独滚动，给文件列表保留可点击的空间。
        final reserved = (box.maxHeight * .42).clamp(0.0, 80.0);
        final transferHeight = snapshot.activeTransfer == null
            ? 0.0
            : (box.maxHeight * .38).clamp(0.0, short ? 56.0 : 180.0);
        return Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: box.maxHeight - reserved - transferHeight,
              ),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!replaceToolbar)
                      _SftpFileToolbar(
                        location: (
                          currentPath: snapshot.currentPath,
                          disabled: snapshot.isBusy,
                          strings: strings,
                        ),
                        search: (searching: searching, onSearch: toggleSearch),
                        navigation: (
                          onAncestor: (path) {
                            if (sftp.connectionId == snapshot.connectionId &&
                                sftp.currentPath == snapshot.currentPath) {
                              sftp.openPath(path);
                            }
                          },
                          onParent: sftp.openParent,
                          onPath: () => widget.pane._showPathHistorySheet(
                            context,
                            sftp,
                            snapshot.currentPath,
                          ),
                          onRefresh: sftp.refresh,
                        ),
                        operations: (
                          onUpload: () => widget.pane._uploadFile(context),
                          onDisconnect: sftp.disconnect,
                          onSettings: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const SftpSettingsScreen(),
                            ),
                          ),
                        ),
                      ),
                    if (snapshot.isBusy && snapshot.activeTransfer == null)
                      Semantics(
                        label: strings.loadingDirectory,
                        child: const LinearProgressIndicator(minHeight: 2),
                      ),
                    if (searching) _searchRow(context, strings, replaceToolbar),
                    if (snapshot.state == SftpConnectionState.error &&
                        snapshot.errorMessage != null)
                      _SftpDirectoryErrorCard(
                        strings: strings,
                        dense: short,
                        message: snapshot.errorMessage!,
                        onRetry: () => sftp.retry(
                          onUnknownHostKey: (request) => context
                              .read<SftpHostKeyConfirmationPort>()
                              .confirm(request),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _SftpEntryList(
                filters: (query: query, order: order, kind: kind),
                operations: (
                  onEntryAction: widget.pane._handleEntryAction,
                  entryMeta: widget.pane._entryMeta,
                ),
                directory: (sftp: sftp, busy: snapshot.isBusy),
                strings: strings,
              ),
            ),
            if (snapshot.activeTransfer != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: transferHeight),
                child: SingleChildScrollView(
                  primary: false,
                  child: _SftpTransferBanner(
                    dense: short,
                    strings: strings,
                    sftp: sftp,
                    activeTransfer: snapshot.activeTransfer!,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 窄屏复用同一输入控制器，避免切换布局后丢失查询。
  Widget _searchRow(
    BuildContext context,
    SftpStrings strings,
    bool replaceToolbar,
  ) {
    return Padding(
      key: const ValueKey('sftp-search-row'),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          if (replaceToolbar)
            IconButton(
              key: const ValueKey('sftp-search'),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: toggleSearch,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          Expanded(
            child: TextField(
              controller: _queryController,
              focusNode: _queryFocus,
              autofocus: true,
              key: const ValueKey('sftp-query'),
              decoration: InputDecoration(
                hintText: strings.searchDirectory,
                prefixIcon: replaceToolbar ? null : const Icon(Icons.search),
                hintMaxLines: 1,
              ),
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            ),
          ),
          PopupMenuButton<Object>(
            key: const ValueKey('sftp-filter'),
            tooltip: strings.sortAndFilter,
            icon: Icon(
              kind != null || order != null ? Icons.filter_alt : Icons.tune,
            ),
            onSelected: (value) => setState(() {
              if (value is _EntryKind) {
                kind = kind == value ? null : value;
              }
              if (value is _EntryOrder) {
                order = order == value ? null : value;
              }
            }),
            itemBuilder: (_) => [
              for (final item in _EntryKind.values)
                CheckedPopupMenuItem<Object>(
                  value: item,
                  checked: kind == item,
                  child: Text(
                    item == _EntryKind.files
                        ? strings.filesOnly
                        : strings.foldersOnly,
                  ),
                ),
              const PopupMenuDivider(),
              for (final item in _EntryOrder.values)
                CheckedPopupMenuItem<Object>(
                  value: item,
                  checked: order == item,
                  child: Text(switch (item) {
                    _EntryOrder.name => strings.byName,
                    _EntryOrder.size => strings.bySize,
                    _EntryOrder.date => strings.byDate,
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
