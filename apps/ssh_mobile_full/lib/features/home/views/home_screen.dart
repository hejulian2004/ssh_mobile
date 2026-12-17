import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:feature_connection/feature_connection.dart';
import 'package:feature_ai/feature_ai.dart' as feature_ai;
import 'package:app_core/app_core.dart' as app_core;
import 'package:feature_developer/feature_developer.dart' as feature_developer;
import 'package:feature_lan_share/feature_lan_share.dart' as feature_lan_share;
import 'package:feature_monitoring/feature_monitoring.dart' as monitoring;
import 'package:feature_playbook/feature_playbook.dart' as feature_playbook;
import 'package:feature_sftp/feature_sftp.dart' as feature_sftp;
import 'package:feature_system_admin/feature_system_admin.dart'
    as feature_system_admin;
import 'package:feature_webview/feature_webview.dart';
import 'package:ssh_mobile/features/settings/viewmodels/settings_viewmodel.dart';
import 'package:ssh_mobile/services/app_settings.dart';
import 'package:ssh_mobile/services/ssh_service.dart';
import 'package:ssh_mobile/utils/picked_file_paths.dart';
import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';
import 'package:connection_core/connection_core.dart' show CredentialRepository;
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/input_sharing_desktop.dart';
import 'package:ssh_mobile/app/apple_documents_page.dart';
import 'package:ssh_mobile/app/macos_finder_page.dart';
import 'package:ssh_mobile/app/macos_finder_service.dart';
import 'package:ssh_mobile/app/ssh_outbound_network.dart';
import 'package:ssh_mobile/app/ssh_outbound_network_page.dart';
import 'package:ssh_mobile/app/sftp_feature_adapters.dart';
import 'package:ssh_mobile/app/system_admin_feature_adapters.dart';
import 'package:ssh_mobile/app/connection_route_scope.dart';
import 'package:feature_terminal/feature_terminal.dart';
import 'package:ssh_mobile/features/home/views/widgets/home_navigation_semantics.dart';
import 'package:ssh_mobile/features/home/views/widgets/apple_glass_navigation.dart';
import 'package:ssh_mobile/widgets/card_gallery_screen.dart';

part 'widgets/settings_panel.dart';
part 'widgets/settings_sections.dart';
part 'widgets/server_list_pane.dart';
part 'widgets/server_connection_widgets.dart';
part 'widgets/home_shell_navigation.dart';

class HomeScreen extends StatefulWidget {
  final int initialIndex;

  // Servers stays first in navigation. App launch lands on Servers.
  const HomeScreen({super.key, this.initialIndex = 0});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

final class _HomeConnectionCatalog {
  const _HomeConnectionCatalog({
    required this.hasConnections,
    required this.isLoading,
  });

  final bool hasConnections;
  final bool isLoading;
}

final class _HomeFeaturePageRequest {
  const _HomeFeaturePageRequest({
    required this.context,
    required this.index,
    required this.strings,
    required this.catalog,
  });

  final BuildContext context;
  final int index;
  final AppStrings strings;
  final _HomeConnectionCatalog catalog;
}

class _HomeScreenState extends State<HomeScreen> {
  static const int _serverPage = 0;
  static const int _sftpPage = 1;
  static const int _aiPage = 2;
  static const int _adminPage = 3;
  static const int _logPage = 4;
  static const int _firstPage = _serverPage;
  static const int _lastPage = _logPage;

  late int _selectedIndex;
  int _aiSettingsRequest = 0;
  bool _aiSettingsFromDrawer = false;

  /// Let the retained chat host present settings without replacing the user's tab.
  bool get _aiHostActive => _selectedIndex == _aiPage || _aiSettingsFromDrawer;

  /// Invalidate outstanding drawer requests when the user leaves settings.
  void _onDrawerChanged(bool open) {
    if (!open && _aiSettingsFromDrawer) {
      setState(() => _aiSettingsFromDrawer = false);
    }
  }

  bool _aiHistoryVisible = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex.clamp(_firstPage, _lastPage);
  }

  void updateState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final language = context.select<AppSettings, AppLanguage>(
      (settings) => settings.language,
    );
    final lightweightMode = context.select<AppSettings, bool>(
      (settings) => settings.lightweightMode,
    );
    final strings = AppStrings(language);
    final windowClass = WindowSizeClass.of(context);
    final isDesktop = isDesktopTargetPlatform();
    final useRailNavigation = isDesktop || windowClass.isExpandedOrLarger;
    final useMobileBottomNavigation = !useRailNavigation;

    // 键盘 inset 只在下方包裹 Scaffold 的局部 Builder 中读取；这里不订阅
    // viewInsets，键盘动画期间 HomeScreen 自身不重建。
    final isBusy = context.select<SettingsViewModel, bool>(
      (vm) => vm.isImporting || vm.isExporting,
    );
    final hasConnections = context.select<ConnectionViewModel, bool>(
      (vm) => vm.connections.isNotEmpty,
    );
    final isLoadingConnections = context.select<ConnectionViewModel, bool>(
      (vm) => vm.isLoading,
    );

    final content = NotificationListener<OpenSettingsNotification>(
      onNotification: (notification) {
        _openSettings(context);
        return true;
      },
      child: lightweightMode
          ? _pageShell(
              const feature_lan_share.LanShareFeatureScope(
                key: ValueKey<String>('home-lightweight-lan-share'),
                lightweightMode: true,
                child: feature_lan_share.LanShareScreen(lightweightMode: true),
              ),
            )
          : NotificationListener<
              feature_playbook.PlaybookAiNavigationNotification
            >(
              onNotification: (notification) {
                _switchPage(_aiPage);
                return true;
              },
              child: IndexedStack(
                index: _selectedIndex,
                children: [
                  for (var index = _firstPage; index <= _lastPage; index++)
                    _buildPage(
                      index,
                      strings: strings,
                      hasConnections: hasConnections,
                      isLoadingConnections: isLoadingConnections,
                    ),
                ],
              ),
            ),
    );

    // 标签容器在局部 Builder 之外构建；键盘帧里 Scaffold 重建时沿用同一个
    // 实例，updateChild 直接短路，IndexedStack 与已打开页面被整树复用。
    final contentSlot = Expanded(
      child: KeyedSubtree(
        key: const ValueKey<String>('home-navigation-content'),
        child: content,
      ),
    );
    // 抽屉、底部导航与悬浮按钮同样在本 Builder 外构建，键盘动画不重建它们。
    final drawer = _buildSettingsDrawer(context, strings);
    final bottomNavigationBar =
        lightweightMode ||
            !useMobileBottomNavigation ||
            (_selectedIndex == _aiPage && _aiHistoryVisible)
        ? null
        : _buildBottomNavigation(context, strings);
    final floatingActionButton =
        !lightweightMode &&
            _selectedIndex == _serverPage &&
            useMobileBottomNavigation &&
            hasConnections
        ? AppFloatingActionButton(
            onPressed: () => Navigator.pushNamed(
              context,
              '/add',
              arguments: context.read<ConnectionViewModel>(),
            ),
            tooltip: strings.addConnection,
            icon: const Icon(Icons.add),
          )
        : null;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: AppPageSurface(
        child: Builder(
          builder: (shellContext) {
            // 这是唯一的键盘 inset 读取点：只驱动短屏侧栏的紧凑布局切换，
            // 重建范围止步于本 Builder 生成的 Scaffold 外壳与侧栏分支。
            final compactKeyboardLayout =
                useRailNavigation &&
                usesCompactKeyboardLayoutFor(
                  viewportHeight: MediaQuery.sizeOf(shellContext).height,
                  keyboardInset: MediaQuery.viewInsetsOf(shellContext).bottom,
                );
            return Scaffold(
              backgroundColor: Colors.transparent,
              key: _scaffoldKey,
              extendBody: useMobileBottomNavigation,
              drawer: drawer,
              onDrawerChanged: _onDrawerChanged,
              drawerEnableOpenDragGesture:
                  lightweightMode || _selectedIndex == _serverPage,
              body: SafeArea(
                bottom: false,
                child: Stack(
                  children: [
                    _buildAdaptiveShell(
                      _HomeAdaptiveShellRequest(
                        context: shellContext,
                        contentSlot: contentSlot,
                        strings: strings,
                        layout: _HomeShellLayout(
                          useRailNavigation: useRailNavigation,
                          isDesktopPlatform: isDesktop,
                          compactKeyboardLayout: compactKeyboardLayout,
                          lightweightMode: lightweightMode,
                        ),
                      ),
                    ),
                    if (isBusy)
                      ColoredBox(
                        color: Theme.of(
                          shellContext,
                        ).colorScheme.surface.withValues(alpha: 0.72),
                        child: _buildLoadingState(),
                      ),
                  ],
                ),
              ),
              floatingActionButton: floatingActionButton,
              bottomNavigationBar: bottomNavigationBar,
            );
          },
        ),
      ),
    );
  }

  void _switchNavigationPage(int index) {
    _switchPage(index);
  }

  void _switchPage(int index) {
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);
    _onPageActive(index);
  }

  void _onPageActive(int index) {
    // 各 Feature 自主管理连线与活跃状态，避免在切页时跨模块读取其他 ViewModels
  }

  String settingsLabelAi(BuildContext context) {
    return 'AI';
  }

  void _openSettings(BuildContext context) {
    _scaffoldKey.currentState?.openDrawer();
  }

  Widget _buildSettingsDrawer(BuildContext context, AppStrings strings) {
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final desktop =
        isDesktopTargetPlatform() ||
        WindowSizeClass.of(context).isExpandedOrLarger;
    final width = settingsDrawerWidthFor(
      viewportWidth: viewportWidth,
      desktop: desktop,
    );
    return AppDrawerContainer(
      width: width,
      child: _SettingsPage(
        onAi: () {
          setState(() {
            _aiSettingsFromDrawer = true;
            _aiSettingsRequest++;
          });
        },
        onExport: () => _exportAppData(context, strings),
        onImport: () => _importAppData(context, strings),
      ),
    );
  }

  Widget _buildPage(
    int index, {
    required AppStrings strings,
    required bool hasConnections,
    required bool isLoadingConnections,
  }) {
    final active = index == _aiPage ? _aiHostActive : _selectedIndex == index;
    return _RetainedNavPage(
      key: ValueKey<String>('home-nav-slot-$index'),
      active: active,
      builder: (context) => _pageShell(
        _buildFeaturePage(
          _HomeFeaturePageRequest(
            context: context,
            index: index,
            strings: strings,
            catalog: _HomeConnectionCatalog(
              hasConnections: hasConnections,
              isLoading: isLoadingConnections,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturePage(_HomeFeaturePageRequest request) {
    final context = request.context;
    final index = request.index;
    final strings = request.strings;
    final hasConnections = request.catalog.hasConnections;
    final isLoadingConnections = request.catalog.isLoading;
    final connectionCatalogUnavailable =
        isLoadingConnections || !hasConnections;
    if (connectionCatalogUnavailable &&
        (index == _sftpPage || index == _adminPage)) {
      return isLoadingConnections
          ? _buildConnectionCatalogLoadingState()
          : _buildNoConnectionsState(context, index, strings);
    }

    switch (index) {
      case _aiPage:
        return feature_ai.LlmChatScreen(
          presentation: (
            active: _aiHostActive,
            settingsRequest: _aiSettingsRequest,
            initialText: null,
            onHistoryVisibilityChanged: (visible) {
              if (_aiHistoryVisible == visible) return;
              setState(() => _aiHistoryVisible = visible);
            },
          ),
          key: const PageStorageKey<String>('ai-chat-page'),
          viewModelFactory: (context) => feature_ai.AiChatViewModel(
            workspace: (
              storageService: context.read<feature_ai.AiStoragePort>(),
              playbookService: context
                  .read<feature_playbook.PlaybookAutomationPort>(),
              ragService: context.read<app_core.RagCapability>(),
              appSettings: context.read<feature_ai.AiSettingsPort>(),
            ),
            host: (
              sshService: context.read<feature_ai.AiSshPort>(),
              sftpService: context.read<feature_ai.AiSftpPort>(),
              performanceMonitorService: context
                  .read<feature_ai.AiMonitoringPort>(),
            ),
            overrides: (
              contextBuilder: null,
              messageMapper: null,
              tokenEstimator: null,
              clientHealthAdvisor: context.read<feature_ai.AiHealthPort>(),
            ),
            runtimeFactory: context.read<feature_ai.AiChatRuntimeFactory>(),
          ),
          webViewScreenBuilder: (context, chatId) => LiquidGlassScope(
            enabled: false,
            child: ClientWebViewScreen(chatId: chatId),
          ),
        );
      case _serverPage:
        return const ServerListPane();
      case _sftpPage:
        return const AppSftpModuleScope(child: feature_sftp.SftpScreen());
      case _adminPage:
        return const AppSystemAdminModuleScope(
          child: feature_system_admin.SystemAdminScreen(),
        );
      case _logPage:
      default:
        return const feature_lan_share.LanShareFeatureScope(
          child: feature_lan_share.LanShareScreen(),
        );
    }
  }

  Widget _pageShell(Widget child) {
    return RepaintBoundary(child: AppPageSurface(child: child));
  }

  Widget _buildConnectionCatalogLoadingState() {
    return const Center(child: AppLoadingIndicator(size: 24, strokeWidth: 2));
  }

  Widget _buildNoConnectionsState(
    BuildContext context,
    int index,
    AppStrings strings,
  ) {
    final isSftp = index == _sftpPage;
    return AppEmptyState(
      icon: isSftp ? Icons.folder_open_rounded : Icons.monitor_heart_outlined,
      title: isSftp ? strings.sftpEmptyTitle : strings.systemOmAdmin,
      message: isSftp ? strings.sftpEmptyHint : strings.selectServerToManage,
      action: FilledButton.icon(
        onPressed: () => Navigator.pushNamed(
          context,
          '/add',
          arguments: context.read<ConnectionViewModel>(),
        ),
        icon: const Icon(Icons.add_rounded),
        label: Text(strings.addConnection),
      ),
    );
  }

  Future<void> _exportAppData(BuildContext context, AppStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    final settingsVm = context.read<SettingsViewModel>();
    try {
      final success = await settingsVm.exportAppData((fileName, bytes) async {
        // file_picker 13.x 的 saveFile 返回 `Uri?`（取消为 null）；导出回调仍按
        // 本地路径字符串约定判定成功。
        final saved = await FilePicker.saveFile(
          dialogTitle: strings.exportAppData,
          fileName: fileName,
          bytes: Uint8List.fromList(bytes),
        );
        return saved == null ? null : pickedFileUriToPath(saved);
      });
      if (!context.mounted) return;
      if (success) {
        messenger.showSnackBar(SnackBar(content: Text(strings.exportComplete)));
      }
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.exportFailed(e))));
    }
  }

  Future<void> _importAppData(BuildContext context, AppStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await AppConfirmDialog.show(
      context,
      title: strings.importAppData,
      content: strings.importAppDataWarning,
      cancelLabel: strings.cancel,
      confirmLabel: strings.importAction,
      isDestructive: false,
    );
    if (!confirmed || !context.mounted) return;
    final settingsVm = context.read<SettingsViewModel>();
    try {
      final success = await settingsVm.importAppData(() async {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
        return file?.readAsBytes();
      });
      if (!context.mounted) return;
      if (success) {
        messenger.showSnackBar(SnackBar(content: Text(strings.importComplete)));
        _switchPage(_serverPage);
      }
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.importFailed(e))));
    }
  }

  Widget _buildLoadingState() {
    return const AppLoadingIndicator(size: 24, strokeWidth: 2);
  }
}

class _RetainedNavPage extends StatefulWidget {
  final bool active;
  final WidgetBuilder builder;

  const _RetainedNavPage({
    super.key,
    required this.active,
    required this.builder,
  });

  @override
  State<_RetainedNavPage> createState() => _RetainedNavPageState();
}

class _RetainedNavPageState extends State<_RetainedNavPage> {
  late bool _hasBeenActivated;

  @override
  void initState() {
    super.initState();
    _hasBeenActivated = widget.active;
  }

  @override
  void didUpdateWidget(covariant _RetainedNavPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) _hasBeenActivated = true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasBeenActivated) return const SizedBox.expand();
    return TickerMode(enabled: widget.active, child: widget.builder(context));
  }
}
