import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';
import 'app_card_atoms.dart';
import 'app_card_shape.dart';
import 'app_card_tokens.dart';

/// 新一代卡片容器。**旧卡片（`AppSectionCard` 等）保持原样**，本组件是并行新增，
/// 页面按需迁移。
///
/// 与旧卡片的差别全部在**结构**，不加任何装饰（无渐变、无阴影、无毛玻璃）：
///
/// - [AppCardVariant] 四种角色各有各的容器：`group` 描边分块、`panel` 无边面板、
///   `list` 行容器、`tile` 可点条目 —— 不再一个盒子套所有语义。
/// - [AppCardDensity] 三档密度只改内边距与行距，字号一律走 `AppTypography`。
/// - 状态用**左缘轨道 + 色点**表达（[AppCardStatus]），选中用轨道加粗与淡底，
///   不再"整块卡片染一层强调色"。
/// - 可点时整块都是热区并有墨渍、悬停、按压态；旧卡片只有 header 可点。
/// - 经 `AppSurfaceStyle.cardSurface` 接缝接管：皮肤开启时底板交给皮肤绘制，
///   **布局、尺寸、热区、语义完全不变**。
class AppCard extends StatefulWidget {
  const AppCard({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.actions,
    this.variant = AppCardVariant.group,
    this.density = AppCardDensity.regular,
    this.status,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.padding,
    this.expanded,
    this.contentGap,
  }) : rows = null;

  /// 行容器：`Surface + Row + Divider`。行与行之间自动插发丝线，
  /// 取代「卡片里再套一圈描边 Container 再放 ListTile」的三层嵌套。
  ///
  /// 默认 [AppCardVariant.list]（不画容器盒子）；设置页想要一个**有边框的分组**
  /// 承载这些行时传 [AppCardVariant.group]，行的规格完全不变。
  const AppCard.rows({
    super.key,
    required this.rows,
    this.variant = AppCardVariant.list,
    this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.actions,
    this.density = AppCardDensity.regular,
    this.padding,
    this.contentGap,
  }) : status = null,
       selected = false,
       leading = null,
       expanded = null,
       child = const SizedBox.shrink(),
       onTap = null,
       onLongPress = null;

  final Widget child;
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;

  /// 通常是 [AppCardActions]：发丝线 + 右对齐动作。
  final Widget? actions;
  final AppCardVariant variant;
  final AppCardDensity density;
  final AppCardStatus? status;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsets? padding;
  final List<Widget>? rows;

  /// 折叠态语义（读屏用）。仅在有 [onTap] 时有意义。
  final bool? expanded;

  /// 覆盖 header 与内容之间的间距；null 时用密度刻度。
  /// 只用于旧组件映射到新体系时保持既有节奏。
  final double? contentGap;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _hovered = false;

  bool get _interactive => widget.onTap != null || widget.onLongPress != null;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final metrics = AppCardMetrics.resolve(
      context,
      variant: widget.variant,
      density: widget.density,
    );
    final outline = AppCardOutline.of(context);
    final shape = AppContinuousBorder(radius: metrics.containerRadius);

    // 少线原则（新界面体系）：容器不描边，层次靠底色差与一层紧阴影；
    // 线条只保留面板 header 下的发丝线与高密度数据表的行分隔。
    final boxed =
        widget.variant == AppCardVariant.group ||
        widget.variant == AppCardVariant.tile;
    // 深色（尤其 OLED 纯黑）下 surface 与页面底同为黑，阴影也不起作用：
    // 容器必须显式抬一层底色，否则「无描边分层」直接失效（真机反馈）。
    final baseFill = boxed
        ? (isDark ? colors.surfaceContainerHighest : colors.surface)
        : Colors.transparent;
    // 只有「选中」这种语义状态才值得一条线。
    final borderColor = (boxed && widget.selected) ? outline.emphasis : null;
    final elevation = boxed
        ? [
            BoxShadow(
              color: colors.shadow.withValues(alpha: isDark ? 0.34 : 0.055),
              blurRadius: 12,
              offset: const Offset(0, 2),
            ),
          ]
        : null;

    // 悬停只改颜色不改几何；按下交给 InkWell 的墨渍。
    final hoverTint = _hovered && _interactive
        ? colors.primary.withValues(alpha: isDark ? 0.06 : 0.035)
        : null;
    final selectedTint = widget.selected
        ? colors.primary.withValues(alpha: 0.10)
        : null;

    // idle 表示「没有事件」，不配占着那条全站重复最多的竖线。
    final status = widget.status;
    final railColor = status != null && status != AppCardStatus.idle
        ? AppCardStatusTone.of(context, status).rail
        : widget.selected
        ? colors.primary
        : null;
    final railWidth = railColor == null
        ? 0.0
        : AppCardStatusTone.railWidth(selected: widget.selected);

    // 内容左侧留出轨道位，避免轨道压住首个字形。
    final basePadding = widget.padding ?? metrics.padding;
    final contentPadding = railColor == null
        ? basePadding
        : basePadding.copyWith(left: basePadding.left + railWidth);

    final content = Padding(
      padding: contentPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hasHeader) ...[
            _header(context, metrics),
            SizedBox(height: widget.contentGap ?? metrics.headerGap),
          ],
          if (widget.variant == AppCardVariant.panel && _hasHeader) ...[
            Divider(height: 1, thickness: 1, color: outline.hair),
            SizedBox(height: metrics.headerGap),
          ],
          ..._body(context, metrics, outline),
          if (widget.actions != null) widget.actions!,
        ],
      ),
    );

    final skinned = appSurfaceStyleOf(
      context,
    )?.cardSurface(context, radius: metrics.containerRadius, child: content);

    final inner = Stack(
      children: [
        if (skinned == null)
          Positioned.fill(
            child: AnimatedContainer(
              key: const ValueKey('app-card-shell'),
              duration: AppMotion.fast,
              curve: AppMotion.standardEasing,
              decoration: ShapeDecoration(
                color: baseFill,
                shape: borderColor == null
                    ? shape
                    : AppContinuousBorder(
                        radius: shape.radius,
                        side: BorderSide(color: borderColor, width: 1),
                      ),
              ),
            ),
          ),
        if (selectedTint case final tint?)
          Positioned.fill(
            child: ColoredBox(
              key: const ValueKey('app-card-selected'),
              color: tint,
            ),
          ),
        if (hoverTint case final tint?)
          Positioned.fill(
            child: AnimatedContainer(
              key: const ValueKey('app-card-hover'),
              duration: AppMotion.fast,
              curve: AppMotion.standardEasing,
              color: tint,
            ),
          ),
        if (railColor case final rail?)
          Positioned(
            key: const ValueKey('app-card-rail'),
            left: 0,
            top: 0,
            bottom: 0,
            width: railWidth,
            child: ColoredBox(color: rail),
          ),
        skinned ?? content,
      ],
    );

    // iOS 连续曲率：裁切、描边、墨渍用同一条超椭圆路径。
    Widget surface = Container(
      decoration: ShapeDecoration(shape: shape),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: _interactive
            ? InkWell(
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                customBorder: shape,
                child: inner,
              )
            : inner,
      ),
    );

    // 阴影画在裁切之外：ClipRRect 会裁掉子节点的阴影。
    if (elevation case final shadows?) {
      surface = DecoratedBox(
        key: const ValueKey('app-card-elevation'),
        decoration: ShapeDecoration(shape: shape, shadows: shadows),
        child: surface,
      );
    }

    if (_interactive) {
      surface = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: surface,
      );
    }

    return Semantics(
      container: true,
      button: _interactive,
      selected: widget.selected,
      expanded: widget.expanded,
      label: widget.title,
      onTap: widget.onTap,
      child: ExcludeSemantics(child: surface),
    );
  }

  bool get _hasHeader =>
      widget.title != null ||
      widget.subtitle != null ||
      widget.icon != null ||
      widget.leading != null ||
      widget.trailing != null;

  List<Widget> _body(
    BuildContext context,
    AppCardMetrics metrics,
    AppCardOutline outline,
  ) {
    final rows = widget.rows;
    if (rows == null) return [widget.child];

    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        children.add(Divider(height: 1, thickness: 1, color: outline.hair));
      }
      children.add(rows[i]);
    }
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ];
  }

  Widget _header(BuildContext context, AppCardMetrics metrics) {
    final colors = Theme.of(context).colorScheme;
    final typography = context.typography;

    // 卡片标题只有两档：容器级用 sectionTitle，条目级用 body·w600。
    // 旧体系里 13/14/15/16 四种「卡片标题」并存的漂移在这里收口。
    final titleStyle = widget.variant == AppCardVariant.tile
        ? typography.body.copyWith(fontWeight: FontWeight.w600)
        : typography.sectionTitle;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          _LeadingBadge(
            icon: widget.icon!,
            radius: metrics.innerRadius,
            status: widget.status,
          ),
          const SizedBox(width: AppSpacing.md),
        ],
        if (widget.leading != null) ...[
          widget.leading!,
          const SizedBox(width: AppSpacing.md),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.title != null)
                Text(
                  widget.title!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle.copyWith(color: colors.onSurface),
                ),
              if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: typography.metadata.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (widget.trailing != null) ...[
          const SizedBox(width: AppSpacing.md),
          widget.trailing!,
        ],
      ],
    );
  }
}

/// header 前导图标：中性底 + 语义色图标。**不再用「主色底 0.12 + 主色图标」
/// 给每张卡贴一枚同色徽章** —— 那正是"满屏一个味道"的成因。
class _LeadingBadge extends StatelessWidget {
  const _LeadingBadge({
    required this.icon,
    required this.radius,
    required this.status,
  });

  final IconData icon;
  final double radius;
  final AppCardStatus? status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = status == null
        ? colors.onSurfaceVariant
        : AppCardStatusTone.of(context, status!).label;

    return SizedBox.square(
      dimension: 28,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(icon, size: 16, color: color),
      ),
    );
  }
}

/// [AppCard.rows] 里的一行：紧凑、可点、hover 可见。
///
/// 用于替代「卡内再嵌描边 Container + ListTile」的三层结构。
class AppCardRow extends StatefulWidget {
  const AppCardRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.status,
    this.density = AppCardDensity.regular,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final AppCardStatus? status;
  final AppCardDensity density;

  @override
  State<AppCardRow> createState() => _AppCardRowState();
}

class _AppCardRowState extends State<AppCardRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final metrics = AppCardMetrics.resolve(
      context,
      variant: AppCardVariant.list,
      density: widget.density,
    );
    final typography = context.typography;
    final railColor = widget.status == null
        ? null
        : AppCardStatusTone.of(context, widget.status!).rail;
    final railWidth = AppCardStatusTone.railWidth(selected: widget.selected);

    final content = Padding(
      padding: EdgeInsets.only(
        left: metrics.padding.left + (railColor == null ? 0 : railWidth),
        right: metrics.padding.right,
        top: metrics.padding.top,
        bottom: metrics.padding.bottom,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.metadata.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: AppSpacing.md),
            widget.trailing!,
          ],
        ],
      ),
    );

    Widget row = Stack(
      children: [
        if (widget.selected)
          Positioned.fill(
            child: ColoredBox(color: colors.primary.withValues(alpha: 0.10)),
          ),
        if (_hovered && widget.onTap != null)
          Positioned.fill(
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.standardEasing,
              color: colors.primary.withValues(alpha: isDark ? 0.06 : 0.035),
            ),
          ),
        if (railColor != null)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: railWidth,
            child: ColoredBox(color: railColor),
          ),
        content,
      ],
    );

    if (widget.onTap != null) {
      row = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(onTap: widget.onTap, child: row),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: metrics.minContentHeight),
      child: row,
    );
  }
}
