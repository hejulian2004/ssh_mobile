最新更新时间：2026-12-11

# app_ui_liquid_glass

液态玻璃（Liquid Glass）opt-in 视觉皮肤。为 `app_ui` 的共享容器提供一套通透、
带高光与柔和模糊的玻璃外观，并把它作为**可切换的皮肤**注入既有主题。

## 职责

- 把 `app_ui` 已构建好的主题「玻璃化」：只替换表面层（页面底、卡片、栏、浮层），
  保留 app_ui 的排版、密度、控件构建器与 `ExtendedColors` 等 Token。
- 实现 `app_ui` 的 `AppSurfaceStyle` 接缝，使 `AppPageSurface`、`AppSectionCard`、
  `AppToolbar`、`AppDialog`、`AppBottomSheet` 在玻璃模式下交出底板绘制权。
- 提供玻璃外壳控件（浮岛底栏 + 液态选中药丸）、共享极光壁纸层与渲染画像。

本包**不**拥有业务数据、数据库、后台资源、网络或平台通道，也不改变任何交互结构。
标准模式（皮肤未激活）下所有接缝返回 `null`，`app_ui` 完全按默认方式渲染。

## 公共 API

| API | 说明 |
| --- | --- |
| `LiquidGlassTheme.light/dark` | 由 `AppTheme.*ThemeFor(palette:)` 生成玻璃主题 |
| `LiquidGlassTheme.isActive/maybeOf/rawOf/profile` | 解析当前子树是否启用与生效 Token |
| `LiquidGlassBackdrop` | `MaterialApp.builder` 最内层安装：极光壁纸 + 共享 `BackdropGroup` |
| `LiquidGlassScope` | 局部启用/停用皮肤（平台视图、相机、原生视频纹理须停用） |
| `LiquidGlassPanel` | 玻璃底板容器（着色 / 可选共享模糊 / 镜面层 / 外阴影） |
| `LiquidGlassNavBar`、`LiquidGlassTabPill` | 浮岛底栏与选中胶囊（默认包图标+文字） |
| `LiquidGlassSpec`、`LiquidGlassIntensity`、`LiquidGlassProfile` | Token、浓度档位与渲染画像 |
| `LiquidGlassFilters`、`LiquidGlassSpecularPainter` | 模糊滤镜缓存与镜面绘制器 |
| `LiquidGlassShaders` | 边缘折射 shader 的加载、缓存与降级（仅 Impeller） |

## 边缘折射（可选，Impeller）

`shaders/liquid_glass.frag` 通过 `ImageFilter.shader` 拿到 backdrop 纹理，把圆角
面板当成一块有厚度的透镜：整体轻微放大、边缘按带宽弯折并带色散，同时把采到的
颜色**提纯**（浅色再向下压一点亮度）—— 通透感来自弯折 + 提纯两者，只做前者会
退化成「糊一层」。带宽与位移按面板自身短边取值（`LayoutBuilder`），小到底栏、
大到 Dialog 都是同一套相对比例。`LiquidGlassIntensity.refraction` 控制强度，
`LiquidGlassPanel(refraction: false)` 可逐个面板关闭。

只有 Impeller 后端支持；`ImageFilter.isShaderFilterSupported` 为 false、shader
尚未编译好或加载失败时，一律自动回落为纯高斯模糊，因此 Skia 后端、Web 与
单测环境的行为不变。排障开关：`LiquidGlassShaders.enabled = false` 整体回到纯
模糊，`LiquidGlassShaders.composeBlur = false` 只保留折射（复合滤镜在共享
backdrop 上有重复栅格化回归风险）。shader 改动后先用 SDK 内的 `impellerc`
单独编译验证。

## 玻璃必须有光：透镜、镜面、自适应

对齐 Apple 的说法（WWDC25《Meet Liquid Glass》：Lensing 是这块材质**定义自己**的方式，
物体靠"调制弯折光的强度"而不是淡入淡出登场），shader 里三件事缺一条就会退回"糊一层"：

1. **整块透镜**：`bend` 是从边界**连续**衰减到中心的剖面（不是只有一窄条），再叠
   `u_magnify` 的整体放大。只弯边缘 = 贴了一圈玻璃边。
2. **固定光源的镜面**：`dome_normal()` 把面板当凸透镜推出法线，`pow(dot(N,L),26)`
   出高光斑 + `pow(1-N.z,3)` 出边缘菲涅尔，屏幕混合避免冲死颜色。光源
   `LiquidGlassShaders.defaultLightDir` 固定在左上；想跟随设备倾斜，由 **App 侧**把新
   方向传进 `edgeLens(lightDir:)` —— 本包禁止依赖传感器与平台通道。
3. **双向明度自适应**：`u_adapt`（非负强度）把采到的明度往 `u_pivot`（目标明度）收拢
   —— 暗处提、亮处压，玻璃自己找平衡（Apple 的 Adaptivity）。

> **陷阱：玻璃为什么会变成黑板。** 透射材质透过黑只能得到黑。深色壁纸是 `#0B0E14`
> （OLED 纯黑），若自适应只往一个方向调（早期 `u_adapt` 带符号，深色一路只压不提），
> 底栏就是一块黑板。修法是两件事一起：`u_pivot` 深色档取 0.30 明显高于壁纸明度（把暗部
> 提起来），同时给深色档底部那块极光留出中间调（tertiary 明度 0.11 → 0.30）。
>
> **浅色档不适用这条**：应用背景是白色（`wallpaperBase = #FFFFFF`），属于设计语言，
> 不能为了"让玻璃看出东西"把壁纸压脏，也不能让玻璃把白页压出"一点灰"——那正是灰板。
> 浅色 `u_pivot = 0.985`：白页上不动明度，只在**内容**（卡片、列表、图片）滑到玻璃底下时
> 把暗部提起来。所以浅色档的形体来自描边、上缘高光与投影，真正的折射发生在内容底下 ——
> 要保证 `extendBody` 让内容真的从玻璃下面过。

> 观感前提：光学项需要**背后有对比**，但这份对比只能由**内容层**提供。曾经为了让底栏
> "折得出东西"，把浅色极光的一团色斑压暗摆在浮岛正后方，结果是页面底部一片灰、底栏跟着
> 脏（实测 245 / 247 一片）。判断"玻璃不够"时先看**内容**有没有从玻璃底下过，不要往壁纸
> 上动手。

> **陷阱：底栏为什么花花绿绿。** 真凶是**色散的量纲**。旧写法是
> `sample(uv + duv * (1.0 + spread))` —— 色散按**位移的倍数**算，而位移本身有几十像素，
> 于是 R 与 B 的最大错位在面板两端拉到几十像素，弯折区各被拉出一条彩色带：实测底栏右端
> `210/214/205`（G 比 B 高 9，发绿）、左端 `193/192/190`（偏暖），而正中 `219/219/219`
> 完全中性 —— 偏色区恰好等于弯折区，这就是铁证。现在色散按**绝对设备像素**算
> （`clamp(u_chromatic, 0.0, 12.0)`，调用方给 `(0.6 + refraction × 0.9) × dpr`，R↔B 总错位
> 约 8 设备像素），和真实玻璃的色差同量级。
>
> 顺带两条曾被误判为原因、实际各自成立的规则：①提纯 `u_saturation` 按色度门控
> `smoothstep(0.04, 0.22, chroma)`，避免把中性灰里的微弱冷暖偏乘成脏斑（深色档早就记过）；
> ②浅色档极光低饱和（`blob(..., saturation: 0.30)`），黑白灰的 tertiary 本身就是橄榄/米灰。
> 排查这类观感问题先做**定位测量**：分别取「纯壁纸」「玻璃正中」「玻璃两端」三点，看偏色区
> 与哪个区域重合 —— 本次壁纸实测 `251/251/251` 完全中性，一步就排除了染色假设。

> **陷阱：玻璃不是灰色板。** 「透」和「看得见」不靠填充换。浅色档曾经同时干了三件
> 把白页压灰的事：`chromeTint` 填到 `0.28 混色 / 0.22 α`、`u_pivot` 定为 0.80（等于命令
> 玻璃把纯白往下压）、`u_lift = -0.045`。结果底栏落在 **L≈219** 而页面是 252 —— 用户读到
> 的是「灰色玻璃」。第一轮退到 `0.08 / 0.09 α` + pivot 0.94 + lift −0.01，底栏 **L≈247**，
> 用户还是说灰：**白色页面上的灰是级级可见的，留几级自我安慰没有意义。**
>
> 最终这一档：**填充 α 0.05、浅色 `u_pivot = 0.985`、`u_lift = 0`、浅色投影 α ≤0.08**，
> 实测四点是 页面 252 / 玻璃正中 250 / 玻璃下方 250 / 胶囊 247 —— 玻璃与页面同亮，边界
> 由发丝描边与上缘高光给。同一轮还清掉了另外两处灰：极光第三团从底栏正后方（0.86 明度 /
> 0.48 α，页面底部实测一片 245）推到屏幕外并降到 0.26 α；选中胶囊不再「往黑压以示选中」
> （压 13% 时 L=199 就是颗灰药丸），改成两个主题同向往**白**提，浅色档连强调色都不混
> （底栏已接近白，混任何比例深色都是灰），选中感交给受光 + 描边 + 图标文字变色。
> 深色反过来靠 `u_pivot = 0.30` 把暗部**提**起来（见上一条陷阱）。两条是同一条规律：
> **填充永远不是身份的来源**。改这几档必须实测上面那四个点亮度。

## 选中胶囊包住「图标 + 文字」

默认 `LiquidGlassPillScope.content`：胶囊把导航项整块（图标 + 间距 + 文字）包进去，
高度 = `iconSize + iconLabelGap + 文字行高 + 2 × contentPadding`（文字行高按
`textScaler` 缩放，图标不缩放），中心就是槽位中心 —— 内容块本身垂直居中，所以胶囊
上下留白相等。`LiquidGlassPillScope.icon` 是另一种观感：只抱图标，
纵向中心由 `iconBandCenter` 抬到图标块上，文字留在胶囊外。

胶囊圆角**与底栏同心**：`内圆角 = barRadius − 上下留白`（并且不超过高度的一半）。
首/末槽的胶囊正好贴在底栏圆角内侧，两条弧半径不同时怎么看都是「没对齐」；同心之后
两条弧处处等距。直接取 `band / 2` 会让两端变成整半圆，`barRadius` 是 20 时那个半圆
直径 47 已经比留白大好几倍，是这套皮肤里最扎眼的圆角。

包住文字的胶囊必须用**对称受光**（`LiquidGlassPanel.symmetricSpecular`）：默认镜面层
是顶部光泽 + 内侧底部投影，上亮下暗会把视觉重心压到下沿，几何居中的胶囊照样看着
「偏低」。对称模式弱化顶光、补一份更弱的底光并把内投影减半。

> 陷阱一：胶囊在 `Stack` 里，`LayoutBuilder` 拿到的是**可用高度**而不是渲染高度，
> 松散约束下会偏到整屏。纵向计算只用 `boxHeight`（调用方传入的实际高度）。
>
> 陷阱二：`Row` 被 `innerPadding` 收窄过，等分槽位从 `padding.left` 开始。胶囊必须
> 拿同一个 `slotPadding` 参与等分，否则首/末槽会整体偏 `padding.horizontal / 2`
> （底栏 4 → 偏 2 逻辑px，实测 8 物理px），中间槽恰好抵消 —— 表现就是"只有两端
> 的选中态重心歪"，调配色永远调不回来。
>
> 陷阱三：胶囊不能太透。底栏玻璃自身左右不均匀（极光偏在一侧，实测同一行差约 20
> 灰阶），太透会把它复印进胶囊（实测内部左 161 → 右 150），墨迹居中但重心往暗侧倒。
> `pillTintFor` 因此有 α ≥ 0.75 的下限，残余梯度压到 5 灰阶以内。

## 圆角刻度

圆角属于设计语言，不属于材质。玻璃皮肤**不自创一套大圆角**：项目刻度是
`AppTheme.radiusSmall 6 / radiusMedium 8 / radiusLarge 12`，皮肤只在其上浮动一档 ——
卡片 10、面板/抽屉 14、浮岛底栏 20，选中胶囊由底栏同心推出。`AppSurfaceStyle` 的
`cardSurface` / `overlaySurface` 一律**以调用方传入的半径为准**，皮肤只提供下限。

> 曾经的坑：皮肤自创 20 / 26 / 28，比项目刻度大一倍以上；底栏 56 高配 r=28 等于两端
> 各一个整半圆，加上胶囊再用 `band / 2`，整条底栏看起来像两颗药丸拼起来的。

## 材质的三档密度

- 底栏/顶栏只放几个图标，用最透的 `chromeTint`。
- Sheet / Dialog / Drawer / Menu 承载成段文字，`LiquidGlassSpec.sheetTint`
  把同一底色抬到更高不透明度，避免背后内容与前景文字叠成两层。
- 被推入的页面背后是另一个页面的**活内容**，`LiquidGlassSpec.routeVeil`
  把壁纸遮罩朝底色插值到接近实色（首页自己是透明 Scaffold，极光仍从底下透上来）。

渲染画像关掉 backdrop 采样（低端画像、高对比度、`debugForceBlurOff`）时没有模糊兜底，
overlay 材质自动回到近实色 —— 没有模糊的透明玻璃等于不可读。

## 依赖

- `flutter`
- `material_ui`（Flutter 官方 Material 组件）
- `app_ui`（同 workspace 路径依赖，仅使用其公共导出）

不依赖任何 Feature、`ssh_core`、网络 SDK、App Service 或第三方玻璃库。

## 存储与生命周期

无持久化、无数据库、无定时器、无订阅。唯一的进程级状态是 `LiquidGlassFilters`
的模糊滤镜缓存（按 sigma 量化，键空间有界）与 `LiquidGlassProfile.debugForceBlurOff`
应急开关。

## 接入方式（App 侧）

```dart
theme: LiquidGlassTheme.light(
  base: AppTheme.lightThemeFor(palette: palette),
  palette: palette,
),
// MaterialApp.builder 最内层：
LiquidGlassBackdrop(
  enabled: visualSettings.visualStyle == AppVisualStyle.liquidGlass,
  child: child,
)
```

## 验证

```bash
flutter analyze --no-pub
flutter test --no-pub
```
