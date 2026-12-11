import 'package:material_ui/material_ui.dart';

import '../widgets/app_card_shape.dart';
import 'app_theme.dart';
import 'app_typography.dart';

/// 新界面体系的 Material 组件主题。
///
/// 服务对象是**没有走 `AppCard` 的存量 Material 组件**：全仓还有大量裸 `Card(`，
/// 逐处改写调用点既慢又容易漂；这里给出一份与卡片体系同规范的组件主题，由 App 壳
/// 在 [AppUiStyle.redesigned] 时叠加到 `ThemeData`。`legacy` 下不注入任何组件主题，
/// Material 保持自己的默认绘制，因此旧界面渲染逐像素不变。
abstract final class AppUiComponentTheme {
  /// 卡片面：全站一档连续曲率半径、不描边、不吃 M3 的 primary 表面染色。
  ///
  /// 深色必须显式抬一层底色：Material 默认取 `surfaceContainerLow`，在 OLED 纯黑下
  /// 与页面底同为黑色，「靠底色差分层」会直接失效（真机像素验证过）。
  static CardThemeData cardTheme(ColorScheme colors) {
    final dark = colors.brightness == Brightness.dark;
    return CardThemeData(
      color: dark ? colors.surfaceContainerHighest : colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const AppContinuousBorder(radius: AppTheme.radiusLarge),
    );
  }

  /// 剩余的线只保留发丝一档，且比 Material 默认更轻（AGENTS §15「少线」）。
  static DividerThemeData dividerTheme(ColorScheme colors) => DividerThemeData(
    color: colors.outlineVariant.withValues(alpha: 0.55),
    thickness: 1,
  );

  /// 顶栏：iOS 读法——标题**居中**且用 `pageTitle` 字号。
  ///
  /// 本包既有顶栏主题已经把 elevation / scrolledUnderElevation / 阴影 /
  /// primary 染色全部压成 0 或 transparent（顶栏本来就不画线），所以这里**只**改
  /// 对齐与标题字号，其余属性一律继承：状态栏 `systemOverlayStyle`、图标主题等
  /// 一旦在这里重写，就会静默改掉系统栏图标的明暗。
  static AppBarThemeData appBarTheme(ThemeData base) =>
      base.appBarTheme.copyWith(
        centerTitle: true,
        titleTextStyle: AppTypography.fromTheme(base).pageTitle,
      );

  /// 药丸/筛选片：不描边，可见性完全交给**底色与明度差**（§10.1 的强度标度）。
  ///
  /// 旧 chip 靠 1px 描边把「未选中」从白底上撑出来；直接去掉描边会让它们隐形，
  /// 所以未选中必须换成一层底色，选中再强一档。底色用**墨色半透明**而不是某个
  /// `surface*` 常量：chip 既可能坐在页面底上，也可能坐在内容面或更深的容器上，
  /// 常量总会撞上同色的一面（契约测试逐面扫过），叠加墨色则在任意底上必然产生
  /// 明度差——浅色更暗、深色更亮，选中 0.16 强过未选中 0.08。
  /// 半径不属于容器体系，保持 `radiusSmall`；其余继承既有主题。
  ///
  /// `showCheckmark: false` 关掉的是 Material 3 自己那层**选中遮罩**：chip 选中且
  /// 带 `avatar` 时，`chip.dart` 的 `_paintSelectionOverlay` 会按 avatar 的布局盒
  /// 画一个圆形遮罩，再压一个对勾。本应用的 chip 头像全是 15~16px 的装饰图标
  /// （设置页视觉风格 / 界面体系 / 应用配色、AI 轨迹筛选、MCP 控制台），遮罩比
  /// 图标大一整圈、对勾直接压在图标上，选中态就糊成了一团。新体系的选中本来就
  /// 只走明度（§15），这层装饰既多余又和图标抢位置；已显式传
  /// `showCheckmark: false` 的调用点（AI 轨迹、服务器表单）行为不变。
  static ChipThemeData chipTheme(ThemeData base) {
    final colors = base.colorScheme;
    return base.chipTheme.copyWith(
      side: BorderSide.none,
      backgroundColor: colors.onSurface.withValues(alpha: 0.08),
      selectedColor: colors.onSurface.withValues(alpha: 0.16),
      showCheckmark: false,
    );
  }

  /// 分段控件（`SegmentedButton`）：不描边、段间无分隔线，选中只走**明度**。
  ///
  /// 每段各描一条边，相邻描边叠起来就是段间分隔线，这是「线条太多」的典型来源。
  /// 去掉之后整条控件必须仍然读得出「一组可选」：未选中铺 `onSurface@0.06`
  /// （相邻段拼成一条浅色轨道），选中铺 `onSurface@0.16`（同一支度的强一档）。
  /// 文字也不许带出色相 —— 既有主题在选中段用 `primary`，黑白灰基调下换成墨色。
  /// 尺寸、内边距、形状等一律继承既有主题，免得触控热区被顺手动掉。
  static SegmentedButtonThemeData segmentedButtonTheme(ThemeData base) {
    final colors = base.colorScheme;
    final legacy = base.segmentedButtonTheme.style ?? const ButtonStyle();
    return SegmentedButtonThemeData(
      style: legacy.copyWith(
        side: const WidgetStatePropertyAll<BorderSide?>(BorderSide.none),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.onSurface.withValues(alpha: 0.16)
              : colors.onSurface.withValues(alpha: 0.06),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.onSurface
              : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
