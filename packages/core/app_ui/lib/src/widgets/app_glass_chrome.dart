import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_surface.dart';

/// 接入 [AppSurfaceStyle.appBarBackground] 接缝的标准顶栏。
///
/// 未注册皮肤或皮肤返回 `null` 时，等价于普通 Material [AppBar]；
/// 皮肤接管时自动把背景交给 `flexibleSpace` 并在滚动穿透时保持零阴影。
class AppPageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AppPageAppBar({
    super.key,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.title,
    this.actions,
    this.flexibleSpace,
    this.bottom,
    this.elevation,
    this.scrolledUnderElevation,
    this.surfaceTintColor,
    this.shadowColor,
    this.shape,
    this.backgroundColor,
    this.foregroundColor,
    this.centerTitle,
    this.titleSpacing,
    this.toolbarHeight,
    this.leadingWidth,
  });

  final Widget? leading;
  final bool automaticallyImplyLeading;
  final Widget? title;
  final List<Widget>? actions;
  final Widget? flexibleSpace;
  final PreferredSizeWidget? bottom;
  final double? elevation;
  final double? scrolledUnderElevation;
  final Color? surfaceTintColor;
  final Color? shadowColor;
  final ShapeBorder? shape;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool? centerTitle;
  final double? titleSpacing;
  final double? toolbarHeight;
  final double? leadingWidth;

  @override
  Size get preferredSize => Size.fromHeight(
    (toolbarHeight ?? kToolbarHeight) + (bottom?.preferredSize.height ?? 0),
  );

  @override
  Widget build(BuildContext context) {
    final skinBackground = appSurfaceStyleOf(
      context,
    )?.appBarBackground(context);
    final Widget? effectiveFlexibleSpace;
    if (skinBackground == null) {
      effectiveFlexibleSpace = flexibleSpace;
    } else if (flexibleSpace == null) {
      effectiveFlexibleSpace = skinBackground;
    } else {
      effectiveFlexibleSpace = Stack(
        fit: StackFit.expand,
        children: <Widget>[skinBackground, flexibleSpace!],
      );
    }

    return AppBar(
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      title: title,
      actions: actions,
      flexibleSpace: effectiveFlexibleSpace,
      bottom: bottom,
      elevation: skinBackground != null ? 0 : elevation,
      scrolledUnderElevation: skinBackground != null
          ? 0
          : scrolledUnderElevation,
      surfaceTintColor: skinBackground != null
          ? Colors.transparent
          : surfaceTintColor,
      shadowColor: skinBackground != null ? Colors.transparent : shadowColor,
      shape: skinBackground != null ? null : shape,
      backgroundColor: skinBackground != null
          ? Colors.transparent
          : backgroundColor,
      foregroundColor: foregroundColor,
      centerTitle: centerTitle,
      titleSpacing: titleSpacing,
      toolbarHeight: toolbarHeight,
      leadingWidth: leadingWidth,
    );
  }
}

/// 接入 [AppSurfaceStyle.floatingActionSurface] 接缝的悬浮操作按钮。
///
/// 皮肤未激活时退化为标准 Material [FloatingActionButton]；
/// 皮肤接管时保持 >=56dp 触控热区、按钮语义与 Tooltip。
class AppFloatingActionButton extends StatelessWidget {
  const AppFloatingActionButton({
    super.key,
    required this.onPressed,
    required this.icon,
    this.label,
    this.tooltip,
    this.heroTag,
    this.radius = AppTheme.radiusLarge,
  });

  final VoidCallback? onPressed;
  final Widget icon;
  final Widget? label;
  final String? tooltip;
  final Object? heroTag;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurface;
    final content = label == null
        ? SizedBox(
            width: 56,
            height: 56,
            child: Center(
              child: IconTheme.merge(
                data: IconThemeData(color: foreground, size: 24),
                child: icon,
              ),
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconTheme.merge(
                  data: IconThemeData(color: foreground, size: 20),
                  child: icon,
                ),
                const SizedBox(width: AppSpacing.sm),
                DefaultTextStyle.merge(
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                  child: label!,
                ),
              ],
            ),
          );

    final interactive = Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onPressed,
        child: content,
      ),
    );

    final skinned = appSurfaceStyleOf(
      context,
    )?.floatingActionSurface(context, radius: radius, child: interactive);
    if (skinned != null) {
      Widget button = Semantics(
        button: true,
        enabled: onPressed != null,
        label: tooltip,
        child: skinned,
      );
      if (tooltip != null && tooltip!.isNotEmpty) {
        button = Tooltip(message: tooltip!, child: button);
      }
      return button;
    }

    if (label != null) {
      return FloatingActionButton.extended(
        heroTag: heroTag,
        onPressed: onPressed,
        tooltip: tooltip,
        icon: icon,
        label: label!,
      );
    }
    return FloatingActionButton(
      heroTag: heroTag,
      onPressed: onPressed,
      tooltip: tooltip,
      child: icon,
    );
  }
}

/// 接入 [AppSurfaceStyle.composerSurface] 接缝的底部输入栏/操作栏容器。
///
/// 皮肤未激活时绘制带 1px 顶线的标准实色底栏；
/// 皮肤接管时以浮岛容器承载输入区并保留安全区留白。
class AppComposerContainer extends StatelessWidget {
  const AppComposerContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    this.floatingMargin = const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.xs,
      AppSpacing.md,
      AppSpacing.sm,
    ),
    this.radius = AppTheme.radiusDialog,
    this.safeAreaBottom = true,
    this.fallbackDecoration,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry floatingMargin;
  final double radius;
  final bool safeAreaBottom;
  final BoxDecoration? fallbackDecoration;

  @override
  Widget build(BuildContext context) {
    final padded = Padding(padding: padding, child: child);
    final skinned = appSurfaceStyleOf(
      context,
    )?.composerSurface(context, radius: radius, child: padded);

    if (skinned != null) {
      final floating = Padding(padding: floatingMargin, child: skinned);
      return safeAreaBottom ? SafeArea(top: false, child: floating) : floating;
    }

    final colors = Theme.of(context).colorScheme;
    final bar = DecoratedBox(
      decoration:
          fallbackDecoration ??
          BoxDecoration(
            color: colors.surface,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.8),
              ),
            ),
          ),
      child: safeAreaBottom ? SafeArea(top: false, child: padded) : padded,
    );
    return bar;
  }
}

/// 接入 [AppSurfaceStyle.drawerSurface] 接缝的侧边抽屉容器。
///
/// 皮肤未激活时原样使用 Material [Drawer]；
/// 皮肤接管时把表面绘制委托给皮肤并保持抽屉宽度与语义不变。
class AppDrawerContainer extends StatelessWidget {
  const AppDrawerContainer({
    super.key,
    required this.child,
    this.width,
    this.radius = AppTheme.radiusLarge,
  });

  final Widget child;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final skinned = appSurfaceStyleOf(
      context,
    )?.drawerSurface(context, radius: radius, child: child);
    if (skinned != null) {
      return Drawer(
        width: width,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(),
        child: skinned,
      );
    }
    return Drawer(width: width, child: child);
  }
}

/// A route with scrolling content. Apply the supplied inset to the scrollable's
/// content padding so its viewport can paint underneath the toolbar.
class AppScrollScaffold extends StatelessWidget {
  const AppScrollScaffold({
    super.key,
    required this.appBar,
    required this.bodyBuilder,
    this.bottomNavigationBar,
  });

  final AppPageAppBar appBar;
  final Widget Function(BuildContext context, double topInset) bodyBuilder;
  final Widget? bottomNavigationBar;

  /// 把栏高折算到列表内容边距，避免遮挡第一项。
  @override
  Widget build(BuildContext context) {
    final style = appSurfaceStyleOf(context);
    final underlap = style?.scrollUnderBars ?? false;
    return Scaffold(
      extendBodyBehindAppBar: underlap,
      appBar: appBar,
      bottomNavigationBar: bottomNavigationBar,
      body: Builder(
        builder: (bodyContext) {
          final top = underlap ? MediaQuery.paddingOf(bodyContext).top : 0.0;
          final body = bodyBuilder(bodyContext, top);
          // The scaffold already paints the route surface under translucent bars.
          if (underlap) {
            return style!.scaffoldBody(
              bodyContext,
              MediaQuery.removePadding(
                context: bodyContext,
                removeTop: true,
                child: body,
              ),
            );
          }
          return AppPageSurface(child: body);
        },
      ),
    );
  }
}

/// The same workspace may be a retained tab or an independent route.
class AppWorkspaceScaffold extends StatelessWidget {
  const AppWorkspaceScaffold({super.key, required this.body});
  final AppPageSurface body;

  /// 同一路由的嵌入工作区复用外层底色。
  @override
  Widget build(BuildContext context) {
    final style = appSurfaceStyleOf(context);
    final embedded = style?.hasPageSurface(context) ?? false;
    return Scaffold(
      backgroundColor: embedded ? Colors.transparent : null,
      body: style?.scaffoldBody(context, body) ?? body,
    );
  }
}
