import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ssh_mobile/services/app_settings.dart';

/// 新卡片体系预览页。
///
/// 这一页只展示 `app_ui` 里**新增**的 `AppCard` 家族，不改动任何既有页面；
/// 数据全部是假数据（`demo.invalid` 一类保留域名），不含任何真实主机信息。
///
/// 用途是把「角色 / 密度 / 状态轨 / 端点等宽 / 元数据条 / 动作区」这些规则
/// 放在同一屏里对照，方便直接判断刻度是否合适。
class CardGalleryScreen extends StatefulWidget {
  const CardGalleryScreen({super.key, required this.strings});

  final AppStrings strings;

  @override
  State<CardGalleryScreen> createState() => _CardGalleryScreenState();
}

class _CardGalleryScreenState extends State<CardGalleryScreen> {
  AppCardDensity _density = AppCardDensity.regular;
  String _selectedServerId = _DemoServer.samples[1].id;

  AppStrings get strings => widget.strings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AppPageSurface(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: AppSpacing.insetsLg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        strings.cardGallery,
                        style: context.typography.pageTitle,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.cardGalleryHint,
                        style: context.typography.metadata.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      _DensityPicker(
                        strings: strings,
                        density: _density,
                        onChanged: (value) => setState(() => _density = value),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.xxl,
                ),
                sliver: SliverList.list(
                  children: [
                    _caption(context, strings.cardGalleryTileHint),
                    ..._serverTiles(context),
                    _caption(context, strings.cardGalleryGroupHint),
                    _settingsGroup(),
                    _caption(context, strings.cardGalleryPanelCaption),
                    _monitorPanel(),
                    _caption(context, strings.cardGalleryRowsHint),
                    _sessionRows(),
                    _caption(context, strings.cardGalleryAtomsHint),
                    _atomsCard(),
                    _caption(context, strings.cardGalleryCompareHint),
                    _comparison(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _caption(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.sm),
      child: Text(
        text,
        style: context.typography.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  List<Widget> _serverTiles(BuildContext context) {
    final cards = <Widget>[];
    for (final server in _DemoServer.samples) {
      cards.add(
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: AppCard(
            variant: AppCardVariant.tile,
            density: _density,
            status: server.status,
            selected: server.id == _selectedServerId,
            icon: Icons.dns_outlined,
            title: server.name,
            onTap: () => setState(() => _selectedServerId = server.id),
            trailing: AppStatusDot(
              status: server.status,
              label: _statusLabel(server.status),
            ),
            actions: AppCardActions(
              density: _density,
              children: [
                TextButton(
                  onPressed: () {},
                  child: Text(strings.newTerminalWindow),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppEndpointText(
                  host: server.host,
                  user: server.user,
                  port: server.port,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppMetaStrip(
                  items: [
                    AppMetaItem(strings.windows, '${server.windows}'),
                    AppMetaItem(strings.metaUptime, server.uptime),
                    AppMetaItem(
                      strings.metaLatency,
                      '${server.latencyMs} ms',
                      status: server.latencyMs > 120
                          ? AppCardStatus.warning
                          : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    return cards;
  }

  Widget _settingsGroup() {
    return AppCard.rows(
      variant: AppCardVariant.group,
      title: strings.developerPanel,
      subtitle: strings.cardGalleryGroupSampleHint,
      density: _density,
      rows: [
        AppCardRow(
          title: strings.keepAliveTitle,
          trailing: Switch(value: true, onChanged: (_) {}),
        ),
        AppCardRow(
          title: strings.oledDarkMode,
          subtitle: strings.cardGalleryRowHint,
          trailing: Switch(value: false, onChanged: (_) {}),
        ),
        AppCardRow(
          title: strings.colorPalette,
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _monitorPanel() {
    return AppCard(
      variant: AppCardVariant.panel,
      density: _density,
      title: strings.monitor,
      trailing: const AppStatusDot(status: AppCardStatus.connected),
      actions: AppCardActions(
        density: _density,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              strings.lastSample,
              style: context.typography.caption.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            Text('12:04', style: appCardMono(context, small: false)),
          ],
        ),
        children: [TextButton(onPressed: () {}, child: Text(strings.refresh))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppMetaStrip(
            maxLines: 2,
            items: [
              AppMetaItem('CPU', '12 %'),
              AppMetaItem('MEM', '1.4 / 8 GiB'),
              AppMetaItem('DISK', '62 %', status: AppCardStatus.warning),
              AppMetaItem('LOAD', '0.28 0.31 0.35'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sessionRows() {
    return AppCard.rows(
      title: strings.terminalWindows,
      density: _density,
      rows: [
        AppCardRow(
          title: 'ssh · web-01',
          subtitle: 'bash · ~/deploy',
          status: AppCardStatus.connected,
          selected: true,
          onTap: () {},
          trailing: Text('12:04', style: appCardMono(context)),
        ),
        AppCardRow(
          title: 'ssh · build-01',
          subtitle: 'tmux · ci',
          status: AppCardStatus.connecting,
          onTap: () {},
          trailing: Text('11:58', style: appCardMono(context)),
        ),
        AppCardRow(
          title: 'sftp · archive',
          subtitle: '/var/backups',
          status: AppCardStatus.error,
          onTap: () {},
          trailing: Text('11:41', style: appCardMono(context)),
        ),
      ],
    );
  }

  Widget _atomsCard() {
    return AppCard(
      title: strings.cardGalleryAtoms,
      density: _density,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const [_AtomsRow(statuses: AppCardStatus.values)],
      ),
    );
  }

  Widget _comparison(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.cardGalleryLegacy,
          style: context.typography.metadata.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSectionCard(
          title: 'web-01',
          subtitle: 'root@demo.invalid:22',
          child: Text(strings.cardGalleryCompareHint),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          strings.cardGalleryNew,
          style: context.typography.metadata.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          variant: AppCardVariant.tile,
          density: _density,
          status: AppCardStatus.connected,
          icon: Icons.dns_outlined,
          title: 'web-01',
          onTap: () {},
          trailing: AppStatusDot(
            status: AppCardStatus.connected,
            label: _statusLabel(AppCardStatus.connected),
          ),
          actions: AppCardActions(
            density: _density,
            children: [
              TextButton(
                onPressed: () {},
                child: Text(strings.newTerminalWindow),
              ),
            ],
          ),
          child: AppMetaStrip(
            items: [
              AppMetaItem(strings.windows, '3'),
              AppMetaItem(strings.metaUptime, '4d 02h'),
              AppMetaItem(strings.metaLatency, '38 ms'),
            ],
          ),
        ),
      ],
    );
  }

  String _statusLabel(AppCardStatus status) => switch (status) {
    AppCardStatus.idle => strings.statusIdle,
    AppCardStatus.connecting => strings.statusConnecting,
    AppCardStatus.connected => strings.statusConnected,
    AppCardStatus.warning => strings.statusWarning,
    AppCardStatus.error => strings.statusError,
  };
}

class _AtomsRow extends StatelessWidget {
  const _AtomsRow({required this.statuses});

  final List<AppCardStatus> statuses;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        for (final status in statuses)
          AppCard(
            variant: AppCardVariant.tile,
            density: AppCardDensity.compact,
            status: status,
            child: AppStatusDot(status: status, label: status.name),
          ),
      ],
    );
  }
}

class _DensityPicker extends StatelessWidget {
  const _DensityPicker({
    required this.strings,
    required this.density,
    required this.onChanged,
  });

  final AppStrings strings;
  final AppCardDensity density;
  final ValueChanged<AppCardDensity> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<AppCardDensity>(
      segments: [
        ButtonSegment(
          value: AppCardDensity.compact,
          label: Text(strings.densityCompact),
        ),
        ButtonSegment(
          value: AppCardDensity.regular,
          label: Text(strings.densityRegular),
        ),
        ButtonSegment(
          value: AppCardDensity.comfortable,
          label: Text(strings.densityComfortable),
        ),
      ],
      selected: {density},
      onSelectionChanged: (selection) => onChanged(selection.first),
    );
  }
}

/// 演示数据：全部使用 RFC 2606 保留域名，不含任何真实主机。
class _DemoServer {
  const _DemoServer({
    required this.id,
    required this.name,
    required this.user,
    required this.host,
    required this.port,
    required this.status,
    required this.windows,
    required this.uptime,
    required this.latencyMs,
  });

  final String id;
  final String name;
  final String user;
  final String host;
  final int port;
  final AppCardStatus status;
  final int windows;
  final String uptime;
  final int latencyMs;

  static const samples = [
    _DemoServer(
      id: 'srv-1',
      name: 'web-01',
      user: 'root',
      host: 'web-01.demo.invalid',
      port: 22,
      status: AppCardStatus.connected,
      windows: 3,
      uptime: '4d 02h',
      latencyMs: 38,
    ),
    _DemoServer(
      id: 'srv-2',
      name: 'build-01',
      user: 'ci-runner',
      host: 'build-01.demo.invalid',
      port: 2222,
      status: AppCardStatus.connecting,
      windows: 1,
      uptime: '—',
      latencyMs: 96,
    ),
    _DemoServer(
      id: 'srv-3',
      name: 'archive',
      user: 'backup',
      host: 'archive.demo.invalid',
      port: 22,
      status: AppCardStatus.error,
      windows: 0,
      uptime: '—',
      latencyMs: 240,
    ),
    _DemoServer(
      id: 'srv-4',
      name: 'lab-node',
      user: 'dev',
      host: 'lab-node.demo.invalid',
      port: 22,
      status: AppCardStatus.idle,
      windows: 0,
      uptime: '19d 06h',
      latencyMs: 12,
    ),
  ];
}
