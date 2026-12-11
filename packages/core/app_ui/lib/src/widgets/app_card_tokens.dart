import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/responsive.dart';

/// 新一代卡片体系的**规格层**：角色、密度、描边阶梯、圆角与内边距。
///
/// 存在的理由：旧卡片把「设置分组 / 数据面板 / 列表 / 可点条目」压成同一种容器
/// （r=8 + 四边 1px + `all(16)`），且全站 122 个 Border 表达式里出现 25 个不同
/// alpha、16 个不同圆角值。这里把结构收成有限几个刻度，组件只消费刻度，
/// 调用方不再手写数字。
///
/// 本文件只新增，不改变任何既有组件的默认表现。
enum AppCardVariant {
  /// 描边分块：设置分组、表单区。有外框、有 header。
  group,

  /// 无边面板：数据/详情。去掉盒子感，靠 header 下的发丝线分区。
  panel,

  /// 行容器：`Surface + Row + Divider`（AGENTS §7 要求的高密度列表形态）。
  /// 容器不描边，行与行之间用发丝线。
  list,

  /// 可点条目：服务器、设备、会话、任务。带左缘状态轨与按压/悬停态。
  tile,
}

/// 卡片密度：信息密度越高越紧凑。**只影响内边距与行距，不影响字号**。
enum AppCardDensity { compact, regular, comfortable }

/// 描边阶梯：全站只有这三档描边，取代散落的 25 个 alpha。
@immutable
class AppCardOutline {
  const AppCardOutline({
    required this.hair,
    required this.structural,
    required this.emphasis,
  });

  /// 非结构性描边：内嵌元素、次级分隔。
  final Color hair;

  /// 结构性描边：卡片外框、Divider。
  final Color structural;

  /// 强调描边：选中态、焦点态。
  final Color emphasis;

  factory AppCardOutline.of(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppCardOutline(
      hair: colors.outlineVariant.withValues(alpha: 0.55),
      structural: colors.outlineVariant.withValues(alpha: 0.8),
      emphasis: colors.primary.withValues(alpha: 0.45),
    );
  }
}

/// 单个卡片实例解析出的几何规格。所有尺寸都来自 `AppTheme` / `AppSpacing` 刻度。
@immutable
class AppCardMetrics {
  const AppCardMetrics({
    required this.containerRadius,
    required this.innerRadius,
    required this.padding,
    required this.headerGap,
    required this.rowGap,
    required this.minContentHeight,
  });

  /// 外框圆角。容器半径必须落在 `AppTheme` 刻度上。
  final double containerRadius;

  /// 内嵌元素圆角：**同心规则** —— 内 = 外 − 内边距，且不小于 `radiusXs`。
  final double innerRadius;

  final EdgeInsets padding;
  final double headerGap;
  final double rowGap;

  /// 行最小高度：触控端保证 44（AGENTS §12），桌面端允许更紧凑。
  final double minContentHeight;

  static AppCardMetrics resolve(
    BuildContext context, {
    required AppCardVariant variant,
    required AppCardDensity density,
  }) {
    // 触控端保证 44dp 热区（AGENTS §12）；桌面端允许更紧凑的行高。
    final compactTouch = isTouchPlatform(Theme.of(context).platform);
    final (
      double h,
      double v,
      double headerGap,
      double rowGap,
    ) = switch (density) {
      AppCardDensity.compact => (10.0, 8.0, 8.0, 6.0),
      AppCardDensity.regular => (12.0, 10.0, 10.0, 8.0),
      AppCardDensity.comfortable => (16.0, 14.0, 12.0, 12.0),
    };

    // iOS 规则一：**全站一档**容器半径。条目与分组若用不同半径，
    // 卡片之间的空隙看着就不均匀；角色差异交给阴影与留白，不交给半径。
    // 面板/列表不画容器底，但仍报同一档半径（皮肤会用它裁切）。
    final containerRadius = AppTheme.radiusLarge;
    final innerRadius = _minDouble(containerRadius - v, AppTheme.radiusXs);

    return AppCardMetrics(
      containerRadius: containerRadius,
      innerRadius: innerRadius,
      padding: EdgeInsets.symmetric(horizontal: h, vertical: v),
      headerGap: headerGap,
      rowGap: rowGap,
      minContentHeight: switch (density) {
        AppCardDensity.compact => compactTouch ? 44.0 : 36.0,
        AppCardDensity.regular => compactTouch ? 48.0 : 40.0,
        AppCardDensity.comfortable => 56.0,
      },
    );
  }
}

/// 界面体系开关：**旧界面（既有 `AppSectionCard` / 工具栏 / 空状态绘制）↔
/// 新界面体系（`AppCard` 家族与其节奏）**。
///
/// 开关放在主题里而不是逐个改调用点：共享构件在 `build` 内部分支，
/// 于是 MCP 控制台、局域网传输、AI 会话等 25 处调用点一行不改就能整体翻面；
/// 默认 [AppUiStyle.legacy]，未注入扩展时与引入新体系之前完全一致。
enum AppUiStyle { legacy, redesigned }

/// 经 `ThemeData.extensions` 注入的界面体系开关。
@immutable
class AppUiStyleExtension extends ThemeExtension<AppUiStyleExtension> {
  const AppUiStyleExtension(this.style);

  final AppUiStyle style;

  @override
  ThemeExtension<AppUiStyleExtension> copyWith({AppUiStyle? style}) =>
      AppUiStyleExtension(style ?? this.style);

  /// 离散开关，不参与主题过渡动画。
  @override
  ThemeExtension<AppUiStyleExtension> lerp(
    covariant ThemeExtension<AppUiStyleExtension>? other,
    double t,
  ) => t < 0.5 ? this : (other ?? this);

  static AppUiStyle of(BuildContext context) =>
      Theme.of(context).extension<AppUiStyleExtension>()?.style ??
      AppUiStyle.legacy;
}

/// 当前生效的界面体系；未注入扩展时为 [AppUiStyle.legacy]。
AppUiStyle appUiStyleOf(BuildContext context) =>
    AppUiStyleExtension.of(context);

/// 卡片语义状态：**状态靠轨道与色点表达，不靠把整块卡片染色**。
enum AppCardStatus { idle, connecting, connected, warning, error }

/// 状态标度：**纯灰阶，只有错误带色**（黑白灰是本应用的基调）。
///
/// - 明度承载强度：idle 浅 → connecting 中（呼吸）→ connected 深（实心）；
/// - 形状承载「需要注意」：warning 用**空心环**，connected 用实心点；
/// - 只有 error 使用彩色（低饱和的赤），它是唯一必须跳出灰阶的信号。
///
/// 刻意不走 `AppStatusColors.of(context)`，两个原因：
/// 1. `AppTheme._applyColorPalette` 会把 `ExtendedColors.success` 覆写成该配色
///    的 `secondary`（黑白灰下是 `#5F6368` 灰、靛蓝下是靛蓝），同一状态在不同
///    配色下会长得不一样；
/// 2. §10 的饱和绿/蓝与「黑白灰克制」冲突。
/// 标度由 `test/widgets/app_card_test.dart` 锁住：六种配色 + 深浅下，
/// 除 error 外任何状态轨道都不得出现色相。
@immutable
class AppCardStatusTone {
  const AppCardStatusTone({
    required this.dot,
    required this.filled,
    required this.rail,
    required this.label,
    required this.pulse,
  });

  /// 色点填充色；[filled] 为 false 时是环形描边色。
  final Color dot;

  /// 实心点 = 常态；空心环 = 不对劲但不致命（warning）。
  final bool filled;

  /// 左缘状态轨颜色。
  final Color rail;

  /// 状态文字与元数据值的颜色。
  final Color label;

  /// 是否呼吸（仅 connecting）。
  final bool pulse;

  /// 唯一彩色通道：浅色下压暗、深色下提亮，饱和度都低于 §10 的告警色。
  static const Color errorLight = Color(0xFFB0413C);
  static const Color errorDark = Color(0xFFD97A72);

  static AppCardStatusTone of(BuildContext context, AppCardStatus status) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final error = isDark ? errorDark : errorLight;
    return switch (status) {
      AppCardStatus.idle => AppCardStatusTone(
        dot: onSurface.withValues(alpha: 0.30),
        filled: true,
        rail: onSurface.withValues(alpha: 0.22),
        label: onSurface.withValues(alpha: 0.62),
        pulse: false,
      ),
      AppCardStatus.connecting => AppCardStatusTone(
        dot: onSurface.withValues(alpha: 0.55),
        filled: true,
        rail: onSurface.withValues(alpha: 0.40),
        label: onSurface.withValues(alpha: 0.85),
        pulse: true,
      ),
      AppCardStatus.connected => AppCardStatusTone(
        dot: onSurface.withValues(alpha: 0.90),
        filled: true,
        rail: onSurface.withValues(alpha: 0.72),
        label: onSurface.withValues(alpha: 0.90),
        pulse: false,
      ),
      AppCardStatus.warning => AppCardStatusTone(
        dot: onSurface,
        filled: false,
        rail: onSurface.withValues(alpha: 0.72),
        label: onSurface,
        pulse: false,
      ),
      AppCardStatus.error => AppCardStatusTone(
        dot: error,
        filled: true,
        rail: error,
        label: error,
        pulse: false,
      ),
    };
  }

  /// 左缘状态轨宽度：常态 3，选中加粗到 4（用轨道表达选中，不加边框宽度）。
  static double railWidth({required bool selected}) => selected ? 4.0 : 3.0;
}

double _minDouble(double a, double b) => a < b ? a : b;
