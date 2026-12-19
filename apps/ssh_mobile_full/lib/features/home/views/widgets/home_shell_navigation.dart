part of '../home_screen.dart';

final class _HomeShellLayout {
  const _HomeShellLayout({
    required this.useRailNavigation,
    required this.isDesktopPlatform,
    required this.compactKeyboardLayout,
    this.lightweightMode = false,
  });

  final bool useRailNavigation;
  final bool isDesktopPlatform;
  final bool compactKeyboardLayout;
  final bool lightweightMode;
}

final class _HomeAdaptiveShellRequest {
  const _HomeAdaptiveShellRequest({
    required this.context,
    required this.contentSlot,
    required this.strings,
    required this.layout,
  });

  final BuildContext context;
  final Widget contentSlot;
  final AppStrings strings;
  final _HomeShellLayout layout;
}

final class _HomeNavGlyphs {
  const _HomeNavGlyphs({required this.icon, required this.selected});

  final Widget icon;
  final Widget selected;
}

final class _HomeNavItem {
  const _HomeNavItem({
    required this.glyphs,
    required this.label,
    required this.index,
  });

  final _HomeNavGlyphs glyphs;
  final String label;
  final int index;
}

extension _HomeScreenNavigation on _HomeScreenState {
  List<String> _appleNavigationLabels(AppStrings strings) => [
    strings.servers,
    strings.sftp,
    'AI',
    strings.admin,
    strings.lanShare,
  ];

  Widget _buildAdaptiveShell(_HomeAdaptiveShellRequest request) {
    final context = request.context;
    final contentSlot = request.contentSlot;
    final strings = request.strings;
    final useRailNavigation = request.layout.useRailNavigation;
    final isDesktopPlatform = request.layout.isDesktopPlatform;
    final compactKeyboardLayout = request.layout.compactKeyboardLayout;
    final lightweightMode = request.layout.lightweightMode;
    final colorScheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final extended = isDesktopPlatform && width >= AppBreakpoints.wideDesktop;
    final compactHeight = usesCompactRailForHeight(size.height);
    final isNarrowDesktop = isDesktopPlatform && width < AppBreakpoints.desktop;

    final settingsButton = IconButton(
      key: const ValueKey<String>('home-settings-button'),
      tooltip: strings.settings,
      icon: const Icon(Icons.settings_outlined, size: 20),
      style: IconButton.styleFrom(
        minimumSize: Size.square(isDesktopPlatform ? 40 : 48),
        foregroundColor: colorScheme.onSurfaceVariant,
        hoverColor: colorScheme.surfaceContainerHighest,
      ),
      onPressed: () => _openSettings(context),
    );

    if (lightweightMode) {
      return _buildLightweightShell(
        colorScheme: colorScheme,
        useRailNavigation: useRailNavigation,
        settingsButton: settingsButton,
        contentSlot: contentSlot,
      );
    }

    final navigationRail = NavigationRail(
      backgroundColor: Colors.transparent,
      extended: extended,
      minWidth: isDesktopPlatform ? 60 : 72,
      minExtendedWidth: 200,
      labelType: extended
          ? null
          : (compactHeight || isNarrowDesktop)
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      selectedIndex: _selectedIndex,
      onDestinationSelected: _switchNavigationPage,
      leading: (compactHeight || isNarrowDesktop)
          ? const SizedBox(height: 4)
          : _buildRailBrand(context, extended),
      trailing: (compactHeight || isNarrowDesktop)
          ? Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: settingsButton,
            )
          : Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: settingsButton,
                ),
              ),
            ),
      destinations: [
        NavigationRailDestination(
          icon: const Icon(Icons.dns_outlined, size: 20),
          selectedIcon: const Icon(Icons.dns_rounded, size: 20),
          label: Text(strings.servers),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.folder_open_outlined, size: 20),
          selectedIcon: const Icon(Icons.folder_open_rounded, size: 20),
          label: Text(strings.sftp),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.psychology_outlined, size: 20),
          selectedIcon: const Icon(Icons.psychology_rounded, size: 20),
          label: _buildAiLabel(
            context,
            _selectedIndex == _HomeScreenState._aiPage,
          ),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.monitor_heart_outlined, size: 20),
          selectedIcon: const Icon(Icons.monitor_heart_rounded, size: 20),
          label: Text(strings.admin),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.radar_outlined, size: 20),
          selectedIcon: const Icon(Icons.radar_rounded, size: 20),
          label: Text(strings.lanShare),
        ),
      ],
    );

    final glassRailActive = LiquidGlassTheme.isActive(context);

    return Row(
      children: [
        if (!useRailNavigation)
          const SizedBox.shrink()
        else if (compactKeyboardLayout)
          const SizedBox(width: 60)
        else if (glassRailActive)
          AppleGlassNavigation(
            labels: _appleNavigationLabels(strings),
            selectedIndex: _selectedIndex,
            vertical: true,
            width: extended ? 200 : (isDesktopPlatform ? 60 : 72),
            settingsLabel: strings.settings,
            onSelected: _switchNavigationPage,
            onSettings: () => _openSettings(context),
            fallback: LiquidGlassRail(child: navigationRail),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                right: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.8),
                  width: 1,
                ),
              ),
            ),
            child: navigationRail,
          ),
        contentSlot,
      ],
    );
  }

  /// 轻量模式壳层：隐藏其余导航页签，只保留键鼠共享主区域与设置入口。
  Widget _buildLightweightShell({
    required ColorScheme colorScheme,
    required bool useRailNavigation,
    required Widget settingsButton,
    required Widget contentSlot,
  }) {
    if (!useRailNavigation) {
      return Stack(
        children: [
          Row(children: [contentSlot]),
          Positioned(
            left: 12,
            bottom: 12,
            child: Material(
              color: colorScheme.surfaceContainerHigh,
              shape: const CircleBorder(),
              elevation: 2,
              child: settingsButton,
            ),
          ),
        ],
      );
    }
    final divider = BorderSide(
      color: colorScheme.outlineVariant.withValues(alpha: 0.8),
    );
    return Row(
      children: [
        Container(
          key: const ValueKey<String>('home-lightweight-rail'),
          width: 56,
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border(right: divider),
          ),
          child: Column(
            children: [
              const SizedBox(height: 16),
              Icon(Icons.bolt_rounded, color: colorScheme.primary, size: 22),
              const Spacer(),
              settingsButton,
              const SizedBox(height: 12),
            ],
          ),
        ),
        contentSlot,
      ],
    );
  }

  Widget _buildRailBrand(BuildContext context, bool extended) {
    final colors = Theme.of(context).colorScheme;
    final mark = Icon(Icons.terminal_rounded, color: colors.primary, size: 22);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      child: extended
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                mark,
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'SSH Mobile',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            )
          : mark,
    );
  }

  Widget _buildBottomNavigation(BuildContext context, AppStrings strings) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mobileMetrics = mobileUiMetricsOf(context);

    // 液态玻璃皮肤激活时改用浮岛玻璃底栏；标准模式继续用下面的原有实现。
    final glassNavigationBar = _buildGlassBottomNavigation(
      context,
      mobileMetrics,
      strings,
    );
    if (glassNavigationBar != null) {
      return AppleGlassNavigation(
        labels: _appleNavigationLabels(strings),
        selectedIndex: _selectedIndex,
        vertical: false,
        onSelected: _switchNavigationPage,
        fallback: glassNavigationBar,
      );
    }

    final navIsDark = Theme.of(context).brightness == Brightness.dark;
    final navContent = SafeArea(
      top: false,
      child: SizedBox(
        height: mobileMetrics.navigationHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: _mobileNavItems(context, mobileMetrics, strings),
          ),
        ),
      ),
    );

    if (appUiStyleOf(context) == AppUiStyle.redesigned) {
      // 新界面体系：底栏不再画那条横贯全站的上边框，改用向上一层的阴影抬起自己；
      // 仍然是扁平底栏，不做浮岛胶囊（AGENTS §8）。
      // 阴影必须画在 Material **外面**：BoxDecoration 只带 boxShadow 时
      // drawShadow 会用阴影色把形状内部也填一遍，压在 Material 底色上就是
      // 一层半透明黑（深色下底栏反而更暗、浅色下发灰，真机像素已验证）。
      return DecoratedBox(
        key: const ValueKey('app-bottom-nav-elevation'),
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: colorScheme.shadow.withValues(
                alpha: navIsDark ? 0.40 : 0.07,
              ),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        // 深色下把底栏抬到 surfaceContainer：近黑背景上阴影画不出层次，
        // 只能靠底色，形成 页面 < 底栏 < 卡片面 的三级。
        child: Material(
          color: navIsDark ? colorScheme.surfaceContainer : colorScheme.surface,
          child: navContent,
        ),
      );
    }

    return Material(
      color: colorScheme.surface,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.8),
              width: 1,
            ),
          ),
        ),
        child: navContent,
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context,
    MobileUiMetrics mobileMetrics,
    _HomeNavItem item,
  ) {
    final isSelected = _selectedIndex == item.index;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Expanded(
      child: HomeNavigationSemantics(
        semanticsKey: ValueKey<String>('home-nav-${item.index}'),
        label: item.label,
        selected: isSelected,
        onTap: () => _switchNavigationPage(item.index),
        child: TactileFeedback(
          onTap: () => _switchNavigationPage(item.index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(
                data: IconThemeData(
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  size: mobileMetrics.navigationIconSize,
                ),
                child: isSelected ? item.glyphs.selected : item.glyphs.icon,
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  fontSize: mobileMetrics.navigationLabelSize,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAiLabel(BuildContext context, bool isSelected) {
    // ui-consistency: allow raw-ui-copy: Conventional navigation abbreviation in both locales.
    return const Text('AI');
  }

  List<Widget> _mobileNavItems(
    BuildContext context,
    MobileUiMetrics mobileMetrics,
    AppStrings strings,
  ) {
    return [
      _buildNavItem(
        context,
        mobileMetrics,
        _HomeNavItem(
          glyphs: const _HomeNavGlyphs(
            icon: Icon(Icons.dns_outlined, size: 20),
            selected: Icon(Icons.dns_rounded, size: 20),
          ),
          label: strings.servers,
          index: _HomeScreenState._serverPage,
        ),
      ),
      _buildNavItem(
        context,
        mobileMetrics,
        _HomeNavItem(
          glyphs: const _HomeNavGlyphs(
            icon: Icon(Icons.folder_open_outlined, size: 20),
            selected: Icon(Icons.folder_open_rounded, size: 20),
          ),
          label: strings.sftp,
          index: _HomeScreenState._sftpPage,
        ),
      ),
      _buildNavItem(
        context,
        mobileMetrics,
        _HomeNavItem(
          glyphs: const _HomeNavGlyphs(
            icon: Icon(Icons.psychology_outlined, size: 20),
            selected: Icon(Icons.psychology_rounded, size: 20),
          ),
          label: 'AI',
          index: _HomeScreenState._aiPage,
        ),
      ),
      _buildNavItem(
        context,
        mobileMetrics,
        _HomeNavItem(
          glyphs: const _HomeNavGlyphs(
            icon: Icon(Icons.monitor_heart_outlined, size: 20),
            selected: Icon(Icons.monitor_heart_rounded, size: 20),
          ),
          label: strings.admin,
          index: _HomeScreenState._adminPage,
        ),
      ),
      _buildNavItem(
        context,
        mobileMetrics,
        _HomeNavItem(
          glyphs: const _HomeNavGlyphs(
            icon: Icon(Icons.radar_outlined, size: 20),
            selected: Icon(Icons.radar_rounded, size: 20),
          ),
          label: strings.lanShare,
          index: _HomeScreenState._logPage,
        ),
      ),
    ];
  }

  /// 玻璃模式返回浮岛底栏；标准模式返回 `null`，调用方继续用原有实现。
  Widget? _buildGlassBottomNavigation(
    BuildContext context,
    MobileUiMetrics mobileMetrics,
    AppStrings strings,
  ) {
    if (!LiquidGlassTheme.isActive(context)) return null;

    return LiquidGlassNavBar(
      selectedIndex: _selectedIndex,
      height: mobileMetrics.navigationHeight,
      // 药丸抱图标：把导航项真正使用的图标/文字尺寸交给皮肤，胶囊才会对齐图标块。
      iconSize: mobileMetrics.navigationIconSize,
      labelSize: mobileMetrics.navigationLabelSize,
      children: _mobileNavItems(context, mobileMetrics, strings),
    );
  }
}
