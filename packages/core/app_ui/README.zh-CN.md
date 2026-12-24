> 最新更新时间：2026-12-23

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

# app_ui

`app_ui` 是 SSH Mobile 的共享 UI 基础包，负责跨 Feature 复用的 Design System 令牌（Typography、Spacing、Status Colors、Radius）、响应式布局计算和无业务依赖的通用 Developer Tool 工作区 Widget（Surface、Toolbar、Dialog、BottomSheet、EmptyState、Loading）。

## 界面接入

使用 `AppTextSize` 选择字号，通过 `AppDialog.alert` 构建提示内容，由 `AppDialog.present<T>` 展示并返回用户选择。表面角色决定材质，`AppSurfaceGeometry` 表达圆角、底部贴边和面板内边距。

`runConnectionProgress` 为新建窗口持有独立进度路由。调用方提供可取消的 `open` 与 `cancel`，取消按钮和系统返回共用同一回调。仅移除自己的进度框，保留当前页面。

## 边界

- 只依赖 Flutter 与 UI 组件库，不依赖任何 Feature、数据库、SSH、网络或应用服务。
- 通过 `lib/app_ui.dart` 暴露公共 API，调用方不得引用 `lib/src/`。
- `AppDesktopSubmit` 只处理子树内获得焦点的桌面文本输入框。主键盘或数字键盘回车触发调用方的提交动作，Shift 或 Ctrl 加回车可在多行输入框中换行。输入法组词期间保留系统按键处理。
- Feature 专属 Widget、业务模型、页面文案和状态逻辑继续留在所属 Feature。
- `AppPageSurface`、`AppContentSurface`、`AppToolbar`、`AppDialog`、`AppConfirmDialog`, `AppErrorDialog`, `AppBottomSheet`, `AppEmptyState`, `AppLoadingIndicator`, `AppInlineProgress`, `AppSkeletonizer`, `AppCard` 家族（`AppCard` / `AppCardRow` / `AppStatusDot` / `AppEndpointText` / `AppMetaStrip` / `AppCardActions`）、`AppTypography`、`AppSpacing`、`AppStatusColors`、`AppTheme` 和响应式工具在此包统一维护。
- `AppTheme` 的主题组合入口与控件级构建器分文件维护；两者仍属于同一个私有 library，公共主题 API 不变。
- `AppSurfaceStyleExtension` 注入可选皮肤。`AppSurfaceStyle.surface` 按 `AppSurfaceRole` 请求底板，原有页面、卡片、栏和浮层方法保留兼容委托。返回 `null` 时由共享组件绘制默认底板。业务模块不依赖具体皮肤。
- 标签页和独立路由可共用 `AppWorkspaceScaffold`。外层已经绘制同一路由的底板时，内层工作区保持透明。
- 列表式设置和表单使用 `AppScrollScaffold`。将 `bodyBuilder` 提供的顶部间距加到列表内容的 padding，让首行可见且滚动时能经过顶栏下方。固定编辑区和终端保留自身的视口约束。

## New UI Page Checklist（新建 UI 页面规范检查清单）

创建或重构页面时，必须依次遵循以下 Design System 构件与令牌：

1. **`AppPageSurface`**：页面统一使用纯色中性底色作为工作区基底，消除渐变、毛玻璃或装饰性噪点。
2. **`AppToolbar`**：统一使用标准工具栏（40~48dp 高度），操作项必须使用 `AppToolbarAction`（支持移动端 >=44dp 响应式热区与桌面端 32dp 紧凑尺寸）与 `AppToolbarGroup`。
3. **`AppTypography`**：排版文本统一使用 `AppTypography.of(context)` / `context.typography`，禁止在 Feature 内散落硬编码 `fontSize:` 魔法数字。
4. **`AppSpacing`**：内外边距与间隙统一使用 `context.spacing` / `AppSpacing.*` 预设间距（`insetsSm`, `insetsMd`, `vGapSm`, `hGapSm` 等），禁止硬编码 `EdgeInsets.all(13)` 或 `SizedBox(height: 17)`。
5. **`AppEmptyState`**：列表、会话或详情无数据时统一使用 `AppEmptyState`（信息优先、24~28dp 紧凑图标、克制操作）。
6. **`AppLoading`**：数据加载与耗时等待统一使用 `AppLoadingIndicator` / `AppInlineProgress` / `AppSkeletonizer`，禁止在 Feature 中直接使用裸 `CircularProgressIndicator`。
7. **`AppDialog`**：对话框交互统一使用 `AppDialog` / `AppConfirmDialog` / `AppErrorDialog`，禁止在 Feature 中直接使用 Material `showDialog` + `AlertDialog`。
8. **`AppSkeletonizer` 1:1 结构一致性**：编写骨架屏必须与真实数据加载就绪后的 UI 保持 1:1 严格的几何结构、内外边距、圆角与响应式断点对齐，优先通过注入 `_kPlaceholder` 假数据复用真实 Widget 树，杜绝页面加载完成后的任何布局抖动（Layout Shift）。

## 卡片体系（`AppCard`，与旧卡片并行）

`AppSectionCard` 等旧卡片**保持原样**，`AppCard` 是并行新增的一套容器；页面按需迁移，
迁移不得改写旧组件的默认表现（契约测试会锁住旧卡片的 14 号标题与 `Card` 绘制）。

- **角色 `AppCardVariant`**：`group`（描边分块，设置类）/ `panel`（无边面板，靠 header 下发丝线分区）/
  `list`（`AppCard.rows` = Surface + Row + Divider，AGENTS §7 的高密度形态）/ `tile`（可点条目）。
  一个容器不再套所有语义。
- **密度 `AppCardDensity`**：只改内边距与行距（10/8、12/10、16/14 与 6/8/12 行距），
  **字号永远来自 `AppTypography`**：容器标题 `sectionTitle`(15)、条目标题 `body`·w600(14)、
  元信息 `metadata`(12)、技术串 `codeSmall`(11) 等宽。
- **描边只有三档**（`AppCardOutline`）：`hair`（`outlineVariant@0.55`，内嵌元素与行分隔）、
  `structural`（`outlineVariant@0.8`，Divider）、`emphasis`（`primary@0.45`，选中）。
  宽度恒为 1，选中与状态**不靠加边框宽度**。新界面体系里**容器默认不描边**：
  层次靠内容面底色（`surface` vs 页面底）与一层紧阴影（blur 12、ink ≤ 6%），
  只有选中态才出现一条强调线（AGENTS §15「少线」）。
- **半径参考 iOS，全站一档 + 同心 + 连续曲率**（AGENTS §9）：tile / group / panel / list
  一律 `radiusLarge`(12)，内嵌元素 = 容器 − 内边距；容器形状是
  `AppContinuousBorder`（超椭圆 n=5 近似 iOS continuous corners），不是 `BorderRadius`。
  两档半径会让卡片间空隙看着不均匀，因此禁止在卡片体系内混用形状。
- **状态用轨道与色点，且保持黑白灰**（`AppCardStatus` + `AppCardStatusTone`）：
  tile 左缘 3px 状态轨（选中 4px）+ `AppStatusDot`。强度只走**明度**
  （idle 浅 → connecting 中并呼吸 → connected 深），warning 用**空心环**而不是彩色，
  **只有 `error` 允许出现色相**（低饱和赤）。状态通道只能等于主题墨色加透明度，
  不跟随配色强调色——这是 AGENTS §10.1 记录的对 §10 的有意例外。选中另有 `primary@0.10` 淡底。
- **端点与元数据**：`AppEndpointText` 分字段渲染 `user / host : port`（等宽 + 表格数字，
  user 空间不足时前置省略号保住 `@host`）；`AppMetaStrip` 用 1px 竖发丝线分隔，
  取代全站手抄的 `' · '` 字符串与 7 份状态胶囊配方；`AppCardActions` = 发丝线 + 右对齐动作区。
- **热区**：可点时整块卡片是热区并有墨渍与 hover 态（旧卡片只有 header 可点）；
  hover 只改颜色不改几何。静态卡片不产生墨渍也不声明 button 语义。
- **皮肤接缝**：容器底板仍经 `AppSurfaceStyle.cardSurface` 接管，皮肤开启时布局、
  尺寸、热区、语义完全不变（契约测试断言皮肤前后卡片外部尺寸逐像素一致）。
- **新旧界面切换**：`AppUiStyle` / `AppUiStyleExtension` / `appUiStyleOf(context)` 经
  `ThemeData.extensions` 下发，`AppSectionCard` 在 `build` 内部分支到新 `AppCard`，
  因此 Feature 的 25 处调用点一行不改即可整体翻面；默认 `legacy`，未注入扩展时
  渲染与引入新体系之前完全一致（契约测试锁定）。入口：设置 → 外观 → **界面体系**。
- **`AppUiComponentTheme`**：给「没走 `AppCard` 的存量 Material 组件」用的组件主题
  （`cardTheme` / `dividerTheme` / `appBarTheme` / `chipTheme`）。App 壳只在
  `redesigned` 时注入，一处生效全站：
  裸 `Card` 也拿到全站一档连续曲率、不描边、不吃 M3 的 primary 表面染色，
  深色显式抬到 `surfaceContainerHighest`；顶栏按 iOS 读法居中标题并用 `pageTitle`
  字号（其余属性继承）；chip 去描边后靠 `onSurface` 半透明底撑可见性，并给
  `showCheckmark: false` 关掉 Material 3 盖在 `avatar` 上的选中圆盘与对勾——本应用的
  chip 头像只是 15~16px 的装饰图标，那层遮罩比图标大一圈、对勾直接压在图标上，而选中
  本来就只走明度。`legacy` 不注入（Material 默认表现逐像素不变），
  既有组件主题（`radiusMedium` + 1px 描边、居左 16px 标题、描边 chip）原样保留。
- 实机对照页：设置 → 外观 → **新卡片体系预览**（`apps/ssh_mobile_full/lib/widgets/card_gallery_screen.dart`），
  页内全部为 `*.demo.invalid` 假数据。

## 生命周期

本包只创建 Flutter Widget 自己拥有的 Controller/AnimationController，并在对应 State 的 `dispose` 中释放；不持有 App Scope 或后台资源。

## Package contract

- 职责：提供共享主题、Design System 令牌、响应式指标和无业务状态的公共 Workspace Widget。
- 不负责：Feature 页面、业务模型、数据库、SSH、网络或 App Service。
- Public API：`package:app_ui/app_ui.dart`；外部不得引用 `lib/src/`。
- 依赖：Flutter、`material_ui`、`cupertino_ui`、`animations` 和 `shadcn_ui`。
- 数据库：不拥有数据库。
- 生命周期与资源 Owner：Widget State 拥有自身 Controller/AnimationController，
  并在 `dispose()` 中释放；Package 不持有后台资源。
- 测试命令：`flutter analyze --no-pub`、`flutter test --no-pub`。
