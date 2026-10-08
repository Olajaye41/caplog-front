# Caplog Mobile Design System

## 1. Atmosphere & Identity

Caplog is a clear, trustworthy logistics workspace: operational information stays readable while green brand surfaces signal progress and action. Its signature is the green-to-lime branded header, supported by quiet white surfaces, rounded geometry, and status colors that remain consistent across passenger, driver, and merchant apps.

## 2. Color

The canonical implementation is `packages/core/lib/theme.dart`; screens must use `AppTheme` tokens instead of adding local colors.

| Role | Dart token | Value | Usage |
|---|---|---:|---|
| Brand primary | `AppTheme.primary` | `#048A33` | Primary actions, focus, active state |
| Brand secondary | `AppTheme.secondary` | `#1A4730` | Dark brand contrast |
| Brand accent | `AppTheme.accent` | `#BBD32B` | Header gradient and restrained highlights |
| Primary dark/light | `AppTheme.primaryDark` / `primaryLight` | `#036D28` / `#05A83F` | Gradient and interaction variants |
| Soft brand surfaces | `primarySoft` / `secondarySoft` | `#E8F6EC` / `#E5EFE9` | Pills, selected and status surfaces |
| Background/surface | `bg` / `surface` | `#FDFDFD` | Page and card surfaces |
| Surface variant | `surfaceVariant` | `#E2E5E8` | Inputs and quiet containers |
| Text | `text` / `textSecondary` / `muted` | `#242424` / `#33383D` / `#5F6368` | Primary, secondary, and supporting copy |
| Border | `border` / `borderLight` | `#E2E5E8` | Dividers and outlines |
| Success | `success` / `successLight` | `#048A33` / `#E8F6EC` | Confirmed and available states |
| Info | `info` / `infoLight` | `#3B82F6` / `#DBEAFE` | Informational states |
| Warning | `warning` / `warningLight` | `#F59E0B` / `#FEF3C7` | Pending and caution states |
| Error | `error` / `errorLight` | `#EF4444` / `#FEE2E2` | Failure and destructive states |

Rules:

- Use semantic tokens for status and interaction meaning.
- Use `.withValues(alpha: value)` for tonal variants; `withOpacity` is deprecated.
- Extend `AppTheme` before introducing a reusable new color.

## 3. Typography

Inter, supplied through `GoogleFonts.inter`, is the single type family. The shared `TextTheme` is canonical.

| Level | Size | Weight | Usage |
|---|---:|---:|---|
| Display | Material default | 700–800 | Rare display content |
| Headline | Material default | 600–700 | Page and section headings |
| Title large | 20 | 700 | Card/page titles |
| Title medium | 16 | 600 | Subsections |
| Title small | 14 | 600 | Compact headings |
| Body large | 16 / 1.5 | 400 | Primary body copy |
| Body medium | 14 / 1.5 | 400 | Default supporting copy |
| Body small | 12 / 1.4 | 400 | Metadata and captions |
| Label large | 15 | 600 | Buttons |
| Label medium | 12 | 500 | Compact labels |

## 4. Spacing & Layout

- Base unit: 4 logical pixels.
- Common spacing: 4, 8, 12, 16, 20, 24, 32, 40, and 48.
- Radii: `rSm` 12, `rMd` 16, `rLg` 20, `rXl` 28; pill controls use a fully rounded radius.
- Responsive breakpoints: tablet 720, desktop 1100, wide 1280.
- `ResponsiveFrame` constrains tablet content to 900 and desktop content to 1100 by default.
- Existing full-bleed maps and tracking surfaces may opt out through `ResponsiveScaffold.fullBleed`.

## 5. Components

The canonical primitives live in `packages/core/lib/ui_primitives.dart`.

### SurfaceCard and GradientCard

- Structure: rounded content container with optional interaction.
- Variants: neutral surface or brand gradient; optional tap action.
- States: static by default; `SurfaceCard` scales on press; disabled/loading content is supplied by the caller.
- Accessibility: callers must give interactive content a semantic label; `InkWell`/button primitives are preferred for keyboard-driven actions.

### PremiumHeader

- Structure: safe-area title, optional back action, subtitle, actions, and bottom slot.
- Visual contract: primary-to-accent gradient, brand-pattern asset, white foreground.
- States: optional navigation and action controls use Material focus/press behavior.

### StatusPill and PulsingDot

- Status pills use semantic foreground/background pairs.
- Pulsing dots are reserved for live/online state, never decoration.

### SheetSurface and SheetHandle

- Structure: safe-area bottom sheet with optional handle and caller-defined content.
- States: modal dismissal and action states follow Material bottom-sheet behavior.

### Loading and numeric feedback

- `ShimmerLoader` represents pending content.
- `AnimatedCounter` represents changing numeric values.
- `NetworkErrorNotice` presents a safe retry action and can identify when previously loaded content is being shown.
- Empty and error states remain visible and provide a retry path where recovery is possible.

### Responsive composition

- `ResponsiveScaffold`, `ResponsiveFrame`, `TwoCol`, `Section`, `StatTile`, and `LabeledValue` provide the shared layout grammar.

## 6. Motion & Interaction

| Type | Token/value | Usage |
|---|---:|---|
| Fast | `AppTheme.durationFast` (200 ms) | Press and small state changes |
| Medium | `durationMedium` (350 ms) | Pills and standard transitions |
| Slow | `durationSlow` (500 ms) | Emphasized transitions |
| List entrance | 400 ms plus 60 ms stagger | `SlideUpItem` |

- Motion must communicate loading, live status, navigation, or direct interaction.
- Prefer transform and opacity animation; do not animate layout dimensions for decoration.
- Repeated animation controllers must be disposed with their owning widget.

## 7. Depth & Surface

Strategy: mixed borders and restrained shadows.

- `shadowSm`: compact controls and low-elevation tiles.
- `shadowMd`: standard cards and gradient panels.
- `shadowLg`: prominent modal/elevated surfaces.
- Neutral surfaces combine `borderLight` with a shared shadow; headers use one prominent branded shadow.
- Do not add one-off shadow recipes when a shared elevation token fits.

## 8. Accessibility Constraints & Accepted Debt

Constraints:

- Target WCAG 2.2 AA contrast.
- Every interactive control must expose a visible Material focus/pressed state and a meaningful semantic label.
- Error and empty states must remain readable and must not rely on color alone.
- Async navigation must verify that its `BuildContext` is still mounted.
- Motion must preserve platform reduced-motion behavior where Flutter exposes it.

Accepted pre-existing debt:

| Item | Location | Why accepted | Owner / Exit |
|---|---|---|---|
| Legacy screens contain local spacing/color literals | `apps/*/lib/screens` | Consolidating them without a visual reference would create broad regression risk during this analyzer/security remediation | Product UI team / next approved visual-system consolidation |
| Automated visual breakpoint/state harness is not present | Flutter apps | Existing tests are widget/unit focused | Product UI team / add golden or integration coverage before the next redesign |
