part of 'app_theme.dart';

/// Corner constraints shared by cards, panels and bottom sheets.
class AppSurfaceGeometry {
  const AppSurfaceGeometry({
    this.radius,
    this.padding,
    this.bottomAnchored = false,
  });
  final double? radius;
  final EdgeInsetsGeometry? padding;
  final bool bottomAnchored;
}

/// Shared surface responsibilities. The skin decides how each is painted.
enum AppSurfaceRole {
  page,
  content,
  section,
  navigation,
  toolbar,
  composer,
  floating,
  overlay,
  menu,
  drawer,
}

/// 可选的「表面渲染」接缝：允许外部皮肤在**不修改组件结构**的前提下，
/// 替换 app_ui 容器的底板绘制（页面底、卡片、栏、浮层）。
///
/// 契约要点：
/// - app_ui 自身与默认主题**永不**注册本接缝，因此默认渲染路径与本接缝引入
///   之前完全一致（逐像素不变）。
/// - 每个方法返回 `null` 表示「不适用，使用 app_ui 现有绘制」；返回非空 Widget
///   表示「由皮肤负责绘制该底板」，组件的结构、尺寸与语义仍由 app_ui 决定。
/// - 实现方不得改变子节点布局约束：底板必须保持与默认实现相同的外部尺寸
///   （页面底填满、卡片无 margin、栏高 [AppSurfaceStyle.barSurface] 的 height）。
/// - 皮肤实现放在独立包（例如 `app_ui_liquid_glass`），不得写回 app_ui。
/// - 实现方以 `extends AppSurfaceStyle` 接入：未覆写的接缝自动保持默认绘制，
///   后续 app_ui 新增接缝时不会破坏既有皮肤。
abstract class AppSurfaceStyle {
  const AppSurfaceStyle();

  /// 允许有半透明顶栏的皮肤将列表视口延伸到栏下。
  bool get scrollUnderBars => false;

  /// Whether an ancestor in the same route already owns the workspace paint.
  bool hasPageSurface(BuildContext context) => false;

  /// Marks a workspace whose scaffold already paints the route background.
  Widget scaffoldBody(BuildContext context, Widget body) => body;

  /// Returns null when the caller should keep its default Material surface.
  Widget? surface(
    BuildContext context,
    AppSurfaceRole role, {
    required Widget child,
    AppSurfaceGeometry geometry = const AppSurfaceGeometry(),
  }) => null;

  /// 页面底板：替代 `AppPageSurface` 的 `Material(canvas)`。
  Widget? pageSurface(BuildContext context, Widget child) =>
      surface(context, AppSurfaceRole.page, child: child);

  /// 卡片/分区底板：替代 `AppSectionCard` 与内聚空状态容器的 `Card`。
  ///
  /// [radius] 是 app_ui 的默认圆角令牌；皮肤可按自身刻度绘制。
  Widget? cardSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) => surface(
    context,
    AppSurfaceRole.section,
    child: child,
    geometry: AppSurfaceGeometry(radius: radius),
  );

  /// 栏底板：替代 `AppToolbar` 的底框。实现方负责 [height] 与 [padding]。
  Widget? barSurface(
    BuildContext context, {
    required double height,
    required EdgeInsetsGeometry padding,
    required Widget child,
  }) {
    final panel = surface(
      context,
      AppSurfaceRole.toolbar,
      child: Padding(padding: padding, child: child),
    );
    return panel == null ? null : SizedBox(height: height, child: panel);
  }

  /// 浮层底板：替代 `AppDialog` / `AppBottomSheet` 的容器绘制。
  ///
  /// [bottomAnchored] 为 true 时浮层贴住屏幕底边（BottomSheet），实现方应只
  /// 圆角顶部两角。
  Widget? overlaySurface(
    BuildContext context, {
    required double radius,
    required Widget child,
    bool bottomAnchored = false,
  }) => surface(
    context,
    AppSurfaceRole.overlay,
    child: child,
    geometry: AppSurfaceGeometry(
      radius: radius,
      bottomAnchored: bottomAnchored,
    ),
  );

  /// 顶栏背景：作为 `AppPageAppBar` 的 `flexibleSpace`，提供滚动穿透模糊与发丝高光。
  Widget? appBarBackground(BuildContext context) => surface(
    context,
    AppSurfaceRole.navigation,
    child: const SizedBox.expand(),
  );

  /// 悬浮操作按钮底板：替代 `AppFloatingActionButton` 的容器绘制。
  Widget? floatingActionSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) => surface(
    context,
    AppSurfaceRole.floating,
    child: child,
    geometry: AppSurfaceGeometry(radius: radius),
  );

  /// 底部浮岛输入栏底板：替代 `AppComposerContainer` 的容器绘制。
  Widget? composerSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) => surface(
    context,
    AppSurfaceRole.composer,
    child: child,
    geometry: AppSurfaceGeometry(radius: radius),
  );

  /// 侧边抽屉底板：替代 `AppDrawerContainer` 的容器绘制。
  Widget? drawerSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) => surface(
    context,
    AppSurfaceRole.drawer,
    child: child,
    geometry: AppSurfaceGeometry(radius: radius),
  );
}

/// 把 [AppSurfaceStyle] 挂到 [ThemeData.extensions] 上，使其自动传播到路由、
/// Dialog、BottomSheet、Tooltip 与菜单等 Overlay 子树。
///
/// 样式对象是行为而非可插值的颜色，因此 [lerp] 不做过渡：切换视觉风格时
/// 立即整体替换，与 `themeAnimationDuration: Duration.zero` 的根主题策略一致。
@immutable
class AppSurfaceStyleExtension
    extends ThemeExtension<AppSurfaceStyleExtension> {
  const AppSurfaceStyleExtension({required this.style});

  final AppSurfaceStyle style;

  @override
  AppSurfaceStyleExtension copyWith({AppSurfaceStyle? style}) {
    return AppSurfaceStyleExtension(style: style ?? this.style);
  }

  @override
  AppSurfaceStyleExtension lerp(
    ThemeExtension<AppSurfaceStyleExtension>? other,
    double t,
  ) {
    if (other is AppSurfaceStyleExtension) return other;
    return this;
  }

  @override
  bool operator ==(Object other) =>
      other is AppSurfaceStyleExtension && other.style == style;

  @override
  int get hashCode => style.hashCode;
}

/// 组件内部解析接缝的单一入口；未注册皮肤时返回 `null`。
AppSurfaceStyle? appSurfaceStyleOf(BuildContext context) {
  return Theme.of(context).extension<AppSurfaceStyleExtension>()?.style;
}
