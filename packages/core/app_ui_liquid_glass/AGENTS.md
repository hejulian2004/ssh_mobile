最新更新时间：2026-12-11

# app_ui_liquid_glass 维护约束

## 编辑范围

- 只允许修改本包内的视觉皮肤实现：主题变换（`liquid_glass_theme.dart`）、Token
  （`liquid_glass_spec.dart`、`liquid_glass_intensity.dart`）、`AppSurfaceStyle`
  实现（`liquid_glass_surface_style.dart`）、绘制器与玻璃控件、渲染画像。
- 本包是**唯一**允许出现毛玻璃、镜面高光、极光壁纸与浮岛玻璃的 Client 位置；
  这些效果不得回灌进 `app_ui` 默认皮肤或任何 Feature。
- 皮肤只能通过 `app_ui` 的公共导出接入（`AppSurfaceStyle`、
  `AppSurfaceStyleExtension`、`AppTheme.paletteColors`、`ExtendedColors`）；
  严禁 import `package:app_ui/src/...`。

## 禁止依赖

- 禁止依赖 Feature、`ssh_core`、`network_*`、`app_core`、App Service、数据库、
  平台通道与任何第三方玻璃/模糊包。生产依赖只有 `flutter`、Flutter 官方的
  `material_ui` 和 `app_ui`。
- 只有 `apps/ssh_mobile_full` 可以依赖本包。Feature 包**不得**依赖本包：那会
  触发 `tool/check_module_dependencies.dart` 的 `businessDomainForwardDependencies`
  注册要求，并把皮肤耦合进业务域。Feature 想「变玻璃」只能继续用 app_ui 组件，
  由接缝自动接管。

## 渲染与性能约束

- 引擎没有现成的「液态玻璃」滤镜，但有 `ImageFilter.shader`：它把**滤镜输入**
  （在 `BackdropFilter` 下就是背后内容）作为 `sampler2D` 交给 `shaders/liquid_glass.frag`，
  因此边缘折射/色散是真实的 backdrop displacement，不是贴图。随之而来的硬约束：
  - **仅 Impeller**。一切使用前必须过 `ImageFilter.isShaderFilterSupported`
    （封装在 `LiquidGlassShaders.isSupported`）；不可用、未就绪或加载失败一律
    回落 `LiquidGlassFilters.blur`，绝不允许把 `UnsupportedError` 抛给 UI。
  - GLSL 的引擎约定不能改：第一个 uniform 是 `vec2` 尺寸、第一个 `sampler2D` 是
    滤镜输入；Dart 侧按**名字**写 uniform，改动必须同步
    `LiquidGlassShaders.uniformNames` 与 `test/liquid_glass_refraction_test.dart`
    的契约测试（单测没有 GPU，契约只能靠名字比对锁住）。
  - GLES 后端 y 轴朝上，shader 内必须按 `IMPELLER_TARGET_OPENGLES` 翻转，否则
    背后内容上下颠倒。
  - 引擎把隐式 backdrop sampler 固定为 NEAREST（flutter/flutter#188365）：UV 被
    弯折后高对比边缘会阶梯化，弯折带内必须做工比重建（`sample_blurred`），同时
    保持平坦区单次采样。
  - 透镜按「有厚度的玻璃」建模：带宽与位移随面板短边取值（`LayoutBuilder`），
    颜色再加工（提纯 `u_saturation`、亮度位移 `u_lift`、边缘柔化 `u_frost`）与
    弯折同等重要——只弯折就会退化成「糊一层」。**色散 `u_chromatic` 只能是绝对设备
    像素**（shader 内 `clamp(u_chromatic, 0.0, 12.0)`，调用方按 `dpr` 换算）：旧写法按位移
    倍数 `duv * (1.0 + spread)` 缩放，位移本身有几十像素，会在两端各拉出几十像素的彩色带
    （实测右端 G 比 B 高 9、左端偏暖、正中完全中性 —— 偏色区等于弯折区），就是「花花绿绿
    的底栏」。提纯 `u_saturation` 是**乘饱和度**，必须按色度门控
    （`smoothstep(0.04, 0.22, chroma)`）：黑白灰配色里的微弱冷暖偏被无条件相乘，会放大成
    肉眼可见的绿斑蓝斑，不得改回无条件相乘；浅色档极光还要低饱和
    （`blob(..., saturation: 0.30)`，黑白灰的 tertiary 本身就是橄榄/米灰）。所有参数只能经
    `LiquidGlassShaders.edgeLens` 传入，控件里不得再硬编码位移像素。
  - 折射与模糊的复合滤镜在共享 backdrop 上有重复栅格化回归风险
    （flutter/flutter#181743）；帧率异常时用 `LiquidGlassShaders.composeBlur = false`
    只保留折射，用 `LiquidGlassShaders.enabled = false` 整体回到纯模糊（后者也覆盖
    `--no-enable-impeller` 下 `isShaderFilterSupported` 误报 true 的后端）。
  - `FragmentShader` 是原生资源且被 `ImageFilter` 持有：滤镜缓存**不做 LRU 淘汰、
    不中途 dispose**，键空间靠参数量化保持有界；只有 `clearCacheForTest()` 释放。
  - 改 shader 后先用 SDK 里的 `impellerc` 单独编译一遍（`--sksl --runtime-stage-gles
    --runtime-stage-gles3 --runtime-stage-vulkan --iplr`），SkSL 目标最严格，能过
    基本全平台可编译。
- 底栏选中胶囊默认 `LiquidGlassPillScope.content`（包住图标 + 间距 + 文字）：高度
  `iconSize + iconLabelGap + 文字行高 + 2 × contentPadding`、圆角与底栏**同心**
  （`barRadius − 上下留白`，且不超过高度一半）、中心即
  槽位中心；`LiquidGlassPillScope.icon` 才用 `iconBandCenter` 把中心抬到图标块上。
  包住文字的胶囊必须 `symmetricSpecular`（对称受光：光泽上下对称、描边改纯纵向）——
  默认镜面上亮下暗、描边左上亮右下弱，会让居中的胶囊看着偏低或偏一侧。纵向只认调用方
  传入的 `boxHeight` —— `Stack` 里 `LayoutBuilder` 的 `maxHeight` 是可用高度、不是
  渲染高度。槽位等分必须带上 `Row` 的 `slotPadding`（= 底栏 `innerPadding`）：漏掉会
  让首/末槽偏 `padding.horizontal / 2`，中间槽抵消，症状是"只有两端重心歪"。胶囊底色
  走 `pillTintFor`（α 下限 0.75），太透会把底栏玻璃自身的左右亮度梯度复印进胶囊，
  墨迹居中而观感往暗侧倒。改动几何必须同步
  `test/liquid_glass_skin_test.dart` 的 `selected pill geometry`。
- 玻璃必须有光，三条缺一不可（对应 shader 的 `bend` / `dome_normal`+`u_spec` /
  `u_adapt`）：①弯折剖面从边界**连续**延伸到中心并叠整体放大，只弯一窄条就退化成
  「贴一圈玻璃边」；②固定光源 + 穹顶法线的镜面高光与边缘菲涅尔，光源方向只能由
  **App 侧**通过 `edgeLens(lightDir:)` 注入（本包禁止传感器与平台通道）；③明度自适应
  **双向**：`u_adapt`（非负强度）把采到的明度往 `u_pivot` 收拢，暗处提、亮处压。深色档
  `adaptivePivot` 必须明显高于壁纸明度，否则透射材质透过黑只能得到黑，底栏会变成黑板；
  不得退回单向或全局 lift。**壁纸底色属于设计语言**：浅色档 `wallpaperBase` 是纯白，
  严禁为了"让玻璃看出东西"把浅色壁纸压灰 —— 对比要从内容层来（`extendBody` 让内容真的
  从玻璃底下过）。uniform 一律标量（`dart:ui` 只稳定提供 `getUniformFloat`），新增必须
  同步 `LiquidGlassShaders.uniformNames`、缓存键量化与
  `test/liquid_glass_refraction_test.dart`，并用 SDK 的 `impellerc` 全后端编一遍。
- 玻璃的其余构成仍是：着色 + 镜面高光 + 内阴影 + 形变药丸 + 上述折射。
- 材质密度分三档，按**表面背后是什么**取值，不得为了「更通透」把它们并档：
  `chromeTint`（底栏/顶栏，背后只有壁纸与少量内容）→ `sheetTint`（Sheet/Dialog/
  Drawer/Menu，承载成段文字）→ `routeVeil`（被推入的页面，背后是另一个页面的活
  内容）。首页自身是透明 Scaffold，极光靠 `LiquidGlassBackdrop` 透上来。
- **玻璃不是灰色板：填充不是身份的来源。** 浅色 `chromeTint` 必须接近无色（混色 0.08、
  α 0.05 一档），浅色 `adaptivePivot` 必须几乎等于白（0.985：白页上**任何**压低都会被读成
  灰），`u_lift` 浅色为 0；底栏的可辨识度由发丝描边、上缘高光与投影提供。曾经三处同时压白
  （0.22 α + pivot 0.80 + lift −0.045）把底栏压到 L≈219（页面 252），退到 0.09 α + pivot
  0.94 + lift −0.01 仍被读成灰（L 247）—— 白色页面上的灰是**级级可见**的，不要留着几级
  自我安慰。浅色投影 `shadowColor` α ≤0.08（0.13 会在纯白页下缘糊出一圈灰带）。
  深色相反：`adaptivePivot = 0.30` 必须把暗部**提**起来，否则透射材质透过黑只能得到黑。
  改这几档必须实测「页面 / 玻璃正中 / 玻璃下方 / 胶囊」四点亮度并写进本条。
- 选中胶囊**靠受光，不靠压暗**，两个主题同向往白提（深色 0.34、浅色 0.30）。浅色档
  **不得**混强调色，也不得往黑压：底栏本身已接近白，混任何比例的深色强调色都会把它变成
  灰色药丸（实测压 13% → L=199，用户否掉）。选中感由受光白片 + 发丝描边 + 图标与文字变色
  共同给。改动必须同步 `test/liquid_glass_skin_test.dart` 的
  `pill tint catches light in both themes`。
- 圆角属于设计语言，不属于材质：贴着 `AppTheme.radiusSmall 6 / radiusMedium 8 /
  radiusLarge 12` 的刻度，只浮动一档（卡片 10 / 面板 14 / 浮岛底栏 20），嵌套圆角
  一律同心。`cardSurface` / `overlaySurface` **以调用方传入的半径为准**，皮肤只给
  下限；不得在控件里另写死一套大圆角（曾经自创 20/26/28，底栏 56 高配 r=28 等于
  两端各一个整半圆）。
- 模糊预算（Blur budget）：真实 `BackdropFilter` 只用于**背后确有内容**的表面——
  浮岛底栏、抽屉、Dialog、BottomSheet、菜单。页面底板与卡片只做半透明着色，
  不做 backdrop 采样；列表 item builder 内部严禁出现任何模糊层。
- 所有真实采样必须位于 `LiquidGlassBackdrop` 建立的同一个 `BackdropGroup` 内，
  并复用 `LiquidGlassFilters.blur()` / `LiquidGlassShaders.edgeLens()` 缓存
  （sigma 与位移参数量化到 0.25px）；不要就地 `ImageFilter.blur` 新建。
- 平台视图、相机、原生视频纹理路由必须用 `LiquidGlassScope(enabled: false)`
  局部停用（当前：屏幕共享路由），避免无谓采样与撕裂观感。
- 无障碍与降级：`LiquidGlassProfile.resolve` 在系统高对比度下关闭 backdrop 采样
  （模糊与折射一起关，`appliedTo` 会把 `refraction` 归零）、在 `disableAnimations`
  下去掉动效位移；`debugForceBlurOff` 是应急开关，仅测试与排障使用。皮肤不得改变
  布局、尺寸、触控热区或语义结构。

## 主题应用顺序（陷阱）

- `AppTheme._applyColorPalette` 会整体替换 `ThemeData.extensions`。因此
  `LiquidGlassTheme.light/dark` 必须接收 `AppTheme.*ThemeFor(palette:)` 的产物
  并在其后追加扩展；反过来做会静默丢掉皮肤与 `ExtendedColors`。
- 追加扩展时用具体扩展类型书写 `copyWith(extensions: [...])` 字面量：
  `ThemeExtension` 自绑定泛型使 `List<ThemeExtension<dynamic>>` 在 CFE 下不可构造。

## 必需检查

```bash
flutter analyze --no-pub
flutter test --no-pub
```

改动接缝契约时，同时更新 `packages/core/app_ui/test/theme/app_surface_style_test.dart`；
改动 workspace 成员身份时，同步根 `pubspec.yaml`、`.github/workflows/flutter.yml`
的 `workspace-core-quality`、`scripts/{bash,powershell}/ci/full_test_jobs.*` 与
`test/tool/ci_workflow_test.dart`（成员数量断言）。
