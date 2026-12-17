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

    return AppPageSurface(
      child: SafeArea(
        child: Column(
          children: [
            // Page Header — matches LanShareScreen geometry without fake
            // placeholder rows that flash and jump once the receiver is ready.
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
              ),
            ),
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
            const Expanded(
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
