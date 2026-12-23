> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# app_ui_liquid_glass

Opt-in Liquid Glass visual skin that provides a translucent, specular, softly blurred glass appearance for `app_ui`'s shared containers as a **switchable theme skin**.

## Responsibilities

- Transforms built `app_ui` themes into glass variants by replacing surface layers only (page background, cards, bars, overlays), preserving `app_ui` typography, density, widget builders, and `ExtendedColors` tokens.
- Implements `app_ui`'s `AppSurfaceStyle` seam so `AppPageSurface`, `AppSectionCard`, `AppToolbar`, `AppDialog`, and `AppBottomSheet` delegate backdrop painting in glass mode.
- Supplies glass shell widgets (floating bottom nav bar + liquid selected pill), shared aurora backdrop layer, and rendering profile.

Owns no business data, databases, background resources, networking, or platform channels, and never alters interaction structure. Under standard mode, every seam returns `null` so `app_ui` renders its defaults untouched.

## Page and Material Layers

Each route needs only one page backdrop. Body content retains opaque theme backgrounds; grouped cards paint tint and hairline borders only. Navigation and toolbars use lighter translucency, while composers, drawers, and overlays use denser tints. Native Material menus, snackbars, and dialogs stay nearly opaque so text never overlaps without blur.

Non-overlapping plain blurs may share sampling; overlays and displacing shaders sample independently. High contrast and disabled native-content scopes restore base Material themes. Reduced motion snaps the selected pill directly.

Use `AppSurfaceGeometry` for radii/docking and `GlassFinish` for sampling, tinting, and lighting; legacy radius parameters remain supported.

## Public API

| API | Description |
| --- | --- |
| `LiquidGlassTheme.light/dark` | Builds glass themes from `AppTheme.*ThemeFor(palette:)` |
| `LiquidGlassTheme.isActive/maybeOf/rawOf/profile` | Queries activation state and active tokens in the subtree |
| `LiquidGlassBackdrop` | Installed innermost in `MaterialApp.builder`: aurora backdrop + shared `BackdropGroup` |
| `LiquidGlassScope` | Enables/disables skin locally (disable for platform views, camera, native video textures) |
| `LiquidGlassPanel` | Glass backdrop container (tint / optional shared blur / specular / shadow) |
| `LiquidGlassNavBar`, `LiquidGlassTabPill` | Floating nav bar and selected pill (wraps icon + label by default) |
| `LiquidGlassSpec`, `LiquidGlassIntensity`, `LiquidGlassProfile` | Tokens, density levels, and rendering profile |
| `LiquidGlassFilters`, `LiquidGlassSpecularPainter` | Blur filter cache and specular painter |
| `LiquidGlassShaders` | Loader, cache, and fallback for edge-refraction shader (Impeller only) |

## Edge Refraction (Optional, Impeller)

`shaders/liquid_glass.frag` reads the backdrop via `ImageFilter.shader`, treating rounded panels as thick lenses: gentle overall magnification, band-scaled edge bending with chromatic dispersion, and color purification (slightly darkened on light surfaces). Both bending and purification matter — bending alone reads as a mere blur. Band width and displacement scale with each panel's short side via `LayoutBuilder`. `LiquidGlassIntensity.refraction` controls strength, and `LiquidGlassPanel(finish: GlassFinish(sampling: GlassSampling.blurOnly), child: child)` disables refraction per panel.

Supported on Impeller only; whenever `ImageFilter.isShaderFilterSupported` is `false` or compilation/loading fails, it falls back automatically to Gaussian blur (Skia, Web, and unit tests stay unchanged). Debug flags: `LiquidGlassShaders.enabled = false` reverts globally to blur; `LiquidGlassShaders.composeBlur = false` keeps refraction only. Verify shader edits with `impellerc` from the Flutter SDK.

## Light, Lensing, and Adaptivity

Following Apple's WWDC25 Liquid Glass guidance, three shader components work together:

1. **Full-panel lens**: `bend` decays continuously from border to center alongside `u_magnify`.
2. **Fixed-light specular**: `dome_normal()` derives convex-lens normals for specular highlights (`pow(dot(N,L),26)`) and Fresnel edges (`pow(1-N.z,3)`) using screen blending. Default light `LiquidGlassShaders.defaultLightDir` sits top-left; tilt tracking must be fed from the App side via `edgeLens(lightDir:)` because this package must not depend on sensors or platform channels.
3. **Bidirectional adaptivity**: non-negative `u_adapt` pulls sampled lightness toward `u_pivot` (lifting darks and taming brights).

> **Trap: why glass turns into a black slab.** Transmissive glass over `#0B0E14` stays black if adaptivity only darkens. Fix both dark `u_pivot = 0.30` and keep a mid-tone aurora behind the bottom bar (tertiary lightness 0.11 → 0.30). On light mode (`wallpaperBase = #FFFFFF`), `u_pivot = 0.985` keeps white pages crisp while lifting dark content scrolling underneath — ensure `extendBody` lets content pass beneath the bar.

> **Trap: rainbow edges from chromatic dispersion.** Scaling dispersion as a multiple of displacement pulled R and B dozens of pixels apart across wide bend bands. Dispersion is now expressed in absolute device pixels (`clamp(u_chromatic, 0.0, 12.0)`), chroma-gated (`smoothstep(0.04, 0.22, chroma)`) so neutral grays never tint, and light aurora stays low-saturation (`saturation: 0.30`).

Light bars stay nearly neutral. After tuning parameters, run `test/material_layers_test.dart` to confirm ≥ 4.5:1 contrast across palettes over light and dark backdrops (calculation-only; verify native nav, scroll refraction, and frame times on device).

## Selected Pill Geometry

Default `LiquidGlassPillScope.content` wraps icon + gap + label using `textScaler`-scaled line height so vertical padding balances equally. `LiquidGlassPillScope.icon` wraps only the icon centered at `iconBandCenter`.

Inner corner radius is **concentric** with the bar: `innerRadius = barRadius - verticalPadding` (capped at half height). Wrapping text uses symmetric lighting (`LiquidGlassPanel.symmetricSpecular`) so top glare never drags visual weight downward.

- **Trap 1**: compute vertical geometry from `boxHeight`, not loose `LayoutBuilder` constraints inside a `Stack`.
- **Trap 2**: share `slotPadding` with the `Row`'s `innerPadding` so outer slots never shift inward by half horizontal padding.
- **Trap 3**: keep `pillTintFor` α ≥ 0.75 so uneven backdrop aurora never skews the pill's visual balance.

## Corner Radius Scale

Derives from `AppTheme.radiusSmall 6 / radiusMedium 8 / radiusLarge 12`: cards 10, panels/drawers 14, floating nav bar 20, selected pill concentric. `AppSurfaceStyle.cardSurface` / `overlaySurface` honor caller-supplied radii.

## Three Material Densities

- `chromeTint` for sparse icon bars.
- `LiquidGlassSpec.sheetTint` (higher opacity) for sheets, dialogs, drawers, and menus carrying paragraphs.
- `LiquidGlassSpec.routeVeil` (nearly opaque) for pushed routes floating over live content underneath.

When backdrop sampling is disabled (low-end profile, high contrast, `debugForceBlurOff`), overlay materials automatically revert to nearly solid fills.

## Dependencies

- `flutter`
- `material_ui`
- `app_ui` (workspace path dependency, public export only)

No dependency on Features, `ssh_core`, network SDK, App services, or third-party glass libraries.

## Storage and Lifecycle

No persistence, database, timers, or subscriptions. The only process-level state is the bounded sigma-quantized blur cache in `LiquidGlassFilters` and the `LiquidGlassProfile.debugForceBlurOff` emergency switch.

## App Integration

```dart
theme: LiquidGlassTheme.light(
  base: AppTheme.lightThemeFor(palette: palette),
  palette: palette,
),
// Innermost inside MaterialApp.builder:
LiquidGlassBackdrop(
  enabled: visualSettings.visualStyle == AppVisualStyle.liquidGlass,
  child: child,
)
```

## Validation

```bash
flutter analyze --no-pub
flutter test --no-pub
```
