> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# app_ui

`app_ui` is SSH Mobile's shared UI foundation package, owning cross-Feature Design System tokens (Typography, Spacing, Status Colors, Radius), responsive layout calculations, and business-free Developer Tool workspace widgets (Surface, Toolbar, Dialog, BottomSheet, EmptyState, Loading).

## Integration

Use `AppTextSize` for text scale, `AppDialog.alert` to build alert content, and `AppDialog.present<T>` to present and return the user's choice. Surface roles determine material, and `AppSurfaceGeometry` expresses corner radius, bottom docking, and panel padding.

`runConnectionProgress` owns an isolated progress route for opening a new window. Callers provide cancellable `open` and `cancel` callbacks; both the Cancel button and system back invoke the same callback, dismissing only its own progress dialog while keeping the current page intact.

## Boundaries

- Depends only on Flutter and UI component libraries — never on any Feature, database, SSH, networking, or app service.
- Exposes its public API through `lib/app_ui.dart`; callers must never import `lib/src/`.
- `AppDesktopSubmit` handles only focused desktop text fields in its subtree. Main or numpad Enter triggers the caller's submit callback, Shift/Ctrl+Enter inserts newlines in multiline inputs, and IME composition preserves system key handling.
- Feature-specific widgets, business models, page copy, and state logic stay in their owning Feature.
- Centrally maintains `AppPageSurface`, `AppContentSurface`, `AppToolbar`, `AppDialog`, `AppConfirmDialog`, `AppErrorDialog`, `AppBottomSheet`, `AppEmptyState`, `AppLoadingIndicator`, `AppInlineProgress`, `AppSkeletonizer`, the `AppCard` family (`AppCard` / `AppCardRow` / `AppStatusDot` / `AppEndpointText` / `AppMetaStrip` / `AppCardActions`), `AppTypography`, `AppSpacing`, `AppStatusColors`, `AppTheme`, and responsive utilities.
- `AppTheme`'s composition entry point and control-level builders live in separate files inside the same private library, keeping the public theme API unchanged.
- `AppSurfaceStyleExtension` injects optional visual skins. `AppSurfaceStyle.surface` requests surfaces by `AppSurfaceRole`, keeping legacy page/card/bar/overlay delegates. When returning `null`, shared components render default surfaces; business modules never depend on any concrete skin.
- Tabs and standalone routes may share `AppWorkspaceScaffold`; when an outer scaffold already paints the route backdrop, the inner workspace remains transparent.
- List-based settings and forms use `AppScrollScaffold`, adding `bodyBuilder`'s top inset to list padding so the first row sits visible and scrolls cleanly under the top bar. Fixed editors and terminals retain their own viewport constraints.

## New UI Page Checklist

When creating or refactoring a page, apply these Design System components and tokens in order:

1. **`AppPageSurface`**: solid neutral background eliminating gradients, blur, or decorative noise.
2. **`AppToolbar`**: standard toolbar (40–48 dp high) using `AppToolbarAction` (mobile ≥ 44 dp touch targets, desktop 32 dp compact) and `AppToolbarGroup`.
3. **`AppTypography`**: use `AppTypography.of(context)` / `context.typography`; avoid hardcoded `fontSize:` literals in Features.
4. **`AppSpacing`**: use `context.spacing` / `AppSpacing.*` presets (`insetsSm`, `insetsMd`, `vGapSm`, `hGapSm`, etc.); avoid arbitrary pixel literals.
5. **`AppEmptyState`**: consistent empty presentation (info-first, compact 24–28 dp icon, restrained actions).
6. **`AppLoading`**: use `AppLoadingIndicator` / `AppInlineProgress` / `AppSkeletonizer` instead of bare `CircularProgressIndicator`.
7. **`AppDialog`**: use `AppDialog` / `AppConfirmDialog` / `AppErrorDialog` instead of raw Material `showDialog` + `AlertDialog`.
8. **`AppSkeletonizer` 1:1 structural parity**: skeletons mirror loaded geometry, padding, radii, and responsive breakpoints (prefer reusing real widget trees with `_kPlaceholder` data) to prevent layout shift.

## Card System (`AppCard`, Alongside Legacy Cards)

Legacy cards such as `AppSectionCard` **remain unchanged**. `AppCard` is a parallel container family; pages migrate incrementally without altering legacy default rendering (contract tests lock the 14 pt title and `Card` painting).

- **Roles (`AppCardVariant`)**: `group` (outlined grouping, settings) / `panel` (borderless panel separated by a hairline under the header) / `list` (`AppCard.rows` = Surface + Row + Divider) / `tile` (tappable row).
- **Density (`AppCardDensity`)**: adjusts padding and row spacing only (10/8, 12/10, 16/14 and 6/8/12 gaps); **font sizes always come from `AppTypography`**: `sectionTitle` (15), `body` w600 (14), `metadata` (12), monospace `codeSmall` (11).
- **Outlines (`AppCardOutline`)**: three levels — `hair` (`outlineVariant@0.55`), `structural` (`outlineVariant@0.8`), `emphasis` (`primary@0.45`). Width is always 1; selection never thickens borders. The redesigned style defaults to borderless containers separated by surface color and one tight shadow (blur 12, ink ≤ 6%), showing an emphasis line only when selected.
- **Radii**: iOS-inspired single step + concentric + continuous curvature — tile/group/panel/list all use `radiusLarge` (12), inner radius = container − padding, rendered with `AppContinuousBorder` (superellipse `n=5`).
- **Status (`AppCardStatus` + `AppCardStatusTone`)**: monochrome left rail (3 px, 4 px selected) + `AppStatusDot`, encoding intensity by lightness (idle → connecting breathing → connected); `warning` uses a hollow ring; **only `error` carries hue** (desaturated red). Selected tiles add a `primary@0.10` tint.
- **Endpoints and metadata**: `AppEndpointText` renders `user / host : port` separately (monospace + tabular numerals, leading ellipsis preserving `@host`); `AppMetaStrip` separates items with 1 px hairlines instead of hand-copied `' · '`; `AppCardActions` renders a hairline plus right-aligned action row.
- **Hit targets**: tappable cards make the entire surface interactive with ink/hover feedback (hover changes color, never geometry). Static cards omit ink and button semantics.
- **Skin seam**: containers delegate painting via `AppSurfaceStyle.cardSurface`; layout, dimensions, hit targets, and semantics stay pixel-identical with or without skins.
- **Style switching**: `AppUiStyle` / `AppUiStyleExtension` / `appUiStyleOf(context)` flow through `ThemeData.extensions`, letting `AppSectionCard` flip cleanly to `AppCard` across all 25 Feature call sites. Default is `legacy` (*Settings → Appearance → UI System*).
- **`AppUiComponentTheme`**: component themes (`cardTheme` / `dividerTheme` / `appBarTheme` / `chipTheme`) injected only under `redesigned`, giving bare `Card` continuous curvature without M3 primary tint (elevated to `surfaceContainerHighest` in dark mode), centered `pageTitle` app bar titles, borderless chips with `showCheckmark: false` so M3 checkmarks never cover decorative 15–16 px avatar icons. `legacy` leaves Material defaults untouched.
- **Live comparison page**: *Settings → Appearance → New Card System Preview* (`apps/ssh_mobile_full/lib/widgets/card_gallery_screen.dart`), populated solely with `*.demo.invalid` fixture data.

## Lifecycle

Creates only widget-owned `Controller`/`AnimationController` instances released in `State.dispose`; holds no App Scope or background resources.

## Package contract

- Responsibility: shared theme, Design System tokens, responsive metrics, and business-free workspace widgets.
- Non-goals: Feature pages, business models, databases, SSH, networking, or App services.
- Public API: `package:app_ui/app_ui.dart`; callers must never import `lib/src/`.
- Dependencies: Flutter, `material_ui`, `cupertino_ui`, `animations`, and `shadcn_ui`.
- Database: owns no database.
- Lifecycle and resource owner: widget state owns and disposes its controllers/animation controllers; the package holds no background resources.
- Test commands: `flutter analyze --no-pub`, `flutter test --no-pub`.
