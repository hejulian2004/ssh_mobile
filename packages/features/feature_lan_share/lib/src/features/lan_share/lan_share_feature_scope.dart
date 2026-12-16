import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:app_ui/app_ui.dart';

import '../../domain/lan_share_ports.dart';
import 'services/lan_receiver_coordinator.dart';
import 'viewmodels/lan_share_viewmodel.dart';

/// Provides the shared, lazily-created LAN page runtime to LAN routes.
///
/// The receiver coordinator owns the HTTPS/mDNS runtime for the application
/// lifetime. This scope only exposes its single page ViewModel, so routes do
/// not bind a second listener or dispose the shared receiver.
class LanShareFeatureScope extends StatefulWidget {
  final Widget child;

  /// 是否处于轻量模式；开启时加载骨架屏同步隐藏传输历史页签与网页分享图标。
  final bool lightweightMode;

  const LanShareFeatureScope({
    super.key,
    required this.child,
    this.lightweightMode = false,
  });

  @override
  State<LanShareFeatureScope> createState() => _LanShareFeatureScopeState();
}

class _LanShareFeatureScopeState extends State<LanShareFeatureScope> {
  LanShareViewModel? _inheritedViewModel;
  LanReceiverCoordinator? _coordinator;
  Future<LanShareViewModel>? _viewModelFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _inheritedViewModel = context.read<LanShareViewModel>();
      return;
    } on ProviderNotFoundException {
      _inheritedViewModel = null;
    }

    final coordinator = context.read<LanReceiverCoordinator>();
    if (!identical(_coordinator, coordinator)) {
      _coordinator = coordinator;
      _viewModelFuture = _activate(coordinator);
    }
  }

  void _retry() {
    setState(() {
      _viewModelFuture = _activate(_coordinator!);
    });
  }

  Future<LanShareViewModel> _activate(
    LanReceiverCoordinator coordinator,
  ) async {
    await coordinator.activateReceiver();
    return coordinator.ensureViewModel();
  }

  @override
  Widget build(BuildContext context) {
    final currentVm = _inheritedViewModel ?? _coordinator?.viewModel;
    if (currentVm != null) {
      return ChangeNotifierProvider<LanShareViewModel>.value(
        value: currentVm,
        child: widget.child,
      );
    }
    final strings = context.select<LanShareSettingsPort, LanShareStrings>(
      (settings) => settings.strings,
    );

    return FutureBuilder<LanShareViewModel>(
      future: _viewModelFuture,
      initialData: _coordinator?.viewModel,
      builder: (context, snapshot) {
        final viewModel = snapshot.data;
        if (viewModel != null) {
          return ChangeNotifierProvider<LanShareViewModel>.value(
            value: viewModel,
            child: widget.child,
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.wifi_off_rounded, size: 40),
                      const SizedBox(height: 12),
                      Text(
                        strings.lanShareInitializationFailed,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _retry,
                        child: Text(strings.retry),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return Scaffold(
          body: _LanShareScreenSkeleton(
            strings: strings,
            hasNearby: _coordinator?.nearby != null,
            lightweightMode: widget.lightweightMode,
          ),
        );
      },
    );
  }
}

class _LanShareScreenSkeleton extends StatelessWidget {
  const _LanShareScreenSkeleton({
    required this.strings,
    required this.hasNearby,
    required this.lightweightMode,
  });

  final LanShareStrings strings;
  final bool hasNearby;
  final bool lightweightMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final label = strings.isEnglish ? 'This Device: ' : '本机设备：';

    return AppSkeletonizer.zone(
      enabled: true,
      semanticsLabel: strings.lanShare,
      child: AppPageSurface(
        child: SafeArea(
          child: Column(
            children: [
              // Page Header — mirrors LanShareScreen geometry to avoid jump on load.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: AppPageHeader(
                  title: strings.lanShare,
                  subtitleWidget: hasNearby
                      ? null
                      : Text(
                          strings.lanShareRadarHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                  icon: Icons.radar_rounded,
                  trailing: _headerIcons(),
                ),
              ),

              // Self info bar — flat row matching LanSelfDeviceInfoBar.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Icon(
                      Icons.perm_device_info_rounded,
                      size: 16,
                      color: colorScheme.primary.withValues(alpha: 0.75),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 4,
                        ),
                        child: Text(
                          '$label Local Device  192.168.1.10',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.refresh_rounded, size: 16),
                    ),
                  ],
                ),
              ),

              // Tabs
              if (!lightweightMode)
                DefaultTabController(
                  length: 2,
                  child: TabBar(
                    tabs: [
                      Tab(text: strings.lanShareDeviceList),
                      Tab(text: strings.lanShareTransferHistory),
                    ],
                  ),
                ),

              // Body: device row placeholders matching LanPeerDeviceCard list.
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  itemCount: 3,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 52),
                  itemBuilder: (_, _) => _skeletonDeviceRow(theme, colorScheme),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Mirrors the top-right action bar icons for nearby vs non-nearby builds.
  Widget _headerIcons() {
    final icons = <IconData>[
      if (hasNearby) ...const [
        Icons.wifi_rounded,
        Icons.bluetooth_rounded,
        Icons.wifi_tethering_rounded,
      ],
      Icons.qr_code_scanner_rounded,
      if (!lightweightMode) Icons.qr_code_outlined,
      if (!hasNearby) Icons.sync_rounded,
      Icons.more_vert_rounded,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final icon in icons)
          Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 20),
          ),
      ],
    );
  }

  /// Renders one placeholder device row matching the live device list geometry.
  Widget _skeletonDeviceRow(ThemeData theme, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.computer_rounded, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Desktop Device',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Online · Paired',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.more_horiz_rounded, size: 20),
        ],
      ),
    );
  }
}
