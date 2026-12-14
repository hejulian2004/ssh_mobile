最新更新时间：2026-12-12

# app_ui 维护约束

- 共享 UI 只从 `lib/app_ui.dart` 暴露；不引入 Feature、SSH、网络、数据库或
  App Service，业务数据由调用方转成 Widget 参数。新 Widget 说明职责，并在
  State `dispose` 释放 Animation/Scroll 等 Controller。
- 主题组合入口与控件构建器可分文件，但不得为行数阈值机械拆分连贯样式。
- Contract：允许共享主题、响应式指标、无业务 Widget、测试和文档；不拥有
  数据库或后台资源。Public API、调用方和视觉测试同步变更。

## 界面文案与视觉值

- 通用视觉值从 `app_ui` 的公开入口或当前主题获取，按语义选择颜色、字号、间距和圆角。终端调色板、图表数据系列和视频背景由各自的呈现层维护。
- 界面文案由控件所在的 App 或 Feature 文案入口提供。标题、提示、错误回退、同意与拒绝操作、语义标签均是界面文案。动态文案由带类型参数的方法生成完整句子。
- `dart run tool/check_ui_consistency.dart --report-only` 报告常见硬编码和共享控件使用问题，`--strict` 在发现问题时返回失败。保留特殊视觉值时，注明其呈现用途。
- CI 使用 `--strict-values` 阻止新增未经说明的颜色和文案字面量。确需保留协议名、设备值或固定调色板时，记录具体用途。其余共享组件和布局规则通过 `--check-baseline` 管理遗留数量。

## Design System 设计规范与约束

### 1. Component Priority & Agent Workflow
- 组件选型优先级：
  ```text
  app_ui component
        >
  Material widget
        >
  custom widget
  ```
- Agent 开发默认路径：
  ```text
  Feature UI
       ↓
  app_ui components
       ↓
  Design Tokens (Typography / Spacing / StatusColors)
  ```
  严禁 Feature 绕过 `app_ui` 直接自行拼装裸 Material Widget 或自定义私有视觉体系。

### 2. Visual Language & Workspace Standard
- 整体 UI 风格标准：
  - `professional`（专业严谨）
  - `quiet`（克制沉静）
  - `dense`（高信息密度）
  - `technical`（工程技术质感）
  - `content-first`（内容与数据优先）
- 严禁（Forbidden）：
  - `gradient`（禁止无意义的背景与控件装饰渐变）
  - `glass effect`（默认皮肤禁止毛玻璃、拟物化模糊或浮夸滤镜。唯一例外是用户在
    设置里显式开启的液态玻璃皮肤：实现只能位于独立包 `app_ui_liquid_glass`，
    通过本包的 `AppSurfaceStyle` 接缝接入，不得进入本包默认渲染路径）
  - `excessive shadow`（禁止弥散性大阴影与发光效果）
  - `huge radius`（禁止 18px / 26px / 28px 等非规范大圆角）
  - `floating card stack`（禁止无意义的多层卡片嵌套与浮岛堆叠）

### 3. Toolbar Policy
- 严禁（Forbidden）：
  - 禁止在 `AppToolbar` 中直接塞入 `IconButton`、`TextButton`、`Container` 等未经封装的组件作为操作按钮。
- 必须遵循（Required）：
  - 必须使用 `AppToolbarAction` 或 `AppToolbarGroup` / `AppToolbarActions` 进行标准化封装。
  - `AppToolbarAction` 具备响应式 Touch Target（移动触控端自动保障 >=44dp 触控热区，桌面端保持 32dp 紧凑尺寸），可使用 `.compact` / `.touch` 显式声明变体。

### 4. Typography Policy
- 严禁（Forbidden）：
  - 严禁在 Feature 内部直接定义 `TextStyle(fontSize: ...)` 魔法字号，导致风格漂移。
- 必须遵循（Required）：
  - 统一使用 `AppTypography` / `context.typography` 令牌：
    - `pageTitle`（fontSize: 20, weight: w600）
    - `sectionTitle`（fontSize: 15, weight: w600）
    - `body`（fontSize: 14, weight: w400）
    - `bodyMedium`（fontSize: 13, weight: w500）
    - `metadata`（fontSize: 12, weight: w400）
    - `caption`（fontSize: 11, weight: w400）
    - `code`（fontSize: 13, monospace）
    - `codeSmall`（fontSize: 11, monospace）
    - `button`（fontSize: 13, weight: w500）

### 5. Spacing Policy
- 严禁（Forbidden）：
  - 严禁在 Feature 内硬编码随机间距数字（如 `EdgeInsets.all(13)`、`SizedBox(height: 17)`、padding 7 等）。
- 必须遵循（Required）：
  - 必须使用统一 `AppSpacing` / `context.spacing` 令牌与预设间距：
    - `xs = 4.0`
    - `sm = 8.0`
    - `md = 12.0`
    - `lg = 16.0`
    - `xl = 24.0`
    - `xxl = 32.0`
    - 预设 `AppSpacing.insetsSm`, `insetsMd`, `insetsLg`, `vGapSm`, `hGapSm` 等。

### 6. Component Policy
- Feature 页面严禁直接自定义创建非受控的浮岛 Card、私有 Dialog、私有 Loading 或私有 EmptyState 插画。
- 必须统一采用 `app_ui` 标准组件体系：
  - **Surface**: `AppPageSurface`（页面主容器）、`AppContentSurface`（内容承载容器）、`AppSurface`。
  - **Card**: `AppCard`（`group` / `panel` / `list` / `tile` 四角色 + `AppCardDensity`
    三档密度）、`AppCardRow`、`AppStatusDot`、`AppEndpointText`、`AppMetaStrip`、
    `AppCardActions`。**与 `AppSectionCard` 等旧卡片并行**：新页面优先用 `AppCard`，
    但严禁为了统一去改写旧卡片的默认绘制、字号或间距；旧件的表现由契约测试锁定。
    描边只允许 `AppCardOutline` 三档，状态只允许 `AppCardStatus` + `AppCardStatusTone`
    （取色规则见 §10.1），禁止再手写第 8 种状态胶囊配方。
  - **Toolbar**: `AppToolbar`（40~48dp 标准高）、`AppToolbarAction`（16~18dp 紧凑操作）、`AppToolbarGroup`（分组与分割线）。
  - **EmptyState**: `AppEmptyState`（信息优先、24~28dp 紧凑小图标、无巨型按钮或插画）。
  - **Loading**: `AppLoadingIndicator`（克制微型加载器）、`AppInlineProgress`（行内紧凑进度条）、`AppSkeletonizer` / `AppSkeletonRow`（骨架屏）。
  - **Dialog & BottomSheet**: `AppDialog`（标准对话框容器）、`AppConfirmDialog`（操作确认）、`AppErrorDialog`（错误反馈）、`AppBottomSheet`（移动端标准半屏弹窗）。

### 7. Surface & Hierarchy Policy
- 统一页面层级结构：
  ```text
  Page Surface
   ├─ Header / Toolbar
   └─ Content Surface
         ├─ Row
         ├─ Divider
         └─ Row
  ```
- 禁止 `Card -> Card -> Container -> Card` 的无节制嵌套。
- 高密度 Developer Tool 列表优先采用 `Surface + Row + Divider` 结构，仅在网格视图（Grid）下使用平铺卡片。

### 8. Toolbar & Navigation Specification
- 类似 VS Code / JetBrains：高度统一（40~48dp）、小尺寸图标（16~18dp）、清晰分组、少量文字按钮。
- 移动端 Bottom Navigation 保持扁平无浮岛胶囊，无巨大圆角；桌面端 NavigationRail 紧贴工具栏风格，无浮动卡片与弥散阴影。

### 9. Radius Token Scale
- 严格遵循统一的 Developer Scale 令牌：
  - `radiusXs = 4.0` (微状态点、行内微标签)
  - `radiusSmall = 6.0` (按钮、输入框、Tab 药丸、高亮选中态)
  - `radiusMedium = 8.0` (面板、控制区、标准卡片、对话框)
  - `radiusLarge = 12.0` (抽屉 BottomSheet、大容器、**新界面体系的全部容器**)
  - `radiusDialog = 16.0` (大号对话框)
  - `radiusPill = 999.0` (状态 Tag/Badge)
- **新界面体系的半径规则（参考 iOS，由契约测试锁定）**：
  - **全站一档**：`AppCard` 的 tile / group / panel / list 一律用 `radiusLarge`。
    两档半径会让卡片之间的空隙看着不均匀；角色差异交给阴影与留白，不交给半径。
  - **同心圆角**：内嵌元素半径 = 容器半径 − 内边距（`AppCardMetrics.innerRadius`），
    下限 `radiusXs`；嵌套处的间隔因此看起来与内边距一致。
  - **连续曲率**：容器用 `AppContinuousBorder`（超椭圆 n=5 近似 iOS continuous
    corners），不再用 `BorderRadius.circular`；同半径下更饱满，直边与弧相接处
    没有曲率突变。禁止在卡片体系内混用普通圆角形状。

### 10. Status Color Token
- 统一语义色彩契约（`AppStatusColors`）：
  - Success -> green (`0xFF10B981` / `0xFF34D399`)
  - Warning -> amber (`0xFFF59E0B` / `0xFFFBBF24`)
  - Error -> red (`0xFFEF4444` / `0xFFF87171`)
  - Info -> blue (`0xFF3B82F6` / `0xFF60A5FA`)
  - Neutral -> gray (`0xFF6B7280` / `0xFF9CA3AF`)
- 严禁各 Feature 自由硬编码私有状态颜色。

### 10.1 卡片状态标度（黑白灰基调下的有意例外）
- `AppCardStatusTone` 是 `AppCard` 家族唯一的状态取色入口：
  - 强度走**明度**：idle 浅 → connecting 中（并呼吸）→ connected 深；
  - 「不对劲但不致命」走**形状**：warning = 空心环，connected = 实心点；
  - **只有 `error` 允许出现色相**（低饱和赤 `errorLight` / `errorDark`），
    它是唯一必须跳出灰阶的信号；warning 在文本里靠字重（w600）跳出。
- 这是 §10 的有意例外：本应用基调是黑白灰，饱和绿/蓝会让「已连接」这类
  **常态**状态抢注意力。§10 的饱和语义色仍适用于终端输出、监控曲线、
  日志级别等数据可视化场景。
- 硬约束（契约测试锁定）：非 error 状态的轨道、色点、文字**只能等于主题
  墨色加透明度**，不得混入配色强调色；`ExtendedColors.success` 会被
  `_applyColorPalette` 覆写成配色 `secondary`，因此卡片体系不走 `AppStatusColors.of`。

### 11. Animation Convergence
- 动效极简克制：快速（100~150ms）、平稳、低干扰。
- 禁止：页面 slide/bounce、Card stagger、无意义的晃动与过度渐变。
- 保留：基本的 hover 反馈、selection 切换与 loading 微光。

### 12. Adaptive Architecture & Touch Targets
- **WindowSizeClass** 负责视口尺寸自适应（Row/Column、Master/Detail、Sidebar/Toolbar 展开程度）。
- **Platform / Input Capability** 负责交互能力（鼠标 Hover、右键菜单、键盘快捷键、触控手势）。
- 移动端 touch target 严格满足 >= 44~48 logical px。

### 13. Skeleton Architecture & Parity Policy（光流骨架屏与真实 UI 1:1 一致性约束）
- **1:1 几何重心与容器层级对齐 (1:1 Layout & Geometry Parity)**：
  - 骨架屏必须与真实数据加载就绪后的 UI 保持 1:1 严格的几何结构、内外边距（Padding/Margin）、圆角（BorderRadius）、分割线（Divider）与层级对齐。
  - 严禁在骨架屏中引入真实 UI 不存在的装饰（如虚假的 `Divider`、不存在的浮岛容器、不匹配的头像组件等），严禁骨架消失进入真实 UI 时产生任何由于尺寸/位置差异引起的布局跳变（Layout Shift）。
- **优先同源复用模式 (Prefer Component Reuse with Dummy Data)**：
  - 当列表/卡片/视图支持数据绑定时，优先通过传入 `_kPlaceholder` 假数据调用真实界面的构建函数或 Widget（如 `_buildConnectionList`、`_SftpEntryTile`、`_TraceDebugBody`），直接由 `AppSkeletonizer(enabled: true, ...)` 将其转为微光，从根源上杜绝结构偏差。
- **响应式与断点一致性 (Responsive Breakpoint Parity)**：
  - 骨架屏必须与真实 UI 采用相同的 `LayoutBuilder` / `WindowSizeClass` 响应式断点（如宽屏桌面端双列并排、移动端纵向堆叠），严禁骨架屏在宽屏下退化为固定单列。
- **组件与操作区占位对齐 (Component & Action Parity)**：
  - **顶栏（Header / Toolbar）**：左侧导航按钮、中间标题与上下文统计、右侧操作按钮的数量与位置必须严格一致。
  - **底栏（Composer / Action Bar）**：必须包裹与真实 UI 相同的 `SafeArea(top: false)`、边框与操作按钮（如工具箱加号、发送按钮），严禁图标类型与交互语义漂移。
  - **气泡与列表卡片**：必须遵循与真实 UI 相同的非对称圆角、时间戳外置/内置规则与间距规范。

### 14. Surface Style Seam（皮肤接缝）
- `AppSurfaceStyle`（`lib/src/theme/app_surface_style.dart`）是本包唯一的表面绘制
  接缝，提供 `pageSurface` / `cardSurface` / `barSurface` / `overlaySurface` /
  `appBarBackground` / `floatingActionSurface` / `composerSurface` / `drawerSurface`
  八个钩子，全部默认返回 `null`。
- 组件契约：`AppPageSurface`、`AppSectionCard`、`AppCard`、`AppEmptyState`（contained）、
  `AppToolbar`、`AppDialog`、`AppBottomSheet`、`AppPageAppBar`、`AppFloatingActionButton`、
  `AppComposerContainer`、`AppDrawerContainer` 先查
  `appSurfaceStyleOf(context)`，返回 `null` 时必须按本包默认方式绘制，且
  **不新增任何布局、尺寸、触控热区或语义差异**。
- 皮肤经 `AppSurfaceStyleExtension`（`ThemeData.extensions`）注入；本包只读取，
  永不知道任何具体皮肤实现，也绝不依赖 `app_ui_liquid_glass`。
- 新增接缝须同时更新契约测试
  `test/theme/app_surface_style_test.dart`（含「返回 null 时回落默认绘制」）。
- `AppTheme._applyColorPalette` 会整体替换 `ThemeData.extensions`：任何皮肤扩展
  必须在 `AppTheme.*ThemeFor(palette:)` **之后**应用，否则会被静默丢弃。

### 15. UI System Switch（新旧界面切换，默认旧）
- `AppUiStyle` / `AppUiStyleExtension` / `appUiStyleOf(context)`（`app_card_tokens.dart`）
  是**界面体系开关**：`legacy` 保持既有绘制，`redesigned` 走新体系。开关经
  `ThemeData.extensions` 下发，**共享构件在 `build` 内部分支**，因此
  `AppSectionCard` 的 25 处 Feature 调用点一行不改就能整体翻面。
- 默认值是 [AppUiStyle.legacy]：未注入扩展时渲染必须与引入新体系之前完全一致，
  该不变量由契约测试锁定（`test/widgets/app_card_test.dart`）。
- 与 §14 的皮肤扩展一样，必须在 `AppTheme.*ThemeFor(palette:)` **之后**应用。
- 新体系在 `redesigned` 下的画法（「少线」）：
  - **容器不描边**：层次靠内容面底色（`surface` vs 页面底）与**一层**紧阴影
    （blur 12、ink ≤ 6%）；弥散大阴影仍受 §2 禁止。
  - **线条只保留两处**：面板 header 下的发丝线、高密度数据表的行分隔；
    其余分隔一律交给留白。
  - **idle 不画状态轨**：轨道只标记真正的事件态。
  - 只有「选中」这种语义状态才允许出现一条强调线。
- **阴影必须画在表面之外**（真机像素验证过的坑）：只带 `boxShadow` 的
  `BoxDecoration` 会让 `drawShadow` 用阴影色把形状**内部**也填一遍，压在已绘制的
  `Material` 底色上等于盖一层半透明黑（深色下容器反而更暗、浅色下发灰）。
  写法只能是「外层 DecoratedBox 画阴影 → 内层 Material/Container 画不透明底色」，
  或同一个 `ShapeDecoration` 同时给 `color` + `shadows`。
- **深色必须抬底色**：OLED 纯黑下阴影画不出层次，容器底色必须显式高于页面底
  （`AppCard` 用 `surfaceContainerHighest`，标度：页面 < 底栏 < 卡片面）；
  契约测试断言面与页面底的 WCAG 相对亮度差 > 0.004。
- **去线必须换成明度差，并逐底色验证**：`AppUiComponentTheme.chipTheme` 去掉 chip 的
  1px 描边后，未选中态只能靠底色撑出来。底色**不得**用某个 `surface*` 常量——组件
  既可能坐在页面底上，也可能坐在内容面或更深的容器上，常量总会撞上同色的一面
  （契约测试逐面扫过就会抓到）；用 `onSurface` 加透明度叠加，任意底上必然产生明度差
  （浅色更暗、深色更亮），选中 0.16 强过未选中 0.08。chip 不属容器体系，半径仍
  `radiusSmall`，其余属性继承既有主题。
- **选中不许在头像上盖章**：Material 3 给「选中且有 `avatar`」的 chip 按 avatar 的
  布局盒画一层圆形选中遮罩，再压一个对勾（`chip.dart` 的 `_paintSelectionOverlay`）。
  本应用的 chip 头像全是 15~16px 的装饰图标（设置页视觉风格 / 界面体系 / 应用配色、
  AI 轨迹筛选、MCP 控制台），遮罩比图标大一整圈、对勾直接压在图标上，选中态看着像
  图标上糊了一团。`AppUiComponentTheme.chipTheme` 因此给 `showCheckmark: false`：
  选中只走明度（上一条），圆盘与对勾都是多余装饰。连带效果是 `FilterChip` 也失去
  M3 对勾，选中仍由 0.16 / 0.08 的底色差读出。`legacy` 不注入，Material 默认表现
  逐像素不变；已显式传 `showCheckmark: false` 的调用点行为不变。
  由 `test/theme/app_ui_component_theme_test.dart` 与
  `apps/ssh_mobile_full/test/app/app_ui_style_theme_test.dart` 锁定。
- **分段控件（`SegmentedButton`）**：既有主题给每段各描一条边，相邻描边叠起来就是
  「段间分隔线」——这是线条杂乱的典型来源。`AppUiComponentTheme.segmentedButtonTheme`
  把 `side` 置 `none`，整条控件改由墨色叠加读出：未选中 `onSurface@0.06`（相邻段拼成
  浅色轨道）、选中 `0.16`；选中文字**不得**沿用 `primary`（黑白灰基调），改近中性墨色。
  尺寸 / 内边距 / 形状一律从既有主题继承，免得触控热区被顺手动掉。
- **`AppToolbar` 的两态**：旧 = 既有绘制（1px 底线）；新 = 默认**不画**底线（调用方
  显式传 `borderColor` 时仍尊重意图）、深色抬到 `surfaceContainerHighest`、层次交给
  **画在表面之外**的一层紧阴影（外层 `DecoratedBox` 阴影 + 内层 `Container` 底色），
  栏高不变。皮肤仍优先：`appSurfaceStyleOf(context)?.barSurface` 返回非空时直接返回
  皮肤绘制。由 `test/widgets/app_toolbar_test.dart` 锁定。
  **结案决定（2026-11-28，用户确认）**：既有裸 `AppBar` **不迁移**到 `AppToolbar`；
  存量 32 处工具栏的新体系表现由 App 壳注入的 `AppUiComponentTheme.appBarTheme`
  （标题居中 + `AppTypography.pageTitle`）主题级完成，调用点零改动。`AppToolbar`
  因此只作为**新页面**的标准工具栏与本包的共享件契约存在，「生产调用点为 0」不是缺陷。
- **卡片内动作区**：`AppCardActions` 的 `Divider` 属旧绘制；新体系用等量留白（补上线占
  的 1px），所以去线不改变卡片高度——契约测试断言两态卡高 `closeTo(..., 0.01)`。
- **骨架微光（`AppSkeletonizer`）**：它没有自己的容器，分层完全由**它盖住的那一面**决定，
  所以两态差在取色配方上。旧 = `primary` 染色叠加 `surfaceContainerHighest`，光带底取
  `surface`（深色）——两处都是 §15 禁止的写法（色相漏进黑白灰；常量会撞上同色的一面，
  深色下新体系的卡片面正是 `surfaceContainerHighest`，骨头直接隐身）。新 = **只调墨量**：
  `onSurface` 半透明叠加，骨头深、光带浅，盖在页面底 / 内容面 / 抬高的卡片面上都必然
  产生明度差，且近中性无色相。由 `test/widgets/app_skeletonizer_test.dart` 锁定（旧配方
  逐字节不变，新配方 `alpha < 1`、`highlight.a < base.a`、通道极差 < 0.12，浅色与深色各扫一遍）。
  读配方只能经 `ShimmerEffect.colors`（具体子类是私有的，配方为 `[base, highlight, base]`）。
- **成排的小控件（键帽、工具条按钮）**：每个控件各描一条边，是「线条太杂」的另一大来源
  （终端底栏一排键帽即为一例）。`redesigned` 下 `ButtonStyle.side` 一律给 `null`，
  底色仍须**显式给出**（`styleFrom(backgroundColor:)`，靠明度读出 idle / 功能 / 激活），
  半径与内边距**不动**，免得顺手动掉触控热区。契约测试的可锁不变量是「**声明了底色
  ⇒ 旧态必须声明描边**」＋两态同尺寸（`terminal_keyboard_ui_style_switch_test.dart`）；
  别用「所有 `FilledButton` 都有描边」这种断言——同一底栏里本来就有既无底色也无描边的按钮。
- **内容面里放滚动列表**：不要用 `AppCard`——它把子件放进 `Column`，`ListView`
  会拿到无界的纵向空间（`viewport was given an unlimited amount of vertical space`）。
  用外层 `DecoratedBox`（只画阴影）→ 内层 `Material(color:, shape: AppContinuousBorder,
  clipBehavior: Clip.antiAlias)` 承载列表；骨架屏必须走同一个承载面（§13）。
- **存量裸 `Card` / 自绘容器**（迁移路径，36 处 `Card(` 在 Feature 包、1 处在 App）：
  首选 **`AppUiComponentTheme`**（`src/theme/app_ui_component_theme.dart`）——App 壳在
  `redesigned` 时把它注入 `ThemeData.cardTheme` / `dividerTheme`，一处生效全站，
  调用点零改动；`legacy` 不注入，`app_ui` 既有 Card 主题（`radiusMedium` + 1px 描边）
  原样保留，由 `apps/ssh_mobile_full/test/app/app_ui_style_theme_test.dart` 锁住。
  个别需要覆盖组件默认值时，才在调用点按 `appUiStyleOf(context)` 分支，新体系传
  `shape: AppContinuousBorder(radius: radiusLarge)` + `color:`（浅色 `surface`，深色
  `surfaceContainerHighest`）+ `surfaceTintColor: Colors.transparent`（M3 的 elevation
  会用 primary 染色，黑白灰基调下必须关掉），旧分支**全部传 null** 让默认绘制不变。

## 验证（代码变更）

`flutter analyze --no-pub`、`flutter test --no-pub` 及受影响的 Full App 回归；
local aggregate CI 仅按用户明确要求运行。
