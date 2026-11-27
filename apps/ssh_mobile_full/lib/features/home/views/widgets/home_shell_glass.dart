part of '../home_screen.dart';

/// 移动端底栏导航项与液态玻璃外壳。
///
/// 标准模式与玻璃模式**共用同一组导航项**（图标、语义、触控热区、触感反馈
/// 完全一致），皮肤只替换承载它们的容器：标准 = 贴边实色条；玻璃 = 浮岛玻璃条
/// + 液态选中药丸。
extension _HomeScreenLiquidGlassChrome on _HomeScreenState {
  List<Widget> _mobileNavItems(
    BuildContext context,
    MobileUiMetrics mobileMetrics,
    AppStrings strings,
  ) {
    return [
      _buildNavItem(
        context: context,
        mobileMetrics: mobileMetrics,
        icon: const Icon(Icons.dns_outlined, size: 20),
        selectedIcon: const Icon(Icons.dns_rounded, size: 20),
        label: strings.servers,
        index: _HomeScreenState._serverPage,
      ),
      _buildNavItem(
        context: context,
        mobileMetrics: mobileMetrics,
        icon: const Icon(Icons.folder_open_outlined, size: 20),
        selectedIcon: const Icon(Icons.folder_open_rounded, size: 20),
        label: strings.sftp,
        index: _HomeScreenState._sftpPage,
      ),
      _buildNavItem(
        context: context,
        mobileMetrics: mobileMetrics,
        icon: const Icon(Icons.psychology_outlined, size: 20),
        selectedIcon: const Icon(Icons.psychology_rounded, size: 20),
        label: 'AI',
        index: _HomeScreenState._aiPage,
      ),
      _buildNavItem(
        context: context,
        mobileMetrics: mobileMetrics,
        icon: const Icon(Icons.monitor_heart_outlined, size: 20),
        selectedIcon: const Icon(Icons.monitor_heart_rounded, size: 20),
        label: strings.admin,
        index: _HomeScreenState._adminPage,
      ),
      _buildNavItem(
        context: context,
        mobileMetrics: mobileMetrics,
        icon: const Icon(Icons.radar_outlined, size: 20),
        selectedIcon: const Icon(Icons.radar_rounded, size: 20),
        label: strings.lanShare,
        index: _HomeScreenState._logPage,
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
