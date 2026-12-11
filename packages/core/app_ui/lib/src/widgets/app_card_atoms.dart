import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';
import 'app_card_tokens.dart';

/// 卡片体系的**信息原子**：把「状态 / 端点 / 元数据 / 动作区」做成组件，
/// 取代全站手抄的状态胶囊配方（(.34/.12)(.28/.12)(.24/.11)(.35/.12)(.24/.07)）
/// 与 `'$user@$host:$port'` 这类拼接字符串。
///
/// 只新增，不改动既有组件。

/// 等宽 + 表格数字：主机、端口、字节数、时延这类必须**竖着对齐**的技术串。
TextStyle appCardMono(BuildContext context, {bool small = true}) {
  final typography = context.typography;
  return (small ? typography.codeSmall : typography.code).copyWith(
    fontFamily: 'monospace',
    fontFamilyFallback: AppTheme.monospaceFallback,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// 状态点 + 可选文字。取代各处手抄的「描边 pill + 染色底 pill」。
///
/// 颜色与形状都由 [AppCardStatusTone] 决定：明度承载强度，warning 是**空心环**，
/// 只有 error 带色；是否呼吸同样由标度决定，调用方不再自己决定动画。
class AppStatusDot extends StatelessWidget {
  const AppStatusDot({super.key, required this.status, this.label});

  final AppCardStatus status;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tone = AppCardStatusTone.of(context, status);

    final dot = SizedBox.square(
      dimension: 12,
      child: Center(
        child: _PulsingDot(
          color: tone.dot,
          filled: tone.filled,
          pulse: tone.pulse,
        ),
      ),
    );

    if (label == null) return dot;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot,
        const SizedBox(width: 6),
        Text(
          label!,
          style: context.typography.metadata.copyWith(color: tone.label),
        ),
      ],
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot({
    required this.color,
    required this.filled,
    required this.pulse,
  });

  final Color color;
  final bool filled;
  final bool pulse;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _PulsingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulse != widget.pulse) _sync();
  }

  void _sync() {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final shouldAnimate = widget.pulse && !reduceMotion;
    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final halo = t < 0.5 ? t * 2 : (1 - t) * 2;
        // 只有脉冲才调制 alpha：静态点必须按标度原色绘制，
        // 否则 t=0 的 0.35 会把「已连接」压得比「连接中」还浅。
        final factor = widget.pulse ? 0.55 + halo * 0.45 : 1.0;
        final tint = widget.color.withValues(alpha: widget.color.a * factor);
        return SizedBox.square(
          dimension: 8 + halo * 2,
          child: DecoratedBox(
            key: const ValueKey('app-status-dot'),
            decoration: widget.filled
                ? BoxDecoration(color: tint, shape: BoxShape.circle)
                // 空心环：不用彩色也能读出「不对劲但不致命」。
                : BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: tint, width: 2),
                  ),
          ),
        );
      },
    );
  }
}

/// 端点串：`user@host:port`。**分字段渲染**而不是拼字符串 ——
/// 主机是主角，user 可以被前置省略号截断，端口用等宽紧跟，扫读时能竖着对齐。
class AppEndpointText extends StatelessWidget {
  const AppEndpointText({
    super.key,
    required this.host,
    this.user,
    this.port,
    this.maxLines = 1,
  });

  final String host;
  final String? user;
  final int? port;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final mono = appCardMono(context);
    final muted = mono.copyWith(color: colors.onSurfaceVariant);

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (user != null && user!.isNotEmpty)
          Flexible(
            // RTL 技巧：空间不足时省略号出现在**开头**，保住尾部 `@host` 完整可见。
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                '$user',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
          ),
        if (user != null && user!.isNotEmpty) Text('@', style: muted),
        Flexible(
          child: Text(
            host,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: mono.copyWith(color: colors.onSurface),
          ),
        ),
        if (port != null) Text(':$port', style: muted),
      ],
    );
  }
}

/// 元数据条目：标签 + 值。值用等宽表格数字，保证跨卡片竖向对齐。
@immutable
class AppMetaItem {
  const AppMetaItem(this.label, this.value, {this.status});

  final String label;
  final String value;
  final AppCardStatus? status;
}

/// 元数据横条：`窗口数 | 运行时长 | 最后连接`。
/// 分隔用 1px 竖向发丝线，而不是手抄的 `' · '` 字符串。
class AppMetaStrip extends StatelessWidget {
  const AppMetaStrip({
    super.key,
    required this.items,
    this.alignEnd = false,
    this.maxLines = 1,
  });

  final List<AppMetaItem> items;

  /// 卡片右上角对齐时用 true；跟在标题下方时用 false。
  final bool alignEnd;

  /// 默认单行；窄屏或单元格较多时放到 2 行，避免值被省略号吃掉。
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final outline = AppCardOutline.of(context);
    final mono = appCardMono(context);

    if (items.isEmpty) return const SizedBox.shrink();

    final cells = <InlineSpan>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (i > 0) {
        cells.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                height: 10,
                width: 1,
                child: ColoredBox(color: outline.hair),
              ),
            ),
          ),
        );
      }
      // 纯灰阶标度下，warning 用字重、error 用唯一的彩色来跳出灰阶。
      final tone = item.status == null
          ? null
          : AppCardStatusTone.of(context, item.status!);
      final valueColor = tone?.label ?? colors.onSurface;
      final emphasized =
          item.status == AppCardStatus.warning ||
          item.status == AppCardStatus.error;
      cells.add(
        TextSpan(
          children: [
            TextSpan(
              text: '${item.label} ',
              style: context.typography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            TextSpan(
              text: item.value,
              style: mono.copyWith(
                color: valueColor,
                fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return Align(
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      child: Text.rich(
        TextSpan(children: cells),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// 卡片动作区：发丝线 + 右对齐动作。把「漂在空白里的一个按钮」收进结构。
class AppCardActions extends StatelessWidget {
  const AppCardActions({
    super.key,
    required this.children,
    this.leading,
    this.density = AppCardDensity.regular,
  });

  final List<Widget> children;

  /// 左侧可放次要说明或批量计数；没有就留空。
  final Widget? leading;
  final AppCardDensity density;

  @override
  Widget build(BuildContext context) {
    final outline = AppCardOutline.of(context);
    final metrics = AppCardMetrics.resolve(
      context,
      variant: AppCardVariant.group,
      density: density,
    );
    final redesigned = appUiStyleOf(context) == AppUiStyle.redesigned;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: metrics.headerGap),
        if (redesigned)
          // 少线：新体系里动作区靠留白分隔（§15 只留两处线）。留白补上线占的
          // 1px，所以去线不改变卡片高度。
          SizedBox(height: metrics.rowGap + 1)
        else ...[
          Divider(
            height: 1,
            thickness: 1,
            indent: metrics.padding.left,
            endIndent: metrics.padding.left,
            color: outline.structural,
          ),
          SizedBox(height: metrics.rowGap),
        ],
        Row(
          children: [
            if (leading != null) ...[
              leading!,
              const Spacer(),
              const SizedBox(width: AppSpacing.md),
            ] else
              const Spacer(),
            ...children.map(
              (child) => Padding(
                padding: EdgeInsets.only(
                  right: identical(child, children.last) ? 0 : AppSpacing.sm,
                ),
                child: child,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
