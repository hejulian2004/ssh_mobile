part of '../home_screen.dart';

final _kPlaceholderConnections = List.generate(
  3,
  (i) =>
      ConnectionConfig(
          id: 'placeholder-server-$i',
          name: 'Production Server ${i + 1}',
          host: '192.168.1.${100 + i}',
          username: 'admin',
        )
        ..port = 22
        ..group = 'Default',
);

final class _ServerCardPresentation {
  const _ServerCardPresentation({
    this.index = 0,
    required this.isGrid,
    this.isSkeleton = false,
  });

  final int index;
  final bool isGrid;
  final bool isSkeleton;
}

final class _ServerCardRequest {
  const _ServerCardRequest({
    required this.connection,
    required this.strings,
    required this.presentation,
  });

  final ConnectionConfig connection;
  final AppStrings strings;
  final _ServerCardPresentation presentation;
}

class ServerListPane extends StatefulWidget {
  const ServerListPane({super.key});

  @override
  State<ServerListPane> createState() => _ServerListPaneState();
}

class _ServerListPaneState extends State<ServerListPane> {
  bool _serverSelectionMode = false;
  bool _searching = false;
  bool _connectedOnly = false;
  String _query = '';

  /// 切换搜索栏并同步焦点，退出时恢复未筛选的服务器列表。
  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      _query = '';
      _connectedOnly = false;
    });
  }

  final Set<String> _selectedServerIds = {};
  final Set<String> _expandedConnectionWindowIds = {};

  void _updateState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final language = context.select<AppSettings, AppLanguage>(
      (settings) => settings.language,
    );
    final strings = AppStrings(language);
    final storageReady = context.select<ConnectionViewModel, bool>(
      (vm) => vm.isLoading == false,
    );
    final connections = context
        .select<ConnectionViewModel, List<ConnectionConfig>>(
          (vm) => vm.connections,
        );

    if (!storageReady) {
      return AppSkeletonizer(
        enabled: true,
        semanticsLabel: strings.loadingServers,
        child: _buildConnectionList(
          context,
          _kPlaceholderConnections,
          strings,
          isSkeleton: true,
        ),
      );
    }

    if (connections.isNotEmpty) {
      return _buildConnectionList(context, connections, strings);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= AppBreakpoints.desktop;
        final horizontalPadding = desktop
            ? AppTheme.pagePadding
            : AppTheme.compactPagePadding;
        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                desktop ? 20 : 12,
                horizontalPadding,
                8,
              ),
              child: _buildOverviewHeader(
                context,
                connections,
                strings,
                canGrid: false,
              ),
            ),
            Expanded(child: _ServerEmptyState(strings: strings)),
          ],
        );
      },
    );
  }

  /// Match the current query against display fields after filtering offline hosts.
  bool _matchesServer(ConnectionConfig c, Set<String>? online) =>
      (online == null || online.contains(c.id)) &&
      (_query.isEmpty ||
          [
            c.name,
            c.host,
            c.username,
            c.group ?? '',
            c.port.toString(),
          ].any((value) => value.toLowerCase().contains(_query)));

  Widget _buildConnectionList(
    BuildContext context,
    List<ConnectionConfig> connections,
    AppStrings strings, {
    bool isSkeleton = false,
  }) {
    final all = connections;
    final online = context.select<SshService, Set<String>?>(
      (ssh) => _connectedOnly && !isSkeleton
          ? {
              for (final c in all)
                if (ssh.serverOverviewSnapshot.forConnection(c.id).hasConnected)
                  c.id,
            }
          : null,
    );
    final filtering = !isSkeleton && (_query.isNotEmpty || _connectedOnly);
    if (filtering) {
      connections = all.where((c) => _matchesServer(c, online)).toList();
    }
    final layoutMode = context.select<AppSettings, String>(
      (settings) => settings.serverListLayoutMode,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= AppBreakpoints.desktop;
        final horizontalPadding = desktop
            ? AppTheme.pagePadding
            : AppTheme.compactPagePadding;
        final maxContentWidth = desktop ? 1480.0 : double.infinity;
        final isGrid =
            layoutMode == 'grid' &&
            supportsServerGridForWidth(constraints.maxWidth);
        final mobileMetrics = mobileUiMetricsOf(context);
        final navigationClearance = desktop
            ? 0.0
            : mobileMetrics.navigationHeight +
                  mobileMetrics.navigationBottomInset;
        final scrollBottomPadding = desktop
            ? 24.0
            : navigationClearance +
                  MediaQuery.viewPaddingOf(context).bottom +
                  16;

        return SizedBox(
          width: maxContentWidth.isInfinite
              ? constraints.maxWidth
              : maxContentWidth,
          height: constraints.maxHeight,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  desktop ? 18 : 8,
                  horizontalPadding,
                  12,
                ),
                child: _buildOverviewHeader(
                  context,
                  all,
                  strings,
                  canGrid: supportsServerGridForWidth(constraints.maxWidth),
                ),
              ),
              if (_searching && !isSkeleton)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    0,
                    horizontalPadding,
                    8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('server-query'),
                          autofocus: true,
                          enabled: !_serverSelectionMode,
                          decoration: InputDecoration(
                            hintText: strings.serverSearchHint,
                            hintMaxLines: 1,
                            prefixIcon: const Icon(Icons.search),
                          ),
                          onChanged: (text) => setState(
                            () => _query = text.trim().toLowerCase(),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      FilterChip(
                        key: const ValueKey('server-connected'),
                        selected: _connectedOnly,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerLow,
                        selectedColor: Theme.of(
                          context,
                        ).colorScheme.primaryContainer,
                        checkmarkColor: Theme.of(
                          context,
                        ).colorScheme.onPrimaryContainer,
                        label: Text(
                          strings.connected,
                          style: TextStyle(
                            color: _connectedOnly
                                ? Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        onSelected: _serverSelectionMode
                            ? null
                            : (value) => setState(() => _connectedOnly = value),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: connections.isEmpty
                    ? Center(
                        child: Text(
                          strings.serversNotFound,
                          key: const ValueKey('server-no-match'),
                        ),
                      )
                    : isGrid
                    ? GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          0,
                          horizontalPadding,
                          scrollBottomPadding,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 480,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              // Keep health details and action buttons visible
                              // at the 1.3x accessibility text scale used by
                              // the app shell; 190px clips the card content.
                              mainAxisExtent: 210,
                            ),
                        itemCount: connections.length,
                        itemBuilder: (context, index) => _buildConnectionCard(
                          _ServerCardRequest(
                            connection: connections[index],
                            strings: strings,
                            presentation: _ServerCardPresentation(
                              index: index,
                              isGrid: true,
                              isSkeleton: isSkeleton,
                            ),
                          ),
                        ),
                      )
                    : isSkeleton || filtering
                    ? ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          0,
                          horizontalPadding,
                          scrollBottomPadding,
                        ),
                        itemCount: connections.length,
                        itemBuilder: (context, index) => _buildConnectionCard(
                          _ServerCardRequest(
                            connection: connections[index],
                            strings: strings,
                            presentation: _ServerCardPresentation(
                              index: index,
                              isGrid: false,
                              isSkeleton: isSkeleton,
                            ),
                          ),
                        ),
                      )
                    : ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        scrollCacheExtent: const ScrollCacheExtent.pixels(
                          700.0,
                        ),
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          0,
                          horizontalPadding,
                          scrollBottomPadding,
                        ),
                        itemCount: connections.length,
                        itemBuilder: (context, index) => _buildConnectionCard(
                          _ServerCardRequest(
                            connection: connections[index],
                            strings: strings,
                            presentation: _ServerCardPresentation(
                              index: index,
                              isGrid: false,
                              isSkeleton: isSkeleton,
                            ),
                          ),
                        ),
                        onReorderItem: (oldIndex, newIndex) {
                          context
                              .read<ConnectionViewModel>()
                              .reorderConnections(oldIndex, newIndex);
                        },
                      ),
              ),
              if (_serverSelectionMode)
                Padding(
                  padding: EdgeInsets.only(bottom: navigationClearance),
                  child: _buildSelectionBar(context, strings),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSelectionBar(BuildContext context, AppStrings strings) {
    return _ServerSelectionBar(
      strings: strings,
      selectedServerIds: _selectedServerIds,
      onCancel: () {
        _updateState(() {
          _serverSelectionMode = false;
          _selectedServerIds.clear();
        });
      },
      onDelete: () => _confirmBatchDelete(context, strings),
    );
  }

  Widget _buildConnectionCard(_ServerCardRequest request) {
    final conn = request.connection;
    final strings = request.strings;
    final connIndex = request.presentation.index;
    final isGrid = request.presentation.isGrid;
    final isSkeleton = request.presentation.isSkeleton;
    final windowsExpanded = _expandedConnectionWindowIds.contains(conn.id);
    final isSelected = _selectedServerIds.contains(conn.id);
    return RepaintBoundary(
      key: ValueKey('server-card-${conn.id}'),
      child: Selector<SshService, SshConnectionOverview>(
        key: ValueKey(conn.id),
        selector: (_, ssh) => isSkeleton
            ? SshConnectionOverview.empty
            : ssh.serverOverviewSnapshot.forConnection(conn.id),
        builder: (context, sessionSummary, _) => _ServerConnectionCard(
          server: (
            conn: conn,
            sessionSummary: sessionSummary,
            strings: strings,
          ),
          layout: (
            connIndex: connIndex,
            reorderable: !_searching && !isSkeleton && !isGrid,
            windowsExpanded: windowsExpanded,
            isGrid: isGrid,
          ),
          selection: (
            isSelected: isSelected,
            serverSelectionMode: _serverSelectionMode,
            onSelectedChanged: (_) => _toggleServerSelection(conn.id),
          ),
          actions: (
            onTap: !_serverSelectionMode
                ? () => _openNewTerminal(context, conn)
                : () => _toggleServerSelection(conn.id),
            onLongPress: () {
              if (!_serverSelectionMode) {
                if (_searching) _toggleSearch();
                _updateState(() {
                  _serverSelectionMode = true;
                  _selectedServerIds.add(conn.id);
                });
              }
            },
            onOpenNewTerminal: () => _openNewTerminal(context, conn),
            onToggleConnectionWindows: () => _toggleConnectionWindows(conn.id),
            onAction: (action) => _handleAction(context, conn, action),
          ),
        ),
      ),
    );
  }

  Future<void> _openNewTerminal(
    BuildContext context,
    ConnectionConfig conn,
  ) async {
    final ssh = context.read<SshService>();
    final windowName = ssh.defaultDisplayNameForConnection(conn.id);
    await _openNewTerminalWithOptions(context, conn, windowName);
  }

  Future<void> _openNewTerminalWithOptions(
    BuildContext context,
    ConnectionConfig conn,
    String windowName,
  ) async {
    final connectionVm = context.read<ConnectionViewModel>();
    final strings = AppStrings(context.read<AppSettings>().language);

    final attempt = app_core.OperationCancellation();
    final sessionId = await runConnectionProgress(
      context,
      title: strings.connectingTo(conn.name),
      message: strings.establishingConnection,
      attempt: (
        cancel: attempt.cancel,
        open: () => attempt.run<String?>(() async {
          await waitForConnectionProgressFrame();
          if (!context.mounted || attempt.isCancelled) return null;
          return connectionVm.openTerminalSession(
            conn.id,
            windowName,
            onUnknownHostKey: (request) async {
              if (!context.mounted || attempt.isCancelled) return false;
              return context.read<ConnectionUiAdapter>().confirmHostKey(
                context,
                request,
              );
            },
          );
        }),
      ),
    );
    if (!context.mounted || attempt.isCancelled) return;

    if (sessionId != null) {
      Navigator.pushNamed(
        context,
        '/terminal',
        arguments: {'id': conn.id, 'sessionId': sessionId},
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_formatConnectionFailure(connectionVm.errorMessage)),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  String _formatConnectionFailure(String? message) {
    final strings = AppStrings(context.read<AppSettings>().language);
    final text = message ?? strings.unknown;
    final lower = text.toLowerCase();
    if (lower.contains('tmux is not installed') ||
        lower.contains('unable to check tmux')) {
      return strings.tmuxMissingHint(text);
    }
    return strings.connectionFailed(text);
  }

  void _handleAction(
    BuildContext context,
    ConnectionConfig conn,
    String action,
  ) {
    switch (action) {
      case 'edit':
        Navigator.pushNamed(
          context,
          '/edit',
          arguments: AppConnectionEditRouteArguments(
            connectionId: conn.id,
            viewModel: context.read<ConnectionViewModel>(),
          ),
        );
        break;
      case 'finder':
        final strings = AppStrings(context.read<AppSettings>().language);
        final credentials = context.read<CredentialRepository>();
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => MacosFinderPage(
              config: conn,
              strings: strings,
              credentialRepository: credentials,
            ),
          ),
        );
        break;
      case 'delete':
        _confirmDelete(context, conn);
        break;
    }
  }

  void _toggleConnectionWindows(String connectionId) {
    _updateState(() {
      if (_expandedConnectionWindowIds.contains(connectionId)) {
        _expandedConnectionWindowIds.remove(connectionId);
      } else {
        _expandedConnectionWindowIds.add(connectionId);
      }
    });
  }

  void _confirmDelete(BuildContext context, ConnectionConfig conn) async {
    final strings = AppStrings(context.read<AppSettings>().language);
    final storage = context.read<ConnectionViewModel>();

    final confirmed = await AppConfirmDialog.show(
      context,
      title: strings.deleteConnectionTitle,
      content: strings.deleteConnectionContent(conn.name),
      cancelLabel: strings.cancel,
      confirmLabel: strings.delete,
      isDestructive: true,
    );
    if (confirmed) {
      await storage.deleteConnectionWithCleanup(conn.id);
    }
  }

  void _toggleServerSelection(String id) {
    _updateState(() {
      if (_selectedServerIds.contains(id)) {
        _selectedServerIds.remove(id);
        if (_selectedServerIds.isEmpty) {
          _serverSelectionMode = false;
        }
      } else {
        _selectedServerIds.add(id);
      }
    });
  }

  Future<void> _confirmBatchDelete(
    BuildContext context,
    AppStrings strings,
  ) async {
    final ids = _selectedServerIds.toList(growable: false);
    if (ids.isEmpty) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: strings.deleteConnectionTitle,
      content: strings.language == AppLanguage.en
          ? 'Delete ${ids.length} selected server${ids.length == 1 ? '' : 's'}? Passwords and private keys will also be removed.'
          : '确定删除选中的 ${ids.length} 台服务器吗？密码和私钥也会一并清除。',
      cancelLabel: strings.cancel,
      confirmLabel: strings.delete,
      isDestructive: true,
    );
    if (confirmed != true || !context.mounted) return;
    final storage = context.read<ConnectionViewModel>();
    await storage.deleteConnectionsWithCleanup(ids);
    if (!mounted) return;
    _updateState(() {
      _serverSelectionMode = false;
      _selectedServerIds.clear();
    });
  }

  Widget _buildOverviewHeader(
    BuildContext context,
    List<ConnectionConfig> connections,
    AppStrings strings, {
    required bool canGrid,
  }) {
    final activeCount = connections.length;
    final colorScheme = Theme.of(context).colorScheme;
    final subtitle = strings.language == AppLanguage.en
        ? '$activeCount saved server${activeCount == 1 ? "" : "s"}'
        : '已保存 $activeCount 台服务器';
    final isDesktopPlatform = isDesktopTargetPlatform();
    final isExpanded = WindowSizeClass.of(context).isExpandedOrLarger;
    final showDesktopAdd = (isDesktopPlatform || isExpanded) && activeCount > 0;
    final layoutMode = context.select<AppSettings, String>(
      (settings) => settings.serverListLayoutMode,
    );
    final search = IconButton(
      key: const ValueKey('server-search'),
      tooltip: _searching ? strings.close : strings.serverSearchHint,
      icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
      onPressed: _toggleSearch,
    );
    final layoutMenu = PopupMenuButton<String>(
      key: const ValueKey('server-layout'),
      tooltip: strings.serverListLayout,
      icon: Icon(
        layoutMode == 'grid' ? Icons.grid_view_rounded : Icons.list_rounded,
      ),
      onSelected: (value) =>
          context.read<AppSettings>().setServerListLayoutMode(value),
      itemBuilder: (context) => [
        CheckedPopupMenuItem<String>(
          value: 'list',
          checked: layoutMode == 'list',
          child: Text(strings.layoutList),
        ),
        CheckedPopupMenuItem<String>(
          value: 'grid',
          checked: layoutMode == 'grid',
          child: Text(strings.layoutGrid),
        ),
      ],
    );

    final Widget? trailing;
    if (_serverSelectionMode) {
      trailing = null;
    } else if (showDesktopAdd) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activeCount > 0) search,
          if (canGrid && activeCount > 0) layoutMenu,
          FilledButton.icon(
            onPressed: () => Navigator.pushNamed(
              context,
              '/add',
              arguments: context.read<ConnectionViewModel>(),
            ),
            icon: const Icon(Icons.add_rounded),
            label: Text(strings.addConnection),
          ),
        ],
      );
    } else if (!isDesktopPlatform && !isExpanded) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activeCount > 0) search,
          if (canGrid && activeCount > 0) layoutMenu,
          IconButton.filledTonal(
            onPressed: () => const OpenSettingsNotification().dispatch(context),
            tooltip: strings.settings,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(48),
              maximumSize: const Size.square(48),
              foregroundColor: colorScheme.primary,
              backgroundColor: colorScheme.primary.withValues(alpha: 0.1),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      );
    } else {
      trailing = null;
    }

    return AppPageHeader(
      title: strings.servers,
      subtitle: subtitle,
      icon: Icons.dns_rounded,
      trailing: trailing,
    );
  }
}
