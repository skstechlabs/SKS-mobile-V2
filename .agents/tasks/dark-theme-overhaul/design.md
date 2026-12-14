# Design — Dark theme overhaul, semantic color contract, and in-app theme setting

> **Revision 4.** Addresses all 14 findings in revision 3's review (`design-review.md` /
> `design-review.json`, verdict CHANGES_REQUESTED: 2 HIGH, 5 MEDIUM, 7 NIT). What each finding
> changed is listed in "Revision 4 changelog" at the end; the revision-2 responses are kept in
> "Responses to design review findings" for history. The palette is settled — revision 3's review
> reproduced all 60 token-table rows, the elevation steps, the scrim, `mediaDim`, quote-band and
> media-control figures to the stated two decimals — so **no token hex and no verified ratio moved in
> this revision**. The only new measured pairs are the ones findings 4, 5 and 6 asked for.
>
> **Revision 3** addressed all 21 findings in revision 2's review. Two of those produced real design
> changes rather than wording fixes: seven immersive screens — six of which carry an in-code
> fixed-palette exception — left the migration scope, and `ThemedAccent` was deleted in favour of
> role tokens. Every figure was recomputed from the token hexes with the formula in
> `lib/core/theme/contrast_ratio.dart`.
>
> **Line-number convention.** Every `file:line` citation resolves against branch
> `fix/dark-theme-overhaul` at commit `7896dfc`. Line numbers rot; the **symbol name given beside
> each citation is authoritative**, and the implementer should locate by symbol and treat a drifted
> line number as a citation defect, not a missing construct.

## Overview

The app already has most of the machinery for two palettes: `ThemeManager` builds a light and a dark
`ThemeData`, `main.dart` wires them into `MaterialApp.router` with a `themeMode`, and
`AppColorTokens.light`/`.dark` exist as token instances. What is missing is a *complete* color
contract. The token set covers ten roles (primary, secondary, background, surface, two icon colors,
divider, inputFill, success, badge), so every other color a screen needs — panel fills, inset-panel
text, borders, text-on-accent, scrims, status colors — is a literal in the widget. Measured in this
worktree there are **1,220 raw color literals across 73 files** plus **728 references to fixed-light
`AppTheme` palette constants outside `lib/core/theme/`** — a gross surface of **1,948 references**,
of which **1,252 migrate** and the rest are allowlisted (the breakdown is in "Enumerated scope").
When the OS flips to dark, the theme-derived colors flip and the fixed ones do not, which produces
the exact defects reported from the field:

* `home_page.dart`'s `_buildInfoCard` (Our Vision / Our Mission) paints an inset panel with the fixed
  cream `AppTheme.tagBg` (`#FFF3E8`) and renders the body with
  `Theme.of(context).textTheme.bodyMedium`, which in dark resolves to `AppTheme.textSecondaryDark`
  (`#C9B29C`). Contrast on that pair is **1.86:1** — the "text not visible" screenshot. (In light it
  is 4.46:1, itself under the 4.5 floor.)
* `_buildOurValues`'s value rows use the same fixed `tagBg` panel with `_appTextPrimary(context)`
  (`#F5EDE2` in dark) — **1.06:1**, invisible — while the `primaryGradient` icon tiles keep
  rendering, which is why the orange icons survive and the labels disappear.
* `_QuoteRotatorWidget` draws over a fixed `#F5EDE2` gradient with `_appTextPrimary(context)` —
  **1.00:1** in dark.
* The home quick-action circles are `AppTheme.tagBg` discs, and three of the four artwork PNGs
  (`guruji-icon.png`, `chakras-icon.png`, `kalpatharu-icon.png`) are PNG **colortype 2 — no alpha
  channel**, so their baked white background fills the whole 80×80 disc at **18.65:1** against the
  dark canvas. That is the "large pure white rings" complaint, and no color token alone fixes it.
* The dark palette that does exist is harsh: `primary` stays the fully saturated `#C4622D` in dark,
  `appBarTheme.iconTheme` is hardcoded to `AppTheme.textPrimary` (`#2C1810`, **1.1:1** on the dark
  app bar), `chipTheme.backgroundColor` is the fixed cream `tagBg`, and `divider` (`#3A3028`) is
  heavier than the surface step it separates, so dark mode reads as outlined boxes on brown.
* `MainScaffold`'s `AppBar` (`main_scaffold.dart:220`) pins `statusBarIconBrightness:
  Brightness.dark`, and an `AppBar`'s `systemOverlayStyle` wins over the ancestor `AnnotatedRegion`
  in `main.dart:594` — so **every screen behind `MainScaffold` renders dark status-bar icons on the
  dark canvas**. Two more screens call `SystemChrome.setSystemUIOverlayStyle` imperatively.

This design (a) completes the token contract as a single source of truth in `lib/core/theme/`, with
explicit hex for both themes and a computed WCAG ratio for every pair; (b) replaces the dark palette
with a calm, elevation-stepped warm-neutral one; (c) introduces a **parchment** token pair so every
fixed warm inset panel carries its own bound text color and can never be paired with a flipping text
color; (d) adds a System / Light / Dark setting under Profile, persisted in `SharedPreferences` and
loaded before the first frame; (e) makes OS-dark and in-app-Dark identical by routing every color and
every overlay style through `Theme.of(context)`; and (f) adds a scan plus a contrast-matrix test so
the class of defect cannot come back.

One category of screen is deliberately **outside** that contract: the seven full-bleed immersive
story/media screens (Kalpataru, Kundalini Science, Chakra landing, Chakra detail, Guru Journey, the
Kalpataru experiences strip, Now Playing). Six of the seven already carry an in-code "intentional
fixed-palette exception"; all seven read **no** theme value at all. They are sealed rather than migrated, and a test
asserts the seal. The reasoning and the one new member of that set are in "Sealed fixed-palette
screens".

## Technology stack (locked on approval)

| Concern | Choice |
| --- | --- |
| Theming | Flutter SDK only: `ThemeData` + `ColorScheme` + one `ThemeExtension` (`DesignTokensThemeExtension`, already exists) |
| Token model | `AppColorTokens` / `DesignTokens` in `lib/core/theme/design_tokens.dart`, extended (not replaced) |
| Color-scheme generation | **Explicit `ColorScheme(...)` literal built from tokens. `flex_color_scheme` is removed.** |
| Preference persistence | `shared_preferences` (already a direct dependency), key `theme_preference`, one-time migration read from `flutter_secure_storage` |
| State propagation | `ThemeManager extends ChangeNotifier` (exists) → `setState` in `_SpiritualAppState` → `MaterialApp.router`'s `theme`/`darkTheme`/`themeMode` |
| Contrast math | `lib/core/theme/contrast_ratio.dart` (exists, WCAG 2.x) |
| Fonts/typography | Unchanged: bundled Inter via `google_fonts` offline mode |
| i18n | Unchanged: `assets/translations/{en,te}.json` + `context.tr()` |
| Tests | `flutter_test`, plus the `tool/audit/*_scan.dart` + `test/tool/audit/*_test.dart` harness pattern |

### Why `flex_color_scheme` goes away

`ThemeManager._buildColorScheme` (`:192-232`) funnels two seed colors through
`FlexColorScheme.light/dark(...).toScheme`, then patches three on-colors back. Everything else in the
resulting `ColorScheme` — `surfaceContainerHighest`, `onSurfaceVariant`, `outline`, `errorContainer`,
`inversePrimary` — is derived by the package's tonal-palette algorithm from a seed. Those derived
values are exactly what Material widgets reach for when a widget-level color is not specified
(`Card` surface tint, `Dialog` background, `SnackBar`, `Switch` tracks, `TextField` focus ring), and
they are not auditable against a contrast table: a seed change silently re-rolls twenty colors. This
design requires a stated hex and a stated ratio for every pair, so the `ColorScheme` is written out
by hand from the tokens — **every field in the table under "Architecture", not only the nine the
constructor requires**. That distinction is load-bearing: in the installed SDK
(`/Applications/Flutter/flutter/packages/flutter/lib/src/material/color_scheme.dart:1050-1338`) the
unnamed `ColorScheme(...)` constructor requires only `brightness`, `primary`, `onPrimary`,
`secondary`, `onSecondary`, `error`, `onError`, `surface` and `onSurface`; every other field is a
nullable backing store behind a fallback getter (`outline ?? onBackground`,
`onSurfaceVariant ?? onSurface`, `surfaceContainerHighest ?? surface`, `surfaceTint ?? primary`,
`inversePrimary ?? onPrimary`, `tertiary ?? secondary`). Writing only the nine would therefore give
dark a near-white `ColorScheme.outline` (`#E8E3DC`) and an accent `surfaceTint` (`#D98250`) — the
same bright-outlines-on-brown appearance this change removes, arriving from a different direction
and from values no table measures.

Alternative considered: keep `flex_color_scheme` and `copyWith` every field we care about. Rejected —
that is strictly more code than writing the scheme, and it leaves a second, invisible source of truth
for fields nobody enumerated.

Concretely: delete `flex_color_scheme: ^8.4.0` from `pubspec.yaml:141` (and the pin comment at
137-140), delete the import at `theme_manager.dart:38`, and leave the two `'flex_color_scheme'`
entries in `tool/audit/dependency_catalog.dart` (lines 30 and 55) in place. That catalog maps
*package name → justification category* and is consulted only for packages present in `pubspec.yaml`,
so a stale entry is inert: nothing under `test/` reads `dependency_catalog.dart` against
`pubspec.yaml` in either direction (`test/tool/audit/dependency_scan_test.dart` only exercises
`renderDependencyReport` against in-memory decision rows — it asserts no catalog coverage at all).

**Scope decision requiring approver sign-off.** Neither the `flex_color_scheme` removal nor the
`AppTheme.lightTheme` deletion (below) is implied by the field report; both revert part of a
completed, approved task. They are in scope for this change because the contrast matrix cannot be
asserted over algorithmically-derived `ColorScheme` fields, and because a second complete `ThemeData`
is a second source of truth for the same reason. If the approver declines, the fallback is to keep
`flex_color_scheme` and `copyWith` the fifteen derived fields the matrix covers — more code, same
behavior — and to leave `AppTheme.lightTheme` in place with a `@Deprecated` annotation and a scan
rule banning new references. Nothing else in this design depends on which option is taken.

Three approved spec artifacts describe the integration being removed and get a one-line
"superseded by `.agents/tasks/dark-theme-overhaul`" follow-up note in the same commit, so the next
reader does not treat the removal as drift:
`.kiro/specs/ui-modernization-production-readiness/requirements.md:123` (Requirement 6.5 — already
conditional, "WHERE `flex_color_scheme` is adopted", so nothing is violated), `design.md:256`, and
`tasks.md:191-193` (task 19, marked `[x]`).

## Architecture

```
AppTheme (lib/core/theme/app_theme.dart)
  raw palette constants only — hex values, gradients, shadows. No new semantics.
  AppTheme.lightTheme (the unused second ThemeData) is DELETED.
        │
AppColorTokens.light / .dark (lib/core/theme/design_tokens.dart)   ← SINGLE SOURCE OF TRUTH
  36 fields (10 existing + 26 new), each with an explicit light and dark value
        │
DesignTokens.light / .dark  (+ spacing/radius/elevation/typography)
        │
ThemeManager._buildThemeData(Brightness)  (lib/core/theme/theme_manager.dart)
  ├─ ColorScheme written out field-by-field from tokens (the field→token table below)
  ├─ 9 existing sub-themes (appBar/card/chip/2 buttons/input/nav/divider/text) retargeted
  ├─ + 2 NEW sub-themes (dialogTheme, snackBarTheme) — absent today
  └─ extensions: [DesignTokensThemeExtension(tokens: …)]
        │
MaterialApp.router(theme:, darkTheme:, themeMode:)    (lib/main.dart)
        │                  ▲
        │                  └─ overlayStyleFor(Brightness)  (lib/core/theme/system_overlay.dart,
        │                     NEW — the one overlay-style producer; see "System chrome")
        │
Theme.of(context) ──► DesignTokens.of(context)  (reads the extension)
        │
screens + lib/core/widgets + lib/core/icons + the four *_theme_helpers.dart files
        │
        └─ EXCEPT the 7 sealed immersive screens, which read nothing from this chain
           (see "Sealed fixed-palette screens") and are held to that by scan rule 6.
```

### `ColorScheme` field → token

Every field any Material widget consults is written explicitly, because an unwritten field is not
"unset" — it is the SDK's fallback getter (see "Why `flex_color_scheme` goes away"), which is the
derivation this change exists to remove. `colors` below is `AppColorTokens` for the brightness being
built, so each row holds in **both** themes by construction.

| `ColorScheme` field | Token | Why this one |
| --- | --- | --- |
| `brightness` | the brightness being built | — |
| `primary` / `onPrimary` | `colors.accentFill` / `colors.onAccent` | `primary` is the scheme field widgets *fill* with, so it takes the content-bearing accent, not the icon accent |
| `primaryContainer` / `onPrimaryContainer` | `colors.parchment` / `colors.accentText` | Measured row `accentText \| parchment` 4.76 / 7.57 |
| `secondary` / `onSecondary` | `colors.secondary` / `colors.onAccent` | Decorative gold; nothing fills with it today |
| `tertiary` / `onTertiary` | `colors.secondary` / `colors.onAccent` | No third brand hue exists; defaulting to `secondary` is what the SDK would do anyway, stated rather than inherited |
| `surface` / `onSurface` | `colors.surface` / `colors.onSurface` | 16.86 / 13.54 |
| `onSurfaceVariant` | `colors.onSurfaceMuted` | Muted text/icon role; measured against `surfaceContainerHighest` below |
| `surfaceContainerLowest` / `surfaceContainerLow` | `colors.background` / `colors.surface` | The elevation ladder, bottom two steps |
| `surfaceContainer` / `surfaceContainerHigh` / `surfaceContainerHighest` | `colors.surfaceElevated` | The top step — dialogs, menus, snackbars, nav bar |
| `surfaceTint` | `Colors.transparent` | M3 tint-on-elevation is off in this app; `appBarTheme.surfaceTintColor` is already zeroed, and the ladder above *is* the elevation signal. Leaving it unset would make it `primary` |
| `outline` | `colors.outline` | 3.88 / 3.69 on `surface` — the whole point of the token. Unset it would be `onBackground` (`#E8E3DC` in dark) |
| `outlineVariant` | `colors.divider` | Decorative hairline, same role as `dividerTheme` |
| `error` / `onError` | `colors.error` / `colors.onAccent` | `onAccent` is `#FFFFFF` / `#1A120C`, the same polarity the error plate needs |
| `errorContainer` / `onErrorContainer` | `colors.parchment` / `colors.error` | Measured row `error \| parchment` 5.15 / 6.31 |
| `inverseSurface` / `onInverseSurface` | `colors.inverseSurface` / `colors.onInverseSurface` | The toast plate pair added for `offline_banner.dart`; 12.82 / 9.74 |
| `inversePrimary` | `colors.accentText` | The accent that is legible on `inverseSurface` |
| `scrim` | `colors.scrim` | Modal barriers already use this value |
| `shadow` | `colors.shadowColor` | Keeps `Material.shadowColor` on the same per-theme value as `AppTheme.softShadow` |

Two of those pairs are not yet in any table above and are added to the matrix as rows:
`onSurfaceVariant | surfaceContainerHighest` (i.e. `onSurfaceMuted | surfaceElevated`, **5.80 /
6.48**) and `outline | surface` (**3.88 / 3.69**) — both figures are the already-measured token rows,
re-asserted under their `ColorScheme` names so a field rewiring cannot silently escape the matrix.
Every other row lands on a pair the tables already measure.

Three rules make OS-dark and in-app-Dark identical by construction:

1. `DesignTokens.of(context)` resolves **from the `ThemeExtension`**, not from a brightness lookup.
   Today it is a bare brightness branch (`design_tokens.dart:328-331`), which is why it cannot honor
   `themeMode` inside a subtree whose `Theme` was overridden. It becomes:

   ```dart
   static DesignTokens of(BuildContext context) {
     final ext = Theme.of(context).extension<DesignTokensThemeExtension>();
     if (ext != null) return ext.tokens;
     assert(() { debugPrint('⚠️ DesignTokensThemeExtension missing — using brightness fallback'); return true; }());
     return Theme.of(context).brightness == Brightness.dark ? dark : light;
   }
   ```

   The fallback exists only for bare `MaterialApp(theme: ThemeData.light())` test harnesses. Checked:
   `ChatThemeScope` (`chat_theme.dart:119-142`) builds its subtree theme with
   `ambientTheme.copyWith(extensions: CometChatTheme.mergeThemeExtensions(...))`, and the package's
   `mergeThemeExtensions` spreads `Theme.of(context).extensions.values` first, so
   `DesignTokensThemeExtension` survives inside the chat subtree and the fallback is not hit there.
2. No widget may read the platform brightness. There are exactly **2 such reads, both in `main.dart`**
   (lines 422 and 469, both `WidgetsBinding.instance.platformDispatcher.platformBrightness`), both
   feeding `ThemeManager.onSystemBrightnessChanged`; a third is added by this change (also in
   `main.dart`, see "`main.dart` wiring"). The scan fails the build on a fourth.
3. No widget may produce its own `SystemUiOverlayStyle`. Every style comes from the single producer
   `overlayStyleFor(Brightness)` in the new `lib/core/theme/system_overlay.dart`;
   `AppBar.systemOverlayStyle` and `SystemChrome.setSystemUIOverlayStyle` are reserved to `main.dart`,
   with two documented full-bleed-media exceptions. Onboarding restores the themed style in
   `dispose()`, computed there from `themeManager`; `now_playing_screen.dart` does not restore at all
   and was left untouched by this branch (see the correction under "Flutter-side overlay style").

### Token model: extend `AppColorTokens`, don't replace it

`AppColorTokens` has `DesignTokens.of(` reached from **119 call sites across 45 files**. New roles are
added as fields on it, which keeps every existing call site compiling and keeps one token class to
reason about. The class is `const` with `required` named params and is constructed in exactly two
places (`design_tokens.dart:127` and `:167`), so adding fields is a two-site edit.

Alternative considered: a new `SksSemanticColors extends ThemeExtension` beside the existing one,
leaving `AppColorTokens` frozen. Rejected — two overlapping token classes is precisely the "second
source of truth" problem this task exists to remove, and `background`/`surface` would be defined in
both.

#### Field signatures (all additions)

The 10 existing fields are all `Color`. The additions, with their declared types:

```dart
// lib/core/theme/design_tokens.dart — added to AppColorTokens
final Color surfaceElevated;
final Color parchment, parchmentBorder, onParchment, onParchmentMuted;
final Color onBackground, onSurface, onSurfaceMuted;
final Color accentFill, onAccent, accentText, secondaryText;
final Color outline, warning, error, onBadge;
final Color inverseSurface, onInverseSurface;   // the toast/offline plate pair
final Color scrim;                        // alpha-carrying: 0x8C000000
final Color shadowColor;                  // alpha-carrying: per-theme
final Color? mediaDimArtwork;             // null in light — no dimming applied
final Color? mediaDimPhoto;               // null in light
final Color mediaControlPlate;            // alpha-carrying; SAME in both themes
final Color onMediaControl;               // bound to mediaControlPlate; SAME in both themes
final Color thumbnailPlaceholderBase;     // HSL base for per-video placeholder gradients
final List<Color> accentGradientStops;    // length 2; [0] = start, [1] = end
```

That is 26 additions on top of the 10 existing fields — **36 `AppColorTokens` fields**.
`mediaControlPlate`/`onMediaControl` are a second fixed pair in the same shape as
`parchment`/`onParchment`: a control plate that sits on *media* rather than on a theme surface does
not flip, so neither does the glyph bound to it (see "Scrim and media").
`inverseSurface`/`onInverseSurface` are a third bound pair, for the one surface in the app that is
deliberately *opposite* the page: the offline toast plate (see "Lines, icons, status").

`accentGradientStops` is a `List<Color>` rather than a `LinearGradient` so the token layer stays
pure color data and each call site keeps its own geometry (`begin`/`end`/`stops` differ per card).
`shadowColor` is a plain `Color`; `AppTheme.softShadow`/`cardShadow`/`glowShadow` keep their offset
and blur geometry and take their color from this token, so the 23 `AppTheme.softShadow` references
need no change at the call site.

`DesignTokensThemeExtension.copyWith` and `lerp` (`theme_manager.dart:95-108`) are **unchanged**: the
extension holds one `DesignTokens` value, `copyWith` swaps that value wholesale, and `lerp`'s
`t < 0.5` snap is correct for discrete role tokens and is in any case never exercised because
`themeAnimationDuration: Duration.zero` (`main.dart:540`) removes the transition entirely.

`AppTheme.lightTheme` (`app_theme.dart:158`) is **deleted**. It is a complete second `ThemeData` —
the same invisible second source of truth cited above for rejecting `flex_color_scheme` — and it has
no live reference in `lib/` (the nine hits are doc comments). Two test groups reference it and are
rewritten: `test/core/theme/text_contrast_test.dart:90-93`'s "legacy" group is deleted, since
`ThemeManager`'s light `ThemeData` is asserted by the same file's other group; and
`test/core/theme/theme_manager_test.dart:105-106`'s "shape parity" group inlines the expected radius
/ elevation / padding constants it currently reads off `legacy`.

### The four helper files

`content_screens_theme_helpers.dart`, `auth_theme_helpers.dart`, `profile_theme_helpers.dart` and
`chat/theme/chat_theme.dart` keep their function names — ~200 call sites — but their bodies are
reimplemented as pure token lookups, deleting their own
`Theme.of(context).brightness == Brightness.dark ? … : …` branches (**18 of the 55
`Theme.of(context).brightness` occurrences in `lib/`**: content_screens 5, profile 5, chat 5, auth 3).
E.g. `contentTextPrimary(context)` becomes `DesignTokens.of(context).colors.onSurface`. Three new
helpers join them in `content_screens_theme_helpers.dart` (promoted to the shared panel helper file):

```dart
Color parchmentPanel(BuildContext context)   => DesignTokens.of(context).colors.parchment;
Color onParchmentText(BuildContext context)  => DesignTokens.of(context).colors.onParchment;
Color onParchmentMuted(BuildContext context) => DesignTokens.of(context).colors.onParchmentMuted;
```

## The color contract

Values are the `AppColorTokens` field values. Ratios are WCAG 2.x, computed with the same formula as
`contrast_ratio.dart` (`relativeLuminance` with the 0.03928 threshold, `(L1+0.05)/(L2+0.05)`) and
asserted by the matrix test in "Testability". Targets: **body text ≥ 4.5:1 against its actual
background; large text (≥18.66px bold / ≥24px regular) and non-text UI that identifies a control
≥ 3:1.** Purely decorative hairlines, brand gradients with no content on them, and surface-to-surface
elevation steps are exempt under WCAG 1.4.11 and are marked `decor`.

### Surfaces and canvas

| Token | Light | Dark | Role |
| --- | --- | --- | --- |
| `background` | `#FEFAF4` | `#151210` | Scaffold / app-bar canvas |
| `surface` | `#FFFFFF` | `#1E1A17` | Cards, list items, sheets |
| `surfaceElevated` *(new)* | `#F7F1E8` | `#262120` | Dialogs, bottom nav, menus, snackbars — the top elevation step |
| `parchment` *(new)* | `#FFF3E8` | `#2A2521` | Fixed warm inset panel: quote card, vision/mission/values bodies, avatar discs, chips |
| `parchmentBorder` *(new)* | `#EDD5BC` | `#3A332C` | Border of the above |
| `inputFillColor` | `#FDF6EE` | `#1A1715` | Filled text fields |

Elevation in dark is the lightness step, not a border: `#151210` → `#1E1A17` → `#262120` (1.08:1 and
1.09:1, `decor`). The dark canvas is a warm near-black (R>G>B) in the lightness band the brief
specified; the hue is kept warm rather than the neutral-violet `#17141A` because every brand accent
in this app is terracotta/gold and a violet-leaning canvas makes them read dirty.

### Content on surfaces

| Foreground | Background | Light | Dark | Target |
| --- | --- | --- | --- | --- |
| `onBackground` `#2C1810` / `#E8E3DC` | `background` | **16.22** | **14.61** | 4.5 |
| `onSurface` `#2C1810` / `#E8E3DC` | `surface` | **16.86** | **13.54** | 4.5 |
| `onSurface` | `surfaceElevated` | **15.02** | **12.46** | 4.5 |
| `onSurface` | `inputFillColor` | **15.73** | **13.97** | 4.5 |
| `onSurfaceMuted` `#6E5A4A` / `#ADA49A` | `background` | **6.26** | **7.60** | 4.5 |
| `onSurfaceMuted` | `surface` | **6.51** | **7.04** | 4.5 |
| `onSurfaceMuted` | `surfaceElevated` | **5.80** | **6.48** | 4.5 |
| `onSurfaceMuted` | `inputFillColor` | **6.08** | **7.27** | 4.5 |
| `error` | `inputFillColor` | **5.25** | **7.42** | 4.5 |
| `accentText` | `inputFillColor` | **4.85** | **8.90** | 4.5 |
| `secondaryText` | `inputFillColor` | **5.02** | **8.88** | 4.5 |

The last three rows exist because `inputDecorationTheme` is a *text* background, not just a fill:
a `TextField` renders `errorText` (pinned to `colors.error` via `InputDecorationTheme.errorStyle`)
and this app also puts accent/link labels inside filled containers. All three clear the floor, so
the rows are completeness rather than a fix — but the matrix test needs them, because
`errorStyle` on `inputFillColor` is a pair the `inputDecorationTheme` change creates.

`onSurfaceMuted` light is `#6E5A4A`, a small darkening of today's `AppTheme.textSecondary` (`#8B6B4E`,
4.87:1 on white, **4.46:1 on parchment — the actual failure**) and of `textCaption` (`#806B5B`,
5.03:1 on white, 4.61:1 on parchment — passing). `textCaption` is retired for **role consolidation**,
not for contrast: two muted-text roles with no rule distinguishing them is how
`bodyMedium`-on-`tagBg` happened in the first place.

### Parchment panel (the defect class, closed)

The invariant: **a fixed-background panel carries its own bound text tokens.** `parchment` is a real
token with light *and* dark values, and `onParchment`/`onParchmentMuted` are the only text colors
permitted inside it.

| Foreground | Background | Light | Dark | Target |
| --- | --- | --- | --- | --- |
| `onParchment` `#2C1810` / `#E8E3DC` | `parchment` | **15.45** | **11.88** | 4.5 |
| `onParchmentMuted` `#6E5A4A` / `#BFB4A8` | `parchment` | **5.97** | **7.44** | 4.5 |
| `accentText` | `parchment` | **4.76** | **7.57** | 4.5 |
| `secondaryText` | `parchment` | **4.93** | **7.55** | 4.5 |
| `success` | `parchment` | **4.70** | **6.77** | 4.5 |
| `warning` | `parchment` | **5.50** | **7.58** | 4.5 |
| `error` | `parchment` | **5.15** | **6.31** | 4.5 |
| `outline` | `parchment` | **3.56** | **3.23** | 3.0 |
| `parchmentBorder` | `parchment` | 1.30 `decor` | 1.22 `decor` | — |
| `parchment` | `surface` | 1.09 `decor` | 1.14 `decor` | — |
| `parchment` | `background` | 1.05 `decor` | 1.23 `decor` | — |

Compare with today: `textTheme.bodyMedium` on `tagBg` is 4.46:1 in light and **1.86:1** in dark;
`_appTextPrimary` on `tagBg` is 15.45:1 in light and **1.06:1** in dark.

### Accent, brand, and content on accent

| Token | Light | Dark | Notes |
| --- | --- | --- | --- |
| `primary` | `#C4622D` | `#D98250` | Brand accent for icons/strokes/non-text. Dark is desaturated and lightened |
| `accentFill` *(new)* | `#AA5527` | `#D98250` | Filled buttons, icon tiles, FABs — anything with content on it |
| `onAccent` *(new)* | `#FFFFFF` | `#1A120C` | The only legal foreground on `accentFill`/`accentGradientStops` |
| `accentText` *(new)* | `#AA5527` | `#EBA978` | Accent used *as text*: outlined-button labels, links, chip labels |
| `secondary` (gold) | `#D4A017` | `#D7B268` | Decorative rules/gradients only |
| `secondaryText` *(new)* | `#856608` | `#D7B268` | Gold used as text or as a meaningful icon |
| `accentGradientStops` *(new)* | `#AA5527`→`#B85C25` | `#D98250`→`#C2703F` | Content-bearing gradient (value tiles, headers) |
| `goldGradient` (`AppTheme`) | `#D4A017`→`#EDBB35` | `#B98E3C`→`#D7B268` | `decor` — 2px rules, no content |

| Foreground | Background | Light | Dark | Target |
| --- | --- | --- | --- | --- |
| `onAccent` | `accentFill` | **5.20** | **6.39** | 4.5 |
| `onAccent` | `accentGradientStops`, **worst-case stop for `onAccent`** | **4.57** (`#B85C25`) | **5.00** (`#C2703F`) | 4.5 |
| `accentText` | `background` | **5.00** | **9.31** | 4.5 |
| `accentText` | `surface` | **5.20** | **8.62** | 4.5 |
| `accentText` | `surfaceElevated` | **4.63** | **7.93** | 4.5 |
| `accentText` | `parchment` | **4.76** | **7.57** | 4.5 |
| `primary` (icon) | `background` | **3.93** | **6.45** | 3.0 |
| `primary` (icon) | `surface` | **4.09** | **5.97** | 3.0 |
| `primary` (icon) | `surfaceElevated` | **3.64** | **5.50** | 3.0 |
| `primary` (icon) | `parchment` | **3.75** | **5.24** | 3.0 |
| `secondaryText` | `background` | **5.18** | **9.29** | 4.5 |
| `secondaryText` | `surface` | **5.38** | **8.60** | 4.5 |
| `secondaryText` | `surfaceElevated` | **4.79** | **7.92** | 4.5 |
| `secondary` (2px rule) | `surface` | 2.38 `decor` | 8.60 `decor` | — |

The gradient row is labelled **worst-case stop for `onAccent`**, not "darkest stop": in light the
worst case is the *lighter* stop `#B85C25` (4.57, vs 5.20 on `#AA5527`), in dark it is the *darker*
stop `#C2703F` (5.00, vs 6.39 on `#D98250`), because `onAccent` itself flips from white to near-black.

This closes the deferred finding recorded at `theme_manager.dart:384-394`: white on `primary`
`#C4622D` is 4.09:1, below the floor for a 15px/w600 button label. `accentFill` light (`#AA5527`) with
white is 5.20:1. In dark the filled button becomes a soft terracotta plate with a near-black label
(6.39:1) — the standard Material-3 dark treatment and the calmest option available, since white on
any accent light enough to read as "accent" on a dark canvas cannot clear 4.5:1 (white on `#D98250`
is 2.89:1).

### Lines, icons, status

| Token | Light | Dark |
| --- | --- | --- |
| `divider` | `#E8DDD0` | `#2C2622` |
| `outline` *(new)* | `#8E7F6D` | `#7D7268` |
| `selectedIconColor` | `#C4622D` | `#D7B268` |
| `unselectedIconColor` | `#6E5A4A` | `#ADA49A` |
| `success` | `#2E7D32` | `#6FBF73` |
| `warning` *(new)* | `#8F5600` | `#E0B050` |
| `error` *(new)* | `#C62828` | `#F08C7A` |
| `badge` | `#C62828` | `#F08C7A` |
| `onBadge` *(new)* | `#FFFFFF` | `#1A120C` |
| `inverseSurface` *(new)* | `#323232` | `#3A332C` |
| `onInverseSurface` *(new)* | `#FFFFFF` | `#E8E3DC` |

| Foreground | Background | Light | Dark | Target |
| --- | --- | --- | --- | --- |
| `divider` | `surface` | 1.34 `decor` | 1.16 `decor` | — |
| `divider` | `background` | 1.29 `decor` | 1.25 `decor` | — |
| `outline` | `background` | **3.74** | **3.98** | 3.0 |
| `outline` | `surface` | **3.88** | **3.69** | 3.0 |
| `outline` | `surfaceElevated` | **3.46** | **3.39** | 3.0 |
| `outline` | `inputFillColor` | **3.62** | **3.80** | 3.0 |
| `selectedIconColor` | `background` | **3.93** | **9.29** | 3.0 |
| `selectedIconColor` | `surface` | **4.09** | **8.60** | 3.0 |
| `selectedIconColor` | `surfaceElevated` | **3.64** | **7.92** | 3.0 |
| `unselectedIconColor` | `background` | **6.26** | **7.60** | 3.0 |
| `unselectedIconColor` | `surface` | **6.51** | **7.04** | 3.0 |
| `unselectedIconColor` | `surfaceElevated` | **5.80** | **6.48** | 3.0 |
| `success` | `background` | **4.93** | **8.33** | 4.5 |
| `success` | `surface` | **5.13** | **7.71** | 4.5 |
| `success` | `surfaceElevated` | **4.57** | **7.10** | 4.5 |
| `warning` | `background` | **5.77** | **9.32** | 4.5 |
| `warning` | `surface` | **6.00** | **8.64** | 4.5 |
| `warning` | `surfaceElevated` | **5.34** | **7.95** | 4.5 |
| `error` | `background` | **5.41** | **7.76** | 4.5 |
| `error` | `surface` | **5.62** | **7.19** | 4.5 |
| `error` | `surfaceElevated` | **5.01** | **6.62** | 4.5 |
| `onBadge` | `badge` | **5.62** | **7.69** | 4.5 |
| `onInverseSurface` | `inverseSurface` | **12.82** | **9.74** | 4.5 |

**`inverseSurface`/`onInverseSurface` is the toast plate pair**, and the only token pair whose
*point* is to be the opposite polarity of the page. It exists for `offline_banner.dart`, which paints
a fixed dark `#FF323232` plate with white body text and icon in the light theme — deliberately, the
way a Material snackbar does, so a transient connectivity message reads as an overlay and not as
page content. Routing it to `surfaceElevated` would make the banner cream-on-cream in light
(`#F7F1E8` on `#FEFAF4`, 1.12:1) and invisible; so the plate keeps its role and gains a bound
foreground. Light holds today's exact `#323232` and `#FFFFFF`, so **zero light pixels move**; dark
steps it down to `#3A332C` — one notch above `parchmentBorder`, still clearly above the `#1E1A17`
surface it floats over (1.39:1) but no longer a light-theme plate on a dark page — with the body text
on the standard off-white `#E8E3DC`. The Retry chip inside the banner is a *filled accent* plate, so
it takes `accentFill` + `onAccent` (**5.20 / 6.39**, already measured) rather than anything from the
status group; the banner is not a `warning`-colored bar, and "tokenize (`warning` token)" in the
migration queue is restated accordingly. `warning` keeps its consumers elsewhere in the mechanical
pass, and they are all **foreground** uses, which is why it needs no on-color: the
`Colors.orange`/`Colors.amber` streak glyphs in `meditation_journey_page.dart` (`:355`, `:359`,
`:998`, `:1003`) and `meditation_history_page.dart` (`:645`, `:654`) become `colors.warning` on
`surface`, and the `backgroundColor: Colors.orange` snackbars (`ringtone_settings_page.dart:138`,
`:329`; `meditation_timer_page.dart:549`, `:561`, `:747`; `meditation_history_page.dart:126`, `:143`)
drop their `backgroundColor` entirely and take the new `snackBarTheme` plate (`surfaceElevated` with
`onSurface` text, 15.02 / 12.46), carrying their severity in a leading `colors.warning` icon instead
of in the bar's fill. A colored plate with no measured on-color is exactly the shape this finding
caught in `offline_banner.dart`; it is not reintroduced six files over.

The nav-icon and status rows are measured against **`surfaceElevated`** because that is where this
design *moves* the bottom navigation bar, dialogs and snackbars. That move is three concrete edits
plus two new sub-themes, specified here rather than implied:

| Site | Now | After |
| --- | --- | --- |
| `theme_manager.dart:478` (`bottomNavigationBarTheme.backgroundColor`) | `colors.surface` | `colors.surfaceElevated` |
| `main_scaffold.dart:368` (nav-bar seam `Container`) | `colors.surface` | `colors.surfaceElevated` |
| `main_scaffold.dart:380` (nav-bar background `Container`) | `colors.surface` | `colors.surfaceElevated` |
| `theme_manager.dart` — new `dialogTheme` | *absent* | `DialogThemeData(backgroundColor: colors.surfaceElevated, titleTextStyle: …onSurface, contentTextStyle: …onSurface)` |
| `theme_manager.dart` — new `snackBarTheme` | *absent* | `SnackBarThemeData(backgroundColor: colors.surfaceElevated, contentTextStyle: …onSurface, actionTextColor: colors.accentText)` |

`theme_manager.dart` declares nine sub-themes today (`textTheme`, `appBarTheme`, `cardTheme`,
`elevatedButtonTheme`, `outlinedButtonTheme`, `inputDecorationTheme`, `bottomNavigationBarTheme`,
`dividerTheme`, `chipTheme`) — so `dialogTheme` and `snackBarTheme` are **additions**, not
retargets, and without them `Dialog`/`SnackBar` fall back to `ColorScheme`-derived surfaces that no
row in this document measures. All five sites land on pairs already measured above
(`onSurface | surfaceElevated` 15.02 / 12.46; `accentText | surfaceElevated` 4.63 / 7.93), so this
is a specification gap being closed, not a contrast gap.

`divider` stays a decorative hairline (it separates list rows; it never identifies a control), and in
dark it is deliberately barely above the surface it sits on — `#2C2622` is roughly a 5% warm lift
over `#1E1A17`, where today's `#3A3028` out-weighs the surface step itself — and that is what removes
the "outlined boxes" look. `outline` is the new token for anything a user must see to operate:
text-field borders, radio/checkbox rings, focus rings, toggle tracks, and the border of a card whose
only tap affordance is that border. `badge` moves off iOS red `#FF3B30` (white on it is 3.55:1) onto
the `error` value.

**Elevation steps (all `decor`):** `background`↔`surface` 1.04 / 1.08; `surface`↔`surfaceElevated`
1.12 / 1.09; `surface`↔`parchment` 1.09 / 1.14.

The matrix test asserts **every row in the four tables above, plus the three elevation steps, the
six scrim rows, the five `mediaDim` rows, the two media-control rows, the accent-tint rows at the
0.10 cap including the nested tint-over-tint pair, and the two `ColorScheme`-named rows** from
"Scrim and media", "Per-card accent hues" and "`ColorScheme` field → token". No headline count is
stated here on purpose:
the test enumerates the pairs it asserts and writes the total into `contrast-dump.md`, so the count
cannot drift away from the thing it is counting.

### Exactly what changes in the light theme — token values

The brief requires light to stay visually equivalent apart from contrast fixes. These are the only
light *token* values that move, and each moves because it failed a measured threshold. This list is
the allowlist asserted by the light-palette golden test.

| Role | Old light | New light | Reason |
| --- | --- | --- | --- |
| body/caption secondary text | `#8B6B4E` (`textSecondary`), `#806B5B` (`textCaption`) | `#6E5A4A` (`onSurfaceMuted`) | `textSecondary` is 4.46:1 on `parchment`, under the floor; the two roles consolidate into one token |
| filled-button fill | `#C4622D` (`primary`) | `#AA5527` (`accentFill`) | white label was 4.09:1 — the finding deferred in `theme_manager.dart` |
| accent gradient under content | `#C4622D`→`#E07840` | `#AA5527`→`#B85C25` | white on the light stop was 3.03:1 |
| unselected nav icon | `#8B6B4E` | `#6E5A4A` (`unselectedIconColor`) | follows the muted-text change; 4.87 → 6.51 |
| gold as text/icon | `#D4A017` | `#856608` (`secondaryText`) | 2.38:1 on white. `secondary` `#D4A017` is unchanged for the decorative rules |
| unread badge | `#FF3B30` | `#C62828` (`error`) | white count was 3.55:1 |
| status green | `#388E3C` | `#2E7D32` | 4.12:1 on white, under the floor |
| control borders | `#E8DDD0` (`softGray`) on inputs/radios | `#8E7F6D` (`outline`) | 1.34:1 on `surface` — the field border was effectively invisible |

Everything else in light — `background`, `surface`, `parchment`, `parchmentBorder`, `divider`,
`onBackground`/`onSurface`/`onParchment`, `primary` as an icon color, `inputFillColor`, the gold
decorative gradient — keeps its current hex. (`surfaceElevated` is the name used throughout; "surface
variant" in the brief's vocabulary maps to it.)

### Exactly what changes in the light theme — widget fills

Separately from the token values above, consolidating ~10 bespoke near-cream widget fills onto two
tokens moves some light pixels. Those fills are *not* contrast failures; they change because keeping
ten hand-mixed creams is what made the contract unenforceable. Each is listed with the luminance
delta so the shift is judgeable, and this table is the second half of the golden-test allowlist.

| Site | Old light | New light | ΔL | Ratio old↔new |
| --- | --- | --- | --- | --- |
| `home_page.dart:783-785` quote wash (`0xEE/0xCC/0x44` over `F5EDE2`) | `#F5EDE2` | `parchment` `#FFF3E8` | 0.057 | 1.063 |
| `home_page.dart:861-863` quote card gradient | `#F5EDE2`, `#F8F2EA`, `#F0EAE4` | `parchment` `#FFF3E8` (flat) | 0.057 / 0.018 / 0.082 | 1.063 / 1.019 / 1.093 |
| `home_page.dart:1454` event card | `#FFF8F0` | `parchment` | 0.035 | 1.036 |
| `home_page.dart:1061` gathering gradient | `#FFF8EE`→`#FFF3DC` | `parchment` (flat) | 0.034 / 0.007 | 1.035 / 1.007 |
| `home_page.dart:1258` `_buildEventRow` divider (`#EDD5BC` @ 0.50) | `#EDD5BC` | `parchmentBorder` `#EDD5BC` | 0.000 | 1.000 (identical) |
| `profile_screen.dart:299` stat chip | `#FFF3E0` | `parchment` | 0.004 | 1.005 |
| `profile_screen.dart:308` teal stat chip **fill** | `#E0F2F1` | `surfaceElevated` `#F7F1E8` | 0.028 | 1.031 |
| `profile_screen.dart:311` teal stat chip **`valueColor`** (text) | `#00897B` | `success` `#2E7D32` | 0.038 | 1.188 |

The `:311` row is split out because it is a **text** change, not a fill change, and it is the one
visible hue move in light mode in this table: the meditation-time value goes from teal to the app's
`success` green. It is listed in the allowlist on its own line so the golden test names it. The new
value is the already-measured `success | surfaceElevated` row (**4.57**); the old teal was **3.73**
against the `#E0F2F1` chip it was paired with and **4.32** on `surface`, so this is a contrast fix as
well as a consolidation — teal is not a role in this palette, and `success` is the only green the
token set defines.

The one deliberate decision left in that table: **the quote card moves off `beige` `#F5EDE2`** (the
largest shift, ΔL 0.057, a 6% warm lift) because its text must be bound to `onParchment` and
`parchment` is the token that carries that binding. The alternative — giving `parchment` the
`#F5EDE2` light value where the quote card uses it — was rejected because it reintroduces a per-site
value under a token name.

Three rows that revision 2 listed here are **gone**, and the reasons matter:

* `home_page.dart:1783` `bgColor: Color(0xFFFFF3EE)` and `:1793` `bgColor: Color(0xFFFAF4FF)` are
  arguments to `PlaylistConfig.bgColor`, and **that field is never read** — `grep -rn 'bgColor' lib`
  returns only the field declaration (`youtube_playlist_section.dart:37`), the constructor parameter
  (`:45`) and the three call sites; no `cfg.bgColor` exists anywhere. The field is dead data. It is
  **retained** rather than deleted (deleting a `required` field would force an edit to the sealed
  `kalpataru_page.dart:1941-1948`, which is the third call site — see "Per-card accent hues"), and it
  stays unread, so these two arguments move **zero** pixels in either theme whichever way it goes.
  The "lavender card loses its hue" decision revision 2 argued for was therefore a decision about a
  color that has never been painted.
* `chakra_landing_page.dart:366` belongs to a sealed screen (below) and is not touched.

### Scrim and media

| Token | Light | Dark | Role |
| --- | --- | --- | --- |
| `scrim` *(new)* | `#000000` @ 0.55 | `#000000` @ 0.55 | Modal barriers, and the strong end of any text-over-image gradient |
| `mediaDimArtwork` *(new)* | `null` | `#A79F96` | `BlendMode.modulate` multiplier for **opaque brand artwork** (the no-alpha icon PNGs) |
| `mediaDimPhoto` *(new)* | `null` | `#C2BAB0` | `BlendMode.modulate` multiplier for **photographic** media |
| `mediaControlPlate` *(new)* | `#FFFFFF` @ 0.92 | `#FFFFFF` @ 0.92 | Play/pause discs that sit **on media**, not on a theme surface |
| `onMediaControl` *(new)* | `#AA5527` | `#AA5527` | The only legal glyph color on `mediaControlPlate` |
| `thumbnailPlaceholderBase` *(new)* | `#C4622D` | `#3A2A22` | HSL base the per-video placeholder gradient is derived from |
| `shadowColor` *(new)* | `#8B6B4E` @ 0.10 | `#000000` @ 0.45 | `AppTheme.softShadow`/`cardShadow`/`glowShadow` color per theme |

`mediaControlPlate`/`onMediaControl` are **identical in both themes, deliberately**, and they are the
second instance of the parchment invariant: the plate's background is a photo, so it cannot flip, so
a flipping glyph color on it would be the same defect class the parchment pair exists to prevent.
Measured against the worst-case plate (white@0.92 composited over a black thumbnail pixel,
`#EBEBEB`) and over a blown-out white one (`#FFFFFF`):

| Foreground | Background | Ratio | Target |
| --- | --- | --- | --- |
| `onMediaControl` `#AA5527` | plate over `#000000` → `#EBEBEB` | **4.36** | 3.0 (26px icon) |
| `onMediaControl` `#AA5527` | plate over `#FFFFFF` → `#FFFFFF` | **5.20** | 3.0 |

Routing that disc to `surfaceElevated` — which an earlier draft did — would paint a `#262120` disc
over a photo in dark mode and put a `#D98250` glyph on it at **2.43:1**. That is why the pair is
fixed instead of themed.

`thumbnailPlaceholderBase` exists because `youtube_playlist_section.dart`'s
`_buildVideoCard` derives a per-video gradient by HSL-rotating a base hue
(`HSLColor.fromColor(...)`, hue ± 20°, lightness − 0.1) as a placeholder behind the network
thumbnail. Rotating a *light* terracotta in dark mode produces exactly the bright blocks the field
report complained about, so the base itself is a token pair: light keeps today's saturated
`#C4622D`, dark uses the warm dark `#3A2A22` (L 0.034), which rotates into muted dark tints. The
gradient is `decor` — it is behind an image, under the bottom vignette, and the only content on it
is the measured `mediaControlPlate` disc and the YouTube badge (white on `Colors.red.shade700`
`#D32F2F` = **4.98:1**, a third-party brand mark that stays fixed in both themes with a
line-level scan suppression).

`scrim` is the same value in both themes because the thing it has to beat is the *image*, not the
theme. 0.55 is the alpha that holds up against the worst case. The underlying image pixels are stated
explicitly so the matrix test can assert these rows: **worst case is taken as `#FFFFFF` (blown
highlight), `#C8C2BA` (bright warm region) and `#767270` (mid-tone)**. White text over
`#000000`@0.55 composited on those pixels gives **4.74:1**, **7.18:1** and **12.57:1**. Lower alphas
fail: at 0.35 the same three give **2.43:1**, **4.03:1** and 8.78:1. Text must therefore sit inside
the gradient's full-strength band (see `mediaScrim` below, which confines the text to the first 45%
of the gradient's travel).

#### Why there are two media-dim tokens, and the ceiling rule

The quick-action discs are the "very bright rings" complaint: three of the four artwork PNGs are
colortype 2 (no alpha), so their baked `#FFFFFF` plate fills the whole 80×80 disc at **18.65:1**
against the dark canvas. `BlendMode.modulate` multiplies every channel, so dimming the plate also
dims the illustration's ink, and the two constraints pull against each other:

| `mediaDim` | plate | plate L | ink `#C4622D`→ | **ink vs plate** | plate vs `background` | plate vs `parchment` |
| --- | --- | --- | --- | --- | --- | --- |
| none (today) | `#FFFFFF` | 1.000 | `#C4622D` | 4.09 | 18.65 | 15.16 |
| `#C2BAB0` | `#C2BAB0` | 0.497 | `#95471F` | 3.42 | 9.72 | 7.90 |
| **`#A79F96`** | **`#A79F96`** | **0.352** | **`#803D1A`** | **3.09** | **7.14** | **5.81** |
| `#948C84` | `#948C84` | 0.267 | `#723617` | **2.81** ✗ | 5.63 | 4.58 |
| `#8A8178` | `#8A8178` | 0.225 | `#6A3215` | **2.64** ✗ | 4.88 | 3.97 |

The review asked for a ceiling of "≤3:1 against the panel it sits on", which would need a multiplier
near `#776F68` — at which point the icon's own ink sits at **2.37:1 against its plate** and the
quick-action glyph stops being identifiable, failing WCAG 1.4.11 for a control. (The review's
arithmetic for that suggestion does not reproduce: it gives `#8A8178` as "2.9:1 on dark parchment and
3.6:1 on background"; recomputed with the same formula those are **3.97** and **4.88**.)

So the rule is stated two-sided, and the binding constraint is the icon, not the panel:

> **Dimmed opaque artwork must keep ≥3:1 between its principal ink and its own plate, and must bring
> the plate's relative luminance to ≤0.40 (from 1.0 undimmed).** `mediaDimArtwork` `#A79F96` gives
> ink-vs-plate **3.09:1** and plate L **0.352** — a 65% luminance reduction on the thing the field
> report called too bright, with the glyph still identifiable.

Photographic media has no ink/plate relationship and is usually behind a scrim already, so dimming it
to L 0.352 only makes photos murky. `mediaDimPhoto` `#C2BAB0` (plate L **0.497**) is the photo value;
white text over `scrim` on a `mediaDimPhoto`-dimmed white highlight is **7.54:1** (vs 4.74:1
undimmed), so the scrim target is met with margin in dark.

Both dim tokens are listed in the matrix test like any other pair: the assertions are
`ink-vs-plate ≥ 3.0`, `L(plate) ≤ 0.40` for artwork, and `white-on-scrim-over-dimmed-white ≥ 4.5`
for photo.

The proper fix remains re-exporting the three PNGs with a real alpha channel, which would let the
disc be `parchment` and the ink be `accentText` (**7.57:1** in dark) and let `dimmedInDark` be dropped
for those files. It stays **backlogged**: they are brand assets guarded by
`test/audit/protected_asset_preservation_test.dart`, a chroma-key of the baked white would eat white
pixels inside the illustration and leave fringing, and it needs whoever owns the source art.
`mediaDimArtwork` is the mechanical treatment that works without the source files, and swapping it
out later is strictly additive.

## Re-expressing the broken screens

### `lib/features/home/home_page.dart`

| What | Now | After |
| --- | --- | --- |
| `_buildInfoCard` card fill | `_surface(context)` | unchanged (`colors.surface`) |
| `_buildInfoCard` card border | `AppTheme.tagBorder` | `colors.parchmentBorder` |
| `_buildInfoCard` inset panel (`:1885`) | `AppTheme.tagBg` | `colors.parchment` |
| `_buildInfoCard` body text (`:1893-1896`) | `textTheme.bodyMedium?.copyWith(height: 1.7, letterSpacing: 0.2)` (color flips) | `textTheme.bodyMedium?.copyWith(height: 1.7, letterSpacing: 0.2, color: colors.onParchmentMuted)` — the two typography properties are preserved |
| `_buildInfoCard` title | `AppTheme.primary` | `colors.accentText` |
| `_buildOurValues` panel (`:1966`) | `AppTheme.tagBg` | `colors.parchment` |
| `_buildValueItem` label (`:2012`) | `_appTextPrimary(context)` on `tagBg` | `colors.onParchment` |
| `_buildValueItem` icon tile (`:2000`) | `AppTheme.primaryGradient` + `Colors.white` | `colors.accentGradientStops` + `colors.onAccent` |
| `_buildDailyQuoteCard` wash (`:783-785`) | fixed `0xEE/0xCC/0x44 F5EDE2` → transparent | `colors.parchment` at the same alphas |
| `_buildDailyQuoteCard` gradient (`:861-863`) | `#F5EDE2`/`#F8F2EA`/`#F0EAE4`, dark-branched to `null` | `colors.parchment` flat, both themes, no branch |
| `_buildDailyQuoteCard` hero image | `Image.asset` raw | wrapped in `dimmedInDark(..., photo: true)` |
| quote mark + `_QuoteRotatorWidget` | `AppTheme.primary`@0.6 / `_appTextPrimary` | `colors.accentText` at **full alpha** / `colors.onParchment` |
| quick-action disc (`_buildQuickAction`, `:641` fill / `:643` border) | `AppTheme.tagBg` + `tagBorder` | `colors.parchment` + `colors.parchmentBorder` |
| quick-action artwork | `Image.asset` raw | `dimmedInDark(context, Image.asset(...))` |
| quick-action label | `_appTextPrimary` (on canvas) | `colors.onBackground` |
| `_appTextPrimary` / `_surface` helpers (`:46-49`) | brightness branches | **deleted**; call sites read `colors.*` |
| event / gathering card fills (`:1454`, `:1061`) | `#FFF8F0`, `#FFF8EE→#FFF3DC` | `colors.parchment` — see the light-fill table |
| days-left chip fill (`:1318`) / border (`:1323`) | `isVeryClose ? AppTheme.primary`@0.12 `: AppTheme.tagBg` / `primary`@0.30 `: tagBorder` | `isVeryClose ? colors.primary`@**0.10** `: colors.parchment` / `colors.primary`@0.30 `: colors.parchmentBorder` — the tint alpha drops to the cap (see "Per-card accent hues") |
| days-left chip label (`:1326-1334`, 11px bold) | `isVeryClose ? AppTheme.primary : _appTextSecondary(context)` — accent used **as text** on an accent tint, **3.53** light (3.62 on the capped 0.10 tint), under the 4.5 floor | `isVeryClose ? colors.accentText : colors.onParchmentMuted` — **4.60 / 7.48** on the 0.10 tint and **5.97 / 7.44** on `parchment`, both already-measured rows |
| `_buildWallpaperSettings` card fill (`:1566`) and its text (`:1610`, `:1621`) | `Theme.of(context).brightness == dark ? _surface(context) : AppTheme.tagBg` + `_appTextPrimary`/`_appTextSecondary` | `colors.parchment`, **branch deleted**; the two text children become `colors.onParchment` / `colors.onParchmentMuted` |
| `_buildDailyReminders` card fill (`:1677`) and its text (`:1721`, `:1732`) | the same brightness branch + the same two helpers | the same: `colors.parchment` + `colors.onParchment` / `colors.onParchmentMuted` |
| `_buildEventRow` divider (`:1258`) | `Color(0xFFEDD5BC)` @ 0.50 | `colors.parchmentBorder` @ 0.50 |
| `_buildEventRow` hue (`:1273`, `:1284`, `:1287`) | `event.color` @ 0.12 fill, @ 0.30 ring | mechanism unchanged; the hue is a **validated backend value** and the tint composites over `colors.surface` — `decor` (see "Per-card accent hues") |
| the 10 `AppTheme.tagBorder` card borders (`:643`, `:972`, `:1179`, `:1228`, `:1323`, `:1456`, `:1568`, `:1679`, `:1832`, `:1911`) | fixed `#EDD5BC` | `colors.parchmentBorder` where the border edges a parchment panel, `colors.divider` where it is a list rule (`:1228`'s `Divider`) |

Those five rows close the file's `AppTheme.tagBg` set: `grep -n 'AppTheme.tagBg'
lib/features/home/home_page.dart` returns exactly six sites — `:641`, `:1318`, `:1566`, `:1677`,
`:1885`, `:1966` — and all six now have a destination, which matters because rule 1 bans the
constant and rule 3 bans the `:1564`/`:1675` brightness branches two of them sit in, so none of them
can be left to the implementer's taste. **No new light-fill allowlist row is needed for the three
fills**: `AppTheme.tagBg` and `parchment` are both `#FFF3E8` in light, so the light pixels are
byte-identical and only the dark side (and the `:1318` chip's tint alpha and label color) moves.

`dimmedInDark` is a **new** free function in `lib/core/widgets/app_image.dart`, beside the equally new
`mediaScrim` defined further below; neither exists in the file today:

```dart
/// `photo: true` selects the lighter photographic multiplier; the default is
/// the artwork multiplier (see "Why there are two media-dim tokens").
Widget dimmedInDark(BuildContext context, Widget child, {bool photo = false}) {
  final AppColorTokens c = DesignTokens.of(context).colors;
  final Color? dim = photo ? c.mediaDimPhoto : c.mediaDimArtwork;
  return dim == null
      ? child
      : ColorFiltered(colorFilter: ColorFilter.mode(dim, BlendMode.modulate), child: child);
}
```

Two edge cases in that table need their own arithmetic, because the quote text sits on a
*translucent* panel over a photo rather than on a flat token. Both are computed against the stated
worst-case underlying pixels — **`#000000`, `#FFFFFF` and `#C8C2BA`** — with the dark figures taken
after `mediaDimPhoto` has been applied to the photo:

* The quote block is laid out in the wash's `0xEE` (0.933) / `0xCC` (0.80) band; the existing
  `right: 160` (`:798`) keeps it clear of Guruji. `onParchment` over `parchment` at those alphas
  measures: light **13.34** / **15.56** / **15.02** at 0.933 and **9.63** / **15.69** / **14.11** at
  0.80; dark **12.22** / **10.36** / **10.82** at 0.933 and **12.97** / **7.66** / **8.78** at 0.80.
  Worst case **7.66:1**, so the card is safe without changing its layout.
* The 36px opening quote glyph was `primary` at 0.6 alpha. Composited it is `#D89A75` over the
  `#F5EDE2` the card actually paints — **2.06:1** — or `#DC9C78` over `parchment` `#FFF3E8`
  (**2.12:1**), below even the 3:1 large-text floor either way. It goes to full-alpha `accentText`
  (**4.76:1** light, **7.57:1** dark). Nothing else on the card used alpha-blended text.

#### Per-card accent hues that exist as data

**Decision: there is no `ThemedAccent` class. Per-card accent data is deleted or demoted to `decor`,
and every accent that carries content resolves to a role token.** Revision 2 proposed a
light/dark/panel quadruple per instance and then left the values to the implementer, which is the one
thing this document is not allowed to do. Having enumerated the real instances, the quadruple turns
out to be unnecessary:

| Source | What it really is | Resolution |
| --- | --- | --- |
| `PlaylistConfig.bgColor` (`youtube_playlist_section.dart:37`, 3 call sites) | **dead field** — no `cfg.bgColor` read exists in `lib/` | field **retained** (one of its three call sites is sealed — see below) and still never read; zero pixels move |
| `PlaylistConfig.accentColor` (`:36`, 3 call sites: `#E65100`, `#6A1B9A`, `#C4622D`) | one hue per section, read at **17** occurrences as gradient/tint/border/icon/label/filled-plate | field **retained** but read **only** on the `fixedPalette: true` path; the two home sections paint role tokens (table below) |
| `_SpiritualEvent.color` (`home_page.dart`, `_SpiritualEvent`) | **not a declared constant** — it is `_parseColor(raw['colorHex'])`, a hex string from the backend calendar API | stays a runtime value, used only as a 12% tint and a 30% ring behind an emoji → `decor`, with a validation rule (below) |
| The 7 chakra hues + 5 slide accents (`chakra_landing_page.dart:24-39`), `chakra_detail_page.dart`'s `_bgColors`/`_accentColors`, `kalpataru_page.dart`'s 7 slide accents | per-slide hues on sealed immersive screens | **out of scope** — see "Sealed fixed-palette screens" |

The chakra hues were 12 of the ~22 instances revision 2 would have had to tabulate; once the sealed
screens leave scope and the two dead/runtime cases are resolved, nothing is left that needs a
per-instance pair.

#### `PlaylistConfig.fixedPalette` — the sealed host, tokenized guest problem

`YouTubePlaylistSection` has **three** construction sites, and the third is inside a sealed file:
`home_page.dart:1778` and `:1788` (the two home sections) plus
**`kalpataru_page.dart:1941`** — `_buildSlide7Proof`, inside that page's fixed white card on its
fixed `#1A1208` backdrop. `accentColor` and `bgColor` are both `required`, so deleting them does not
compile without editing a sealed file, and tokenizing the widget unconditionally would make a sealed
screen's subtree theme-dependent — which is both a seal violation and the exact "fixed plate,
flipping text" shape the parchment invariant forbids. (The subtree in fact already flips today:
`youtube_playlist_section.dart:19` calls `DesignTokens.of(context).colors.surface` and `:20-27`
branch on `Theme.of(context).brightness`, so the per-file grep the seal rests on has never been able
to see it. That is a pre-existing hole this revision closes, not one this change opens.)

**Decision: keep both fields and add a third — `final bool fixedPalette;`, defaulting to `false`.**

```dart
// youtube_playlist_section.dart — PlaylistConfig
const PlaylistConfig({
  required this.title,
  required this.subtitle,
  required this.playlistId,
  required this.accentColor,   // retained; read only when fixedPalette is true
  required this.bgColor,       // retained; still never read (dead data, see above)
  this.emoji,
  this.fixedPalette = false,   // NEW
});
```

* `fixedPalette: false` (the two `home_page.dart` sections, unchanged call sites) — the widget reads
  role tokens throughout, per the table below, and `cfg.accentColor` is not consulted.
* `fixedPalette: true` (**the one call site that changes**, `kalpataru_page.dart:1941`, which adds
  exactly that argument and nothing else) — the widget paints the literal values it paints today:
  `cfg.accentColor` for the 17 accent uses, `AppTheme.textPrimary`/`textSecondary` for the text, and
  `Colors.white` for the card, so **slide 7 renders byte-identical to `main` in both themes**. The
  two deleted helpers (`_appTextPrimary`/`_appTextSecondary`, `:19-29`) become the fixed-palette
  branch's inline literals rather than brightness branches, so the file loses both of its rule-3
  hits.

So `youtube_playlist_section.dart` is a **dual-palette widget**: one file, two palettes, selected by
its caller rather than by the ambient theme. That is a documented carve-out, named "renders inside a
sealed host", and it is the only one in the app. Its cost is one `if (cfg.fixedPalette)` branch per
color-bearing decoration; the alternative (a second copy of the widget for Kalpataru) duplicates 700
lines to avoid a boolean.

Consequences recorded where they belong:

* `kalpataru_page.dart` stays **sealed**. Its only edit is `fixedPalette: true`, which is not a theme
  read, so rule 6 still holds.
* `kalpataru_page_test.dart`'s cross-theme invariance assertion is restated as *"slide 7 renders
  identically under `themeManager.light` and `themeManager.dark` **with `fixedPalette: true`**"* —
  i.e. the invariance claim is made about the configuration the page actually uses, which is what
  makes it true rather than aspirational.
* Scan **rule 6 gains a clause**: a sealed file may not instantiate a widget that reads the theme
  *unless* that widget is on the "renders inside a sealed host" list with a fixed-palette argument
  that the sealed call site passes. `youtube_playlist_section.dart` +
  `kalpataru_page.dart:1941 (fixedPalette: true)` is the only entry. The clause is checked by
  scanning each sealed file for constructor invocations of any widget declared in the
  theme-reading set, which is what the per-file grep could not do.
* The Kalpataru section keeps its `#C4622D` label on a fixed white card — **4.09:1**, under the 4.5
  floor. That is not fixed here, deliberately: it is one of the seven sealed screens' existing
  fixed-palette contrasts, and re-measuring those is the separate, approver-gated change already
  listed under "Out of this change". Stated explicitly so the seal is not mistaken for a clean bill
  of health.

**`youtube_playlist_section.dart` after the change (`fixedPalette: false` path).** Every
`cfg.accentColor` use maps to a role, and each row's pair is already measured in the tables above
except the one marked *(new)*:

| Use site | Role | Token | Light | Dark | Target |
| --- | --- | --- | --- | --- | --- |
| `:334-335` header bar gradient | decoration | `colors.primary` @ 1.0 / 0.4 | — | — | `decor` |
| `:387` chip fill @ 0.1, `:390` ring @ 0.3 | decoration | `colors.primary` at the same alphas | — | — | `decor` |
| `:400` chip label | **text** | `colors.accentText` on `primary`@0.10-over-`surface` | **4.60** | **7.48** | 4.5 |
| `:405` chip icon (14px) | non-text | `colors.primary` on the same tint | **3.62** | **5.18** | 3.0 |
| `:443-450` placeholder gradient | decoration | HSL-rotated `colors.thumbnailPlaceholderBase` | — | — | `decor` |
| `:466` card shadow @ 0.1 | decoration | `colors.shadowColor` | — | — | `decor` |
| `:502-512` bottom vignette | decoration | `colors.scrim` | — | — | `decor` |
| `:517-530` play disc + glyph | non-text on media | `colors.mediaControlPlate` + `colors.onMediaControl` | **4.36** worst case | **4.36** | 3.0 |
| `:643-649` CTA gradient @ 0.12/0.06 + ring @ 0.25 | decoration | `colors.primary` @ **0.10**/0.05 + ring @ 0.25 | — | — | `decor` |
| `:658-665` icon tile fill @ **0.10** (was 0.15) + 32px icon, **nested inside the `:643-649` CTA tint** | non-text | `colors.primary` tile + `colors.primary` icon, measured against the composite (`primary`@0.10 over `primary`@0.10 over `surface` = `#F4E1D7` / `#422D22`) | **3.23** *(new)* | **4.45** *(new)* | 3.0 |
| `:676` "Watch Playlist" label | **text** | `colors.accentText` on the CTA tint (`primary`@0.10-over-`surface`) | **4.60** | **7.48** | 4.5 |
| `:686` CTA subtitle | text | `colors.onSurfaceMuted` on the same CTA tint | **5.76** | **6.11** | 4.5 |
| `:692-696` chevron plate + glyph | non-text | `colors.accentFill` + `colors.onAccent` | **5.20** | **6.39** | 4.5 |
| section header title (`:357`) / subtitle (`:367`) — on the **page canvas**, not a card | text | `colors.onBackground` / `colors.onSurfaceMuted` on `background` | **16.22** / **6.26** | **14.61** / **7.60** | 4.5 |
| video-card title (`:561`) — on a `surface` card | text | `colors.onSurface` on `surface` | **16.86** | **13.54** | 4.5 |

The last two rows replace revision 3's single "`_appTextPrimary`/`_appTextSecondary` on `_surface`
cards" row, which named the wrong background for two of its three sites: `:357`/`:367` are the
section header's title and subtitle inside a bare `Row` on the page canvas (`:347-372`), and only
`:561` sits on a card (`:555-562`). The contrast conclusion is unchanged — `onSurface` and
`onBackground` share a hex in both themes — but the stated pair now matches the pixels. Either way
the file's three helpers at `:19-29` and their two brightness branches are **deleted** on the
tokenized path (and become the fixed-palette branch's literals on the other).

**The accent-tint alpha cap is 0.10, for *any* accent tint — not only text-bearing ones.** The CTA
box's existing 0.12/0.06 gradient becomes 0.10/0.05, because `accentText` on a 0.12 tint measures
**4.49** — 0.01 under the floor — and on 0.10 it is **4.60**. The `:658` icon tile, which carries no
text, is capped for a different reason: at its current 0.15 **nested inside** the CTA box's own tint
the composite is `#F1DACE` / `#4A3225` and `primary` on it is **3.05 / 4.09**, a 0.05 margin over the
3:1 floor held by accident, and not the 3.62 / 5.18 revision 3's row quoted (those are the ratios on
a *single* 0.10 tint over `surface`). Dropping it to the cap gives **3.23 / 4.45** against the
tint-over-tint composite. Contrast against an accent tint rises monotonically as the alpha falls (the
tint approaches `surface`, where `accentText` is 5.20 / 8.62), so **one measured row at the 0.10 cap
bounds every tint at or below it** — but that argument only reaches tints that are *at or below* the
cap, which is why the cap now covers decorative tints too and why the nested composite gets its own
asserted row rather than borrowing the flat one. The matrix test therefore asserts two accent-tint
pairs at the cap: accent-on-tint and accent-on-(tint-over-tint).

**Light-mode consequence, stated so it can be objected to:** ignoring `accentColor` on the tokenized
path makes the two home playlist sections share the brand accent (the Kalpataru section keeps its own
hue via `fixedPalette: true`). Section 1's `#E65100` was *failing* as a label color (3.79:1 on
white), so that one is a contrast fix. Section 2's purple `#6A1B9A` passes in light (9.39:1) and
fails badly in dark (**1.84:1** on `#1E1A17`), so it needs *some* change; making it the brand accent
is a consolidation, not a contrast fix, and it is the one visible light-mode change in this
subsection. The alternative — a
`#6A1B9A`/`#C49BE0` pair (9.39 light, 7.50 dark, both measured) — was rejected because it reinstates
a whole mechanism, a registry and a test to differentiate two home sections decoratively, against a
brief that asks for a calmer, more consistent palette.

**External input: the event `colorHex`.** `_parseColor` already falls back to `AppTheme.primary` for
a null or empty string and catches parse failures; it becomes `colors.primary` and gains an explicit
rule (see "External input validation"). The hue is used at 0.12 and 0.30 alpha only, behind an emoji
glyph, so it is `decor` in both themes: the resulting tint sits at 1.04-1.24:1 against `surface` for
every hue the backend has shipped, which is the point — it reads as a wash, and the emoji carries
the meaning. No backend hue can therefore make text unreadable, which is why a validated fallback
plus `decor` is sufficient and a per-hue pair is impossible (there is no declaration site to author
one at).

### Other confirmed instances of the same pattern

* `lib/core/widgets/main_scaffold.dart` — the two 44×44 `AppTheme.tagBg` app-bar circles
  (`:258-264` notification bell, `:323-328` profile) → `colors.parchment` + `colors.parchmentBorder`;
  the badge (`:277-298`) → `colors.badge` + `colors.onBadge` for its count text (today
  `Colors.white`); the two nav-bar `Container`s at `:368` and `:380` → `colors.surfaceElevated`; and
  the `AppBar.systemOverlayStyle` override at `:220` is **deleted** (see "System chrome").
  The two discs also have to bind their *icons*: both are `const AppIcon('action.notification-bell' |
  'action.profile', size: 38)` with **no** `color:` argument, so they render from the ambient
  `appBarTheme.iconTheme`, which this design retargets to `colors.onBackground` — the app-bar canvas
  token, not the parchment plate the icons actually sit on. They get an explicit color, which also
  drops the `const`:

  ```dart
  // main_scaffold.dart — both discs
  child: Center(
    child: AppIcon('action.notification-bell', size: 38,
        color: DesignTokens.of(context).colors.onParchment),
  ),
  ```

  No new measurement: `onParchment | parchment` is the existing 15.45 / 11.88 row. (`onBackground`
  and `onParchment` happen to share a hex in both themes, so this is a correctness-of-binding fix,
  not a visible one — but the binding is what rule 4 enforces.)
* `lib/core/widgets/login_gate.dart` — `AppTheme.cream` scaffold/app-bar → `colors.background`;
  `tagBg` icon disc → `colors.parchment`; `Colors.white` on the saffron CTA → `colors.onAccent`.
* `lib/core/widgets/spiritual_background.dart` — `SpiritualBackground.build`'s
  `Container(color: AppTheme.cream)` (`:11-12`) is a whole-screen light sheet in dark mode →
  `colors.background`. (This file has **zero** raw color literals, which is why it is invisible to a
  literals-only scan — see rule 1.)
* `lib/core/icons/icon_registry.dart` — a second brightness-keyed token resolver:
  `resolveIconColor(Brightness, bool?)` (`:135-143`) picks `DesignTokens.dark/light.colors` directly,
  and the call site at `:294-295` passes `Theme.of(context).brightness`. The brightness parameter is
  what has to go; the function's actual logic — the documented `selected == null → null`
  fall-through, which is load-bearing for every state-independent `AppIcon`, including the two
  app-bar discs above — is kept, as a pure function over tokens rather than over a brightness:

  ```dart
  // icon_registry.dart — the pure resolver, now keyed on tokens instead of brightness
  Color? resolveIconColorFrom(AppColorTokens colors, bool? selected) {
    if (selected == null) {
      return null; // state-independent icon: fall through to the ambient IconThemeData
    }
    return selected ? colors.selectedIconColor : colors.unselectedIconColor;
  }

  /// Kept for the existing brightness-keyed unit tests; delegates so there is
  /// one implementation of the `selected == null` fall-through.
  Color? resolveIconColor(Brightness brightness, bool? selected) =>
      resolveIconColorFrom(
          brightness == Brightness.dark
              ? DesignTokens.dark.colors
              : DesignTokens.light.colors,
          selected);

  // icon_registry.dart:294-295 — the call site
  final Color? resolvedColor =
      color ?? resolveIconColorFrom(DesignTokens.of(context).colors, selected);
  ```

  Revision 3 said `resolveIconColor` "stays as the pure, unit-tested function it is" while the
  call-site snippet it gave **inlined** the ternary — which would have left the function with no
  production caller in `lib/` and two copies of the fall-through. Delegation keeps one
  implementation: the call site uses the token-keyed form, the brightness-keyed form stays as the
  adapter its existing tests drive, and neither can drift from the other.
  Writing the call site as `color ?? DesignTokens.of(context).colors.{selected,unselected}IconColor`
  — as revision 2 did — would give every state-independent icon a concrete selected/unselected color
  and silently remove the fall-through. This is the only one of the 55 brightness occurrences outside
  the files the migration already accounts for.
* `lib/features/profile/profile_screen.dart` — `AppTheme.cream` scaffold, `tagBg` avatar ring,
  `cardSurface` menu/logout cards, the three stat-chip literals at `:299,308,311` → tokens as above;
  the logout row's `Colors.red` → `colors.error`.
* `lib/core/theme/theme_manager.dart` itself — `appBarTheme.iconTheme` (`:363`,
  `AppTheme.textPrimary`, 1.1:1 in dark), `chipTheme.backgroundColor` (`:509`, `AppTheme.tagBg`),
  `chipTheme.side` (`AppTheme.tagBorder`), `textTheme.labelLarge`'s `Colors.white` (`:353`) and the
  two `Colors.white` on-color patches in `_buildColorScheme` (`:226-227`) are all fixed-light values
  inside the theme builder → `colors.onBackground`, `colors.parchment`, `colors.parchmentBorder`,
  `colors.onAccent`. The file is on rule 1's allowlist because a theme builder must be allowed to
  name raw values; these six sites change anyway, and the matrix test is what proves it.
* `lib/features/home/widgets/youtube_playlist_section.dart` — the full role mapping is the table in
  "Per-card accent hues", and it applies on the `fixedPalette: false` path only. Note specifically
  that the `Colors.white`@0.92 play disc becomes `colors.mediaControlPlate`, **not**
  `surfaceElevated`; the `Colors.black`@0.04 shadow becomes `colors.shadowColor`; and the
  `Colors.grey` skeleton becomes `colors.divider` over `colors.surface`. The media-plate, scrim and
  placeholder tokens are the same on both paths (they sit on thumbnails, which are neither light nor
  dark), so the `fixedPalette` branch covers the accent, text and card colors only.
* `lib/core/widgets/offline_banner.dart` — the dark toast plate (`:56-58`, `Color(0xFF323232)`) →
  `colors.inverseSurface`; the `Colors.white` icon (`:65`) and 13px body text (`:71`) →
  `colors.onInverseSurface`; the filled `AppTheme.saffron` Retry chip (`:87`, `:196`) and its white
  label/spinner (`:95`, `:102`, `:189`, `:197`) → `colors.accentFill` + `colors.onAccent`. Both pairs
  are measured (**12.82 / 9.74** and **5.20 / 6.39**). This is a plate, not a status bar: no
  `warning`, `error` or `success` token appears in this file, and no `onWarning`/`onError`/
  `onSuccess` token is introduced anywhere by this design.
* The remaining feature directories take the same mechanical substitution; the full enumeration with
  counts is in "Migration and audit".

### Image and media treatment

Any text over a photo or wallpaper gets a scrim in **both** themes (light needs it too —
white-on-photo was never verified):

```dart
// lib/core/widgets/app_image.dart — shared, used by every text-over-media site.
Widget mediaScrim(BuildContext context, {required Widget child}) {
  final Color scrim = DesignTokens.of(context).colors.scrim;   // #000000 @ 0.55
  return DecoratedBox(
    decoration: BoxDecoration(gradient: LinearGradient(
      begin: Alignment.bottomCenter, end: Alignment.topCenter,
      // Full strength across the band the text occupies, then fade out.
      colors: [scrim, scrim, scrim.withValues(alpha: 0)],
      stops: const [0.0, 0.45, 1.0])),
    child: child);   // child = the text block, bottom-aligned
}
```

* `assets/images/Guruji-quotes.png` (opaque, colortype 2, 800×450) — keeps its left-side readability
  gradient, now built from `colors.parchment`; the image is wrapped in `dimmedInDark(photo: true)`.
* Home "Daily Sadhana" / meditation / learnings hero and thumbnail cards — `dimmedInDark(photo: true)`
  on the image plus `mediaScrim` where a title overlays it.
* The four quick-action icons — `dimmedInDark` (artwork multiplier); no scrim, no text over them.
* `wallpaper_settings_page.dart` previews — `mediaScrim` behind the overlay controls; the preview
  itself is *not* dimmed (the user is choosing a wallpaper and must see it true). Documented
  exemption. (`now_playing_screen.dart`'s artwork already has its own full-bleed black scrim and is
  a sealed screen; only its overlay-style handling changes.)
* Brand logo (`Guruji_logo.JPG` — PNG RGBA bytes under a `.JPG` name, transparent border pixels) and
  the splash — not dimmed, not scrimmed.

## Settings: System / Light / Dark

### Where it lives

`profile_screen.dart` is the app's de-facto settings hub. Its second `_buildMenuSection` holds three
`_MenuItem`s — `Edit Profile` (→ `_openEditProfile`), `Change Language` (→ `context.push('/settings/language')`)
and `Help & Support` (→ `context.push('/guruji-connect')`); only the middle one is a `/settings/*`
push. A fourth `_MenuItem` goes into that same section, directly above `Change Language`:

```dart
_MenuItem(
  icon: Icons.brightness_6_outlined,
  label: context.tr('appearance'),
  subtitle: context.tr('appearance_subtitle'),
  onTap: () => context.push('/settings/theme'),
),
```

**Second entry point, added post-review (finding F8).** Profile renders a `LoginGate` while signed
out (`profile_screen.dart:165`), so the row above was the *only* way in and a signed-out user — which
is precisely who meets the dark theme first, on login and onboarding — could not override the OS in
either direction. The brief asked for a theme the user can toggle in app settings, so Appearance also
sits on the one pre-login surface that already carries a preference of exactly this kind: the
first-run language screen (`/language-selection`). Same push, same icon, same translation key, no new
navigation:

```dart
// language_selection_screen.dart, below the Continue button, first-run only
if (!widget.isFromSettings) ...[
  TextButton.icon(
    onPressed: () => context.push('/settings/theme'),
    icon: Icon(Icons.brightness_6_outlined, size: 20, color: colors.accentText),
    label: Text(context.tr('appearance'), style: TextStyle(color: colors.accentText, …)),
  ),
],
```

`isFromSettings` gates it because in that mode the user arrived from Profile, which already lists
Appearance directly above the Language row. Nothing about `ThemeManager` needed changing: the
preference is in `SharedPreferences` and has never been auth-dependent, which
`language_selection_screen_test.dart` pins by choosing Dark from that screen with no session and
asserting `flutter.theme_preference` is written.

New route in `lib/core/router.dart`, beside the three existing `/settings/*` routes (`:354`, `:358`,
`:362`):

```dart
GoRoute(path: '/settings/theme', builder: (context, state) => const ThemeSettingsPage()),
```

New file `lib/features/settings/theme_settings_page.dart` — a `StatelessWidget` that reads the
top-level `themeManager` (see wiring below) inside a `ListenableBuilder(listenable: themeManager, …)`,
so the checkmark moves on the same frame as the palette even though the page is not the widget that
owns the `setState`. Its app bar is `AppBar(title: Text(context.tr('theme_mode')))` — that is the
consumer of the `theme_mode` string, which revision 3 added to both locales without placing it. It
renders three option rows modelled on `language_selection_screen.dart`'s
selection cards: leading icon, localized title, localized subtitle, trailing `Icons.check_circle` in
`colors.accentText` for the selected row, whole row tappable, `Semantics(button: true, selected: …)`.
Below the list, one `Text` in `onSurfaceMuted` explaining the System option. No preview pane: tapping
an option applies it immediately to the page you are standing on, which *is* the preview.

Rejected alternative: a `SwitchListTile` ("Dark mode on/off"). It cannot express "follow system",
which is the required default.

### Strings

`LocalizationService.supportedLocales` is exactly `[Locale('en'), Locale('te')]` and only `en.json`
and `te.json` exist, so these nine keys are added to both, flat snake_case at the top level, appended
in place — the same style as every other key.

| Key | en | te |
| --- | --- | --- |
| `appearance` | Appearance | రూపం |
| `appearance_subtitle` | Theme and display | థీమ్ మరియు ప్రదర్శన |
| `theme_mode` | Theme | థీమ్ |
| `theme_system` | System default | సిస్టమ్ డిఫాల్ట్ |
| `theme_system_desc` | Follow your device's light or dark setting | మీ పరికరం లైట్ లేదా డార్క్ సెట్టింగ్‌ను అనుసరించండి |
| `theme_light` | Light | లైట్ |
| `theme_light_desc` | Always use the light theme | ఎప్పుడూ లైట్ థీమ్‌ను ఉపయోగించండి |
| `theme_dark` | Dark | డార్క్ |
| `theme_dark_desc` | Always use the dark theme | ఎప్పుడూ డార్క్ థీమ్‌ను ఉపయోగించండి |

One **pre-existing** gap is closed in the same edit, because the verification gate cannot go green
without it: `te.json` is missing `onb_slide1_subtitle`, which `en.json` has. Reproduced by running
`verify_translations.js` on a BOM-stripped copy — `803` English keys vs `802` Telugu, one missing
key, `process.exit(1)` (`verify_translations.js:72-82` exits non-zero on
`missingInTelugu.length + emptyInTelugu.length > 0`). So the tenth key is:

| Key | en | te |
| --- | --- | --- |
| `onb_slide1_subtitle` | Spiritual Organisation | ఆధ్యాత్మిక సంస్థ |

**`assets/translations/en.json`'s UTF-8 BOM is stripped in this change.** Measured in the worktree:
the BOM (`ef bb bf`) is present on `en.json` and absent on `te.json`, and it is what breaks both
verification gates today —

```
node verify_translations.js       → "Unexpected token '\ufeff' … is not valid JSON"
python3 -m json.tool en.json      → exit 1   (test_translations.sh's validity check)
```

— while Dart is indifferent to it: `rootBundle.loadString` decodes through `Utf8Decoder`, which drops
a leading BOM before `jsonDecode` ever sees it. So stripping the BOM is safe for the app, and the BOM
strip plus the `onb_slide1_subtitle` row above are jointly what makes `node verify_translations.js`
exit 0. Verified by running it on a stripped copy: with the BOM it dies on
`Unexpected token '\ufeff'`; without it, the only remaining failure is the missing key.

`./test_translations.sh` needs four edits, not one. It has **no loop** — `hi.json` is hardcoded in
three blocks plus the comparison, and line 59 is an unguarded `json.load` on a non-existent path,
which would make `HI_KEYS` empty and turn line 65 into an integer-comparison error:

| Lines | Edit |
| --- | --- |
| 23-28 | delete the `hi.json` presence check (this is the abort that stops every later check from running) |
| 48-53 | delete the `hi.json` JSON-validity check |
| 59 | delete `HI_KEYS=$(python3 -c "… hi.json …")` |
| 63 | delete `echo "Hindi: $HI_KEYS keys"` |
| 65 | `if [ "$EN_KEYS" -eq "$TE_KEYS" ] && [ "$EN_KEYS" -eq "$HI_KEYS" ]; then` → `if [ "$EN_KEYS" -eq "$TE_KEYS" ]; then` |

`hi` is not a supported locale (`LocalizationService.supportedLocales` is `[en, te]`), so the script
is being narrowed to what the app actually ships. Note for the gate list: lines 82-85 run
`flutter clean` and `flutter pub get`, so this script **mutates the build** — it is run last, after
`flutter test`, not as a read-only precondition.

### Persistence

**Decision: `SharedPreferences`, key `theme_preference`, values `'system' | 'light' | 'dark'`
(`ThemePreference.name`), moving off `SecureStorageService`.**

`ThemeManager` persists to secure storage today. That is wrong for this preference on three counts:
`SecureStorageService` is the token/credential store with a KeyStore round-trip probe and a documented
broken-KeyStore fallback (`secure_storage_service.dart:29-98`), so a read costs tens of milliseconds
and can transiently fail — and this value must be read *before the first frame*;
`LocalizationService` already establishes `SharedPreferences` as the home for user UI preferences
(`_languageKey = 'selected_language'`); and `shared_preferences: ^2.2.2` is already a direct
dependency, so nothing is added. `VersionMigrationService`'s cache purge targets `cache_*` / `api_*` /
`*_timestamp` keys only (lines 163-183), so `theme_preference` is not at risk from it, and
`FlutterSecureStorage` writes into its own `encryptedSharedPreferences` file, so there is no key
collision between the old and new homes.

**The migration is not on the startup path.** The two reads are split, because putting the secure
read inside the pre-`runApp` budget would break the one scenario it exists for: `SecureStorageService`
has a KeyStore round-trip probe and a documented broken-KeyStore fallback
(`secure_storage_service.dart:29-98`), so on the single upgrade launch where the user's saved value
lives only in secure storage, a 300 ms timeout is exactly what would drop it and show `system` to the
user who had chosen Dark. So:

* `loadFromPrefs()` — `SharedPreferences` only, awaited pre-`runApp`, bounded at 300 ms **by the
  method itself**, not by the caller (see "`ThemeManager` changes").
* `migrateFromSecureStorage()` — secure read → prefs write → secure delete, **unbounded**, scheduled
  in a post-frame callback and only when `loadFromPrefs` found nothing. If it lands, it notifies and
  the theme flips once, after the first frame, on that one launch. That single flip is accepted; the
  alternative is a slower cold start for every user on every launch. **The order is load-bearing and
  the delete is strictly conditional on the prefs write having succeeded** — `await
  prefs.setString(...)` first, and only then `secureStorage.delete(preferenceStorageKey)`. An
  implementer who reorders those two, or who deletes unconditionally, loses the user's preference
  permanently on a device where the prefs write fails; with this order the secure key survives and
  the migration simply retries next launch (see the error table).
* `hasStoredPreference` — `true` once prefs has been read and had a value, **including on the
  post-first-frame path where the value itself is not applied**; it is the guard that keeps the
  migration from running (and from re-notifying) on every subsequent launch.

**The legacy secure key is the same string.** `ThemeManager.preferenceStorageKey` is already
`'theme_preference'` (`theme_manager.dart:123`), and that is the key the old `SecureStorageService`
write used, so `migrateFromSecureStorage()` reads and deletes **that same constant** — the migration
is key-for-key, with only the store changing. The constant is retained (it is `@visibleForTesting`
and now names the prefs key), and three doc comments in the file that point at the old home are
retargeted in the same edit: `:120-121` ("Storage key `setPreference`/`loadPersistedPreference` use
via `SecureStorageService`") becomes a `SharedPreferences` statement that notes
`migrateFromSecureStorage` reads the same key out of secure storage once, and the
`loadPersistedPreference` references at `:8-10` (the task-19.2 scope header) and `:50-51` (the
`ThemePreference` enum's doc) are updated to `loadFromPrefs` when that method is removed. A stale
comment naming a method that no longer exists is how the next reader concludes the preference still
lives in the keystore.

**`SecureStorageService` has no generic `delete`** — it
exposes `write(String, String)` (`:251`), `read(String)` (`:261`) and `clearAll()` (`:272`), and
`clearAll()` must not be used here because it would wipe the auth tokens. One method is added,
mirroring the file's existing `deleteAccessToken` shape:

```dart
// lib/core/services/secure_storage_service.dart
Future<void> delete(String key) async {
  try {
    await _store.delete(key: key);
  } catch (e) {
    debugPrint('❌ Error deleting $key: $e');
  }
}
```

### `ThemeManager` changes

```dart
Future<void> loadFromPrefs({Duration budget = const Duration(milliseconds: 300)}) async;
                                                    // SharedPreferences only; pre-runApp path.
                                                    // The deadline lives HERE, not at the call site.
Future<void> migrateFromSecureStorage() async;      // one-time, post-first-frame, unbounded
bool get hasStoredPreference;                       // true once prefs returned a value
Future<void> setPreference(ThemePreference pref);   // notifies first, then persists
ThemePreference get preference;                     // default: system
Brightness get resolvedBrightness;                  // unchanged
void onSystemBrightnessChanged(Brightness b);       // unchanged

static ThemePreference parsePreference(String? v) =>   // the single parse point
    ThemePreference.values.firstWhere((p) => p.name == v,
        orElse: () => ThemePreference.system);
```

`loadPersistedPreference()` is **removed**, not kept as an alias: it is the method whose two callers
(`main.dart`'s `initState` and the new pre-`runApp` step) would otherwise both run. The four tests
that call it — `theme_manager_test.dart:306,317,326,343` and
`theme_preference_persistence_property_test.dart:45` — move to `loadFromPrefs`, with one retained
case that seeds the fake secure channel and calls `migrateFromSecureStorage` to cover the upgrade
path.

**What may not happen is a flip after the first frame; a slow read is not the same thing.** A
caller-side `.timeout(...)` cannot deliver "a late-arriving value does not flip the theme
mid-session": `Future.timeout` does not cancel the underlying read, so the `SharedPreferences`
future still completes, still runs the method's completion path, and — because
`_SpiritualAppState._onThemeChanged` is attached as a listener at `main.dart:424` — any later
`notifyListeners()` becomes a post-first-frame `setState`, i.e. exactly the flip the sentence
promises not to do. So the gate is owned by the method.

**Revision (post-review).** The first implementation gated on the clock: a read landing after the
300 ms budget was discarded. That was wrong in the one case it mattered. `loadFromPrefs` is awaited
*before* `runApp`, so the budget does not shorten the launch — the launch waits for the read either
way — and discarding the result meant paying the full read latency and then rendering the whole
launch as `system` anyway, i.e. pref Dark coming up light on an OS-light device. Measured at 22-48
ms on the emulator, but never on the physical hardware the field report came from, where first-launch
plugin-channel setup is slowest. So the gate is now the first frame, which is what the rule was
really about:

```dart
// lib/core/theme/theme_manager.dart
bool _budgetElapsed = false;      // diagnostic only
bool _firstFrameRendered = false; // set from a post-frame callback in _SpiritualAppState.initState

Future<void> loadFromPrefs({Duration budget = const Duration(milliseconds: 300)}) async {
  final Timer timer = Timer(budget, () => _budgetElapsed = true);
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? value = prefs.getString(preferenceStorageKey);
    // The read happened, whatever the clock says: record it so the post-frame
    // migration does not run on a device that already has a prefs value.
    _hasStoredPreference = value != null;
    if (_budgetElapsed) {
      debugPrint('⚠️ theme_preference read exceeded $budget');   // survives release: routes to print
    }
    if (_firstFrameRendered) return;  // too late to apply without a visible flip
    _preference = parsePreference(value);
    notifyListeners();
  } finally {
    timer.cancel();
  }
}
```

Two consequences worth stating, because both are easy to get wrong:

* **`hasStoredPreference` is set before the first-frame check, not after.** If the late result were
  discarded wholesale, `hasStoredPreference` would stay `false` on a device that *does* have a stored
  value, the post-frame `migrateFromSecureStorage()` would run, find nothing in secure storage, and
  at best waste a keystore round-trip — or, if a stale secure value is still there, re-notify with
  it. Setting the flag from the value itself keeps the migration guard honest while the *palette* for
  this launch still stays on what was decided before the first frame.
* **Step 4b drops its `.timeout`** (`await _safe('ThemePreference', () => themeManager.loadFromPrefs())`),
  so there is one deadline rather than two racing ones. `_safe` still catches a thrown platform
  channel error.

`setPreference` sets the field and calls `notifyListeners()` **before** awaiting the write, so the
repaint is not gated on disk I/O (requirement: applies immediately, no restart). A failed write
cannot roll the UI back (see error handling). `parsePreference` is the only place a stored string
becomes an enum; an exact-name match with an `orElse` already rejects everything that is not one of
the three names, so there is no separate length check to place anywhere.

### `main.dart` wiring

The `ThemeManager` instance moves from a field on `_SpiritualAppState` (`:405`) to a top-level
`final themeManager = ThemeManager();` — the same singleton-by-convention shape as `appRouter` — so
both `main()` and `ThemeSettingsPage` can reach it without a provider package.

`_runInitialization()` gains one step between the existing step 2 (`SecureStorageService`, `:315`) and
step 5 (`LocalizationService`, `:343-347`). **The ordering seed → load → chrome is required**, and
this is the fix for the one combination that would otherwise start wrong: `ThemeManager._systemBrightness`
defaults to `Brightness.light` and is currently seeded only in `initState` (`:421-423`), i.e. *after*
`runApp`, so a pre-`runApp` chrome call on an OS-dark device under the default `system` preference
would compute `Brightness.light` and paint a light status bar on combination 2.

```dart
// ── 4b. Theme preference — seed, then restore, then chrome ───────────────
// Seeding first is what makes `resolvedBrightness` correct for the default
// `system` preference on an OS-dark device before the first frame exists.
// (3rd and last legal platformBrightness read; main.dart only.)
themeManager.onSystemBrightnessChanged(
    WidgetsBinding.instance.platformDispatcher.platformBrightness);
// Prefs only, and the read's 300 ms report budget lives inside loadFromPrefs.
// A slower read is still applied here — this runs before the first frame. The
// secure-storage migration is NOT on this path — see
// `_SpiritualAppState.initState`.
await _safe('ThemePreference', () => themeManager.loadFromPrefs());
```

The 300 ms figure is a **reporting** threshold, not a deadline: `_runInitialization()` is awaited
before `runApp` (`:116-123`) and its comments document a long fight over 43-1122ms of pre-`runApp`
cost, so a read that crosses 300 ms is worth a log line on a user's device. It is not worth dropping
the user's choice for, which is what the first implementation did — see the revision under
"Persistence". `_safe` already wraps every step in `StartupTrace.beginSpan`/`mark`, so this step
gets its `[startup]` line for free.

Then step 6 (`:350-356`), which currently hardcodes `statusBarIconBrightness: Brightness.dark` and
`systemNavigationBarColor: AppTheme.white`, becomes `overlayStyleFor(themeManager.resolvedBrightness)`
— the existing private helper at `:499`, **moved** to `lib/core/theme/system_overlay.dart` as a
public top-level function and imported here (see "Flutter-side overlay style").

`_SpiritualAppState` keeps `didChangePlatformBrightness` → `onSystemBrightnessChanged` (`:462-470`),
keeps the `AnnotatedRegion<SystemUiOverlayStyle>` (`:594`), and keeps
`themeAnimationDuration: Duration.zero` (`:540`, the existing no-mixed-frame guarantee). Its
`initState` changes in two specific ways:

```dart
// lib/main.dart — initState
_themeManager.onSystemBrightnessChanged(            // :421-423  KEPT (idempotent; covers a
    WidgetsBinding.instance.platformDispatcher      //           brightness change between
        .platformBrightness);                       //           runApp and the first initState)
_themeManager.addListener(_onThemeChanged);         // :424      KEPT
// _themeManager.loadPersistedPreference();         // :425      DELETED — step 4b is the only loader
if (!_themeManager.hasStoredPreference) {           //           NEW — one-time, off the first frame
  WidgetsBinding.instance.addPostFrameCallback(
      (_) => _themeManager.migrateFromSecureStorage());
}
```

Deleting the existing unawaited `loadPersistedPreference()` call matters: left in place alongside step
4b it loads the preference twice per launch, the second time after the first frame, which on the
upgrade launch would run the secure-storage migration a second time concurrently with the first, with
nothing synchronising the two, and fire a `notifyListeners()` for a value that is already applied.

## System chrome and native surfaces

### Flutter-side overlay style — one producer, one override deleted, two conditioned

**The producer moves out of `main.dart` first.** `_overlayStyleFor(Brightness)` is today a *private
instance method* on `_SpiritualAppState` (`main.dart:499`), which is why revision 3's instruction to
"restore the themed style in `dispose()`" had no implementable mechanism: a library-private name
cannot be imported, the sealed `now_playing_screen.dart` may not call `Theme.of(context)` under rule
6, `onboarding_screen.dart` may not call `Theme.of(context).brightness` under rule 3, and
`Theme.of(context)` is an inherited-widget lookup that is not safe during unmount anyway. So:

```dart
// lib/core/theme/system_overlay.dart — NEW. Inside lib/core/theme/**, so rules 3 and 5 permit it.
/// The status-bar / navigation-bar style matching [brightness]. The single
/// producer of `SystemUiOverlayStyle` in this app.
SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
  final bool isDark = brightness == Brightness.dark;
  // Android wants the *icon's* brightness — the inverse of the background.
  final Brightness iconBrightness = isDark ? Brightness.light : Brightness.dark;
  final AppColorTokens colors =
      (isDark ? DesignTokens.dark : DesignTokens.light).colors;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: iconBrightness,
    statusBarBrightness: brightness,          // iOS wants the *background's* brightness.
    systemNavigationBarColor: colors.background,
    systemNavigationBarIconBrightness: iconBrightness,
    systemNavigationBarDividerColor: Colors.transparent,
    // Folded in from main.dart step 6 (:364) with its comment: the one
    // Flutter-level switch that turns off Android 15's edge-to-edge scrim.
    systemNavigationBarContrastEnforced: false,
  );
}
```

It is a verbatim move apart from two changes: the body reads `colors.background` where the private
version read `_themeManager.{light,dark}.scaffoldBackgroundColor`, and it absorbs
`systemNavigationBarContrastEnforced: false`, which today lives only in step 6's literal style
(`main.dart:364`) and would otherwise be dropped when that literal becomes a call. The background
substitution is value-preserving —
`_buildThemeData` sets `scaffoldBackgroundColor: colors.background` (`theme_manager.dart:265`) — and
taking it from the token layer is what lets the function live in `lib/core/theme/` without reaching
back into `main.dart` for the `ThemeManager` instance. `main.dart` **imports** `overlayStyleFor`
instead of declaring `_overlayStyleFor`, so there is still exactly one producer, and it is now one
that any screen may call.

With that in place the `AnnotatedRegion` in `main.dart` is correct in shape but is **overridden by
three independent producers**, none of which follows the theme:

| Site | Now | After |
| --- | --- | --- |
| `lib/core/widgets/main_scaffold.dart:220-223` | `AppBar(systemOverlayStyle: const SystemUiOverlayStyle(statusBarColor: transparent, statusBarIconBrightness: Brightness.dark))` — an `AppBar`'s `systemOverlayStyle` wins over the ancestor `AnnotatedRegion`, so **every `MainScaffold` screen** forces dark status-bar icons, invisible on the `#151210` dark app bar | **deleted outright** |
| `lib/features/audio/now_playing_screen.dart:123` | `SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light)` called from inside `build()`, never restored (`dispose()` at `:64-72` does not touch it) | **not changed — see the correction below.** The file is untouched by this branch: the style is still set from `build()` and still never restored |
| `lib/features/onboarding/onboarding_screen.dart:253` | imperative `setSystemUIOverlayStyle` in `initState`, never restored | restores the themed style in `dispose()` |

**Correction (post-review).** This table originally said both screens would restore on dispose. Only
onboarding does. `now_playing_screen.dart` was left alone, and the observed behaviour is still
correct on both platforms (`android-d-after-popping-nowplaying-osdark.png`,
`ios-combo-6-after-pop-nowplaying.png`, `ios-combo-4-after-pop-nowplaying.png`) because the root
`AnnotatedRegion` in `main.dart` reasserts the themed style on the next repaint after the pop. The
asymmetry is recorded rather than fixed: that file is outside this branch's diff.

The restore onboarding does take:

```dart
// onboarding_screen.dart
@override
void initState() {
  super.initState();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);  // full-bleed media
  …
}

@override
void dispose() {
  // Computed HERE, not captured in initState: under a `system` preference the
  // OS theme can flip while the slides are on screen, and a captured value
  // would put the pre-flip chrome back. `themeManager` is a top-level object,
  // so this needs no BuildContext during unmount.
  SystemChrome.setSystemUIOverlayStyle(
      overlayStyleFor(themeManager.resolvedBrightness));
  …
  super.dispose();
}
```

`themeManager` is the top-level instance (see "`main.dart` wiring"), not an inherited widget, so
reading it costs no `BuildContext` and is legal in both files. **Rule 6's wording says so
explicitly:** reading the top-level `themeManager` inside a sealed file is permitted, because rule 6
exists to keep a sealed screen's *painted colors* fixed, and
`themeManager.resolvedBrightness` here feeds the system chrome the screen restores on its way out —
not any color it paints. What stays banned in a sealed file is `Theme.of(context)`,
`DesignTokens.of(`, `textTheme` and `colorScheme`. "The themed style" is the one in force when the
screen LEAVES, not the one that was in force when it was pushed, which is why `dispose()` asks
`themeManager` for it rather than replaying a value captured on entry.

```dart
// lib/core/widgets/main_scaffold.dart — remove lines 220-223 entirely.
// No systemOverlayStyle on this AppBar: the ancestor AnnotatedRegion in
// main.dart:594, fed by overlayStyleFor(_themeManager.resolvedBrightness),
// is the single producer and already yields the right style per theme.
```

Deleting it rather than theming it is what makes the rule below true and the scan's zero-hit gate
reachable: a themed `systemOverlayStyle` here would still be a rule-5 hit (an overlay style outside
`main.dart`) *and* would add two rule-3 hits (`Theme.of(context).brightness` outside
`lib/core/theme/**`) in a file that is on neither allowlist. Deletion needs no replacement code —
`main.dart:594-595` already wraps the whole app in
`AnnotatedRegion<SystemUiOverlayStyle>(value: overlayStyleFor(_themeManager.resolvedBrightness))`
(the same call, now against the imported public function).

**Rule:** every `SystemUiOverlayStyle` value in the app comes from `overlayStyleFor` in
`lib/core/theme/system_overlay.dart`. `AppBar.systemOverlayStyle` and
`SystemChrome.setSystemUIOverlayStyle` may only be *called* from `main.dart`, except for the two
full-bleed media screens above, which may call `SystemChrome.setSystemUIOverlayStyle` exactly twice
each — once in `initState` with `SystemUiOverlayStyle.light`, once in `dispose()` with the
`overlayStyleFor(...)` value captured in `initState` — and never from `build()`. Enforced by scan
rule 5, whose allowlist is exactly those two files.

* **Android status/navigation bars** — `overlayStyleFor(resolvedBrightness)` sets
  `statusBarIconBrightness` / `systemNavigationBarIconBrightness` to the inverse of the effective
  background and `systemNavigationBarColor` to `colors.background` (which is what
  `scaffoldBackgroundColor` is built from); with the new tokens that is `#FEFAF4` or `#151210`.
  `systemNavigationBarContrastEnforced: false` stays (Android 15 edge-to-edge scrim), now inside the
  shared function rather than in step 6's literal.
* **iOS** — `statusBarBrightness` is the background's brightness (already handled).
  `ios/Runner/Info.plist` has **no** `UIUserInterfaceStyle` key (verified), which is what we want:
  pinning it to `Light`/`Dark` would freeze `platformBrightness` and break the System option. A test
  asserts the key stays absent.

### Android launch window — all four `styles.xml` files

`NormalTheme` is declared in **four** files, and on API 31+ (most real devices) the `-v31` variants
are the ones that apply:

```
android/app/src/main/res/values/styles.xml            NormalTheme (Theme.Light.NoTitleBar)
android/app/src/main/res/values-night/styles.xml      NormalTheme (Theme.Black.NoTitleBar)
android/app/src/main/res/values-v31/styles.xml        NormalTheme (Theme.Light.NoTitleBar)
android/app/src/main/res/values-night-v31/styles.xml  NormalTheme (Theme.Black.NoTitleBar)
```

`NormalTheme` is live *behind* Flutter for the whole session and paints `?android:colorBackground`,
which under `values-night`'s `Theme.Black.NoTitleBar` parent is `#000000` — a black frame around the
`#151210` canvas, visible as a flash on any route push that does not fill the window. Edits, applied
to **all four** `NormalTheme` blocks:

```xml
<item name="android:colorBackground">@color/window_background</item>
<item name="android:forceDarkAllowed">false</item>
```

`forceDarkAllowed=false` is today set on `LaunchTheme` only, in all four files; `NormalTheme` — the
theme that actually survives the session — has it nowhere. Android's auto-dark would otherwise invert
our own colors on top of the theme, so it must be present per *style block*, and the test asserts it
per block rather than per file.

New color resources: `window_background` = `#FEFAF4` in `values/colors.xml` (which today holds only
`ic_launcher_background` and `notification_color`) and `#151210` in a new `values-night/colors.xml`.

### Splash

`flutter_native_splash.yaml`'s `color_dark` and `android_12.color_dark` move from `#1A1512` to
`#151210`; `color` stays `#FFFFFF`. Re-run `dart run flutter_native_splash:create` and commit the
regenerated assets. The generator materialises `color_dark` as two artifacts — neither of which is a
`values-night/colors.xml` (that file does not exist and is not generated; this design hand-writes it
for `window_background`, so asserting it would prove nothing about the generator having run):

* `android/app/src/main/res/drawable-night/background.png` — a 1×1 colortype-2 PNG whose single pixel
  is currently `#1A1512` (verified by decoding the IDAT chunk);
* `android/app/src/main/res/values-night-v31/styles.xml:9` —
  `<item name="android:windowSplashScreenBackground">#1A1512</item>` (and `#FFFFFF` in `values-v31`).

Both must read `#151210` after the regeneration, and both are asserted by the native-config test.

### Known platform limitation, accepted

The native launch frame is chosen by the OS from `values` vs `values-night` and cannot know about an
in-app override, so *OS light + in-app Dark* shows a light launch window for the pre-engine frame
(~200-400ms) before the Flutter splash paints dark; *OS dark + in-app Light* is the mirror. Making
this exact would require reading the preference from Kotlin in `MainActivity.onCreate` (reachable as
`flutter.theme_preference` in the default `SharedPreferences` file) and calling `setTheme(...)` before
`super.onCreate`, plus an iOS equivalent. That is native work on the launch path for a sub-400ms
cosmetic difference in two of six combinations; it is **backlogged**, not done. `splash_screen.dart`
already follows `Theme.of(context).brightness`, so the mismatch is confined to that one native frame.
This is also why combinations 1/3/4 and 2/5/6 are compared on a *settled* screen, not on the launch
frame — see the verification plan.

## Error handling

| Operation | Failure | Severity | Caller sees | Logged |
| --- | --- | --- | --- | --- |
| `SharedPreferences.getInstance()` in `loadFromPrefs` (pre-`runApp`) | platform channel throws | recoverable | `_safe(...)` swallows; `_preference` stays `system`; the app launches on the already-seeded OS brightness | `❌ ThemePreference failed: …` via `developer.log` (the existing `_safe` format) |
| same | exceeds the 300 ms budget **inside `loadFromPrefs`** | **not a failure** | the value is applied: on the pre-`runApp` path no frame has painted, so there is nothing to flip. The launch renders the stored preference however long the read took | `debugPrint('⚠️ theme_preference read exceeded $budget')` — `debugPrint` routes to `print`, so this is visible in `logcat`/`oslog` on a release build |
| same | lands **after the first frame** (only possible if some future caller moves this off the pre-`runApp` path) | recoverable | `hasStoredPreference` is set (so the migration stays off) but `_preference` is **not** assigned and nothing notifies — no mid-session flip; the stored value applies from the next launch | `debugPrint('⚠️ theme_preference read landed after the first frame — applying next launch')` |
| `prefs.getString('theme_preference')` returns an unknown string (downgrade from a future build) | invalid data | recoverable | `parsePreference` returns `system`; the stored bytes are **not** overwritten, so a re-upgrade still honors them | `debugPrint('⚠️ Unknown theme_preference "$v" — using system')` |
| `prefs.setString` in `setPreference` | write fails | recoverable, **UI already applied** | nothing; the selection stays applied for the session and silently reverts on next launch | `debugPrint('⚠️ Failed to persist theme preference: $e')`. Deliberately no SnackBar: a toast on a theme tap is worse than the rare silent revert |
| `migrateFromSecureStorage` read (post-first-frame, unbounded) | throws (broken KeyStore) or returns nothing | recoverable | treated as "nothing stored" → `system` stays; nothing repaints | `debugPrint` only |
| `prefs.setString` inside `migrateFromSecureStorage` | write fails | recoverable | nothing repaints; **the secure key is not deleted**, so the value is still there and the migration retries on the next launch. The delete is strictly conditional on the write having succeeded — that ordering is the only thing standing between a failed write and permanent loss of the user's choice | `debugPrint('⚠️ Theme migration write failed, keeping secure key: $e')` |
| `migrateFromSecureStorage` succeeds | **not a failure** | — | on the one upgrade launch, the theme flips **once** after the first frame to the restored preference. Accepted: bounding this read pre-`runApp` would instead drop the user's saved choice on exactly that launch | `debugPrint('↻ Migrated theme_preference to prefs')` |
| `_parseColor(raw['colorHex'])` in `_getSpiritualEvents` | backend sends null, empty, or an unparseable hex | recoverable | `colors.primary` is used for that event's 12% tint; the row still renders (the emoji carries the meaning) | `debugPrint('⚠️ Unparseable event colorHex "$hex"')`; one malformed row never takes the card down (existing `catch` per row) |
| `SecureStorageService.delete` after migration | throws | ignorable | nothing; a stale orphan key is harmless because prefs now wins | `debugPrint` inside `delete` (shown above) |
| `DesignTokens.of(context)` with no extension registered | programming error | recoverable | brightness-based fallback pair | `assert` + `debugPrint` in debug; silent in release |
| `dimmedInDark` / `ColorFiltered` on a failed image | image decode failure | recoverable | `AppImage`'s existing `errorBuilder` placeholder, itself token-colored | existing `AppImage` logging, unchanged |
| `context.tr('theme_dark')` with the key missing from a locale | content error | recoverable | `LocalizationService.translate` returns the key itself (existing behavior); `node verify_translations.js` fails before that can ship | existing |
| `flutter_native_splash:create` not re-run after the yaml edit | build-time | n/a | stale dark splash color (`#1A1512` vs `#151210`) | caught by the native-config test asserting the 1×1 `drawable-night/background.png` pixel and `values-night-v31/styles.xml`'s `windowSplashScreenBackground` |
| OS brightness changes while an explicit Light/Dark preference is set | not a failure | — | nothing repaints; `resolvedBrightness` ignores `_systemBrightness` unless the preference is `system` | none |

### External input validation

Two external inputs feed color decisions in this change.

| Field | Source | Required | Type | Allowed | On failure |
| --- | --- | --- | --- | --- | --- |
| `theme_preference` | `SharedPreferences` (and, once, secure storage) | optional | `String` | exactly `'system'`, `'light'` or `'dark'` (`ThemePreference.name`) | `parsePreference` returns `system`, logs, and leaves the stored bytes untouched so a re-upgrade still honors them |
| `colorHex` | backend calendar API, per event row | optional | `String` | `#?` + exactly 6 hex digits, case-insensitive; anything else (including 3- and 8-digit forms) is rejected rather than coerced | `colors.primary`, logged once per row; the row renders |

Validation for `colorHex` lives in `_parseColor` (`home_page.dart`), which already has the fallback
and the `try`/`catch`; this design adds the explicit 6-hex-digit check so that a 3-digit or
alpha-carrying value cannot produce a transparent or wrong-channel tint, and the log line. The value
is only ever used at 0.12 and 0.30 alpha as decoration, so no backend value can make text
unreadable — that is the reason this input needs a fallback and a log but not a contrast assertion.

`ThemeSettingsPage` has no free-form input; the only "input" is a tap mapped to an enum value, so it
cannot carry an invalid value.

## Invariants and who enforces them

| Invariant | Owner | Why there |
| --- | --- | --- |
| Every color in `lib/` resolves from `AppColorTokens` | token layer + `tool/audit/theme_token_scan.dart` | A type cannot express "no literals"; a source scan with an explicit exemption list can, and it runs inside `flutter test` |
| A fixed-background panel's text comes from that panel's bound token | token layer (`parchment`↔`onParchment` and `mediaControlPlate`↔`onMediaControl` defined as pairs) + the scan's co-occurrence rule, **stated against the post-migration vocabulary** (rule 4) | Pairing them in the model makes the correct answer the easy one; the scan catches the remaining hand-written case. Rule 4 has to name `colors.parchment`, not the pre-migration constants, or it can only fire on code rule 1 has already rejected |
| A sealed screen stays sealed, **including its children** | `theme_token_scan` rule 6 — the seven files must contain **no** `Theme.of(context)`, `DesignTokens.of(`, `textTheme` or `colorScheme` reference, **and may not instantiate a theme-reading widget** except the one "renders inside a sealed host" entry with its `fixedPalette: true` argument | A positive assertion, not an exemption: a fixed palette is only safe while *nothing* in the subtree flips. The per-file grep revision 3 relied on could not see `kalpataru_page.dart:1940`'s theme-reading child, which is how a sealed screen already had a flipping subtree |
| OS-dark and in-app-Dark render identically | `ThemeManager` is the only resolver of brightness; the scan bans `platformBrightness` and stray overlay styles outside `main.dart` | One resolver = one answer. A screen reading the platform directly would ignore `themeMode` |
| The active tokens switch atomically with `Theme.of(context)` | `DesignTokensThemeExtension` on `ThemeData` + `themeAnimationDuration: Duration.zero` | Already guaranteed and tested (`atomic_theme_application_test.dart`); making `DesignTokens.of` read the extension extends it to the new roles |
| Every token pair meets its contrast target | `test/core/theme/token_contrast_matrix_test.dart` | Computed from the real token values, so a hex edit cannot pass review on vibes |
| **Any** accent tint is ≤ 0.10 alpha, whether or not it carries text | the matrix test asserts accent-on-tint and accent-on-(tint-over-tint) at the 0.10 cap; contrast rises monotonically below it | Two rows bound every site, instead of one row per site's alpha — and the monotonicity argument only reaches alphas at or below the cap, which is why the cap is not restricted to text-bearing tints |
| Light mode stays visually equivalent to today | the matrix test + a light-palette golden-value test whose allowlist is the two "Exactly what changes in the light theme" tables | The brief permits contrast fixes and the fill consolidation only; an explicit allowlist makes "did we redesign light by accident" answerable |

## Migration and audit

### Enumerated scope (measured, not estimated)

Every number below comes from one of these three commands, run in the worktree:

```bash
# A. raw color literals, per file
for f in $(grep -rlE "Color\(0x|Colors\.[a-zA-Z]+" lib --include="*.dart"); do
  echo "$(grep -oE 'Color\(0x|Colors\.[a-zA-Z]+' "$f" | wc -l) $f"; done | sort -rn
# B. fixed-light AppTheme palette references
grep -rnoE 'AppTheme\.(primary|saffron|lightSaffron|gold|cream|cardSurface|beige|white|textPrimary|textSecondary|textHint|darkBrown|textCaption|primaryButton|softGray|tagBg|tagBorder|inputBg|success|badge|textPrimaryDark|textSecondaryDark)\b' \
  lib --include="*.dart" | grep -v '^lib/core/theme/' | wc -l
# C. brightness branches
grep -rc 'Theme\.of(context)\.brightness' lib --include="*.dart" | grep -v ':0'
```

* **1,220 raw color literals in 73 files** — `Color(0x…)` 223, `Colors.white` 431, `Colors.black` 142,
  `Colors.grey` 87, all `Colors.<named>` 997. **24 of those files hold ≤5 each.**
* **728 fixed-light `AppTheme.<constant>` references outside `lib/core/theme/`** (**781** `AppTheme.*`
  references in total there, the remaining **53** being gradients, shadows and three doc-comment
  mentions). Top constants: `saffron` 216, `primary` 177, `gold` 79, `textSecondary` 45,
  `textPrimary` 43, `cream` 21, `tagBg` 19, `beige` 19, `textPrimaryDark` 18, `softGray` 17,
  `cardSurface` 17, `textSecondaryDark` 16, `tagBorder` 16, `white` 9, `darkBrown` 9.
* **Gross surface 1,948; allowlisted 696; migrating 1,252.** The split, each column measured with the
  commands above:

  | Bucket | Literals | Palette refs |
  | --- | --- | --- |
  | Sealed immersive screens (7 files) | 431 | 69 |
  | `app_theme.dart` 39, `design_tokens.dart` 7, `theme_manager.dart` 4 | 50 | 0 (inside `lib/core/theme/`, excluded by command B) |
  | Video-player chrome (5 files: 51+19+20+6+17) | 113 | 0 |
  | `main.dart` debug `ErrorWidget` + pre-theme placeholder | 6 | 2 of 3 |
  | `splash_screen.dart` brand logo + its one brightness branch | 0 | 3 |
  | `test_audio_api.dart` (unrouted dev page) | 22 | 0 |
  | **Allowlisted total** | **622** | **74** |
  | **Migrating** | **598** | **654** |

  `theme_manager.dart` is in the allowlist because a theme builder must be free to name raw values,
  yet six of its sites still change (listed under "Other confirmed instances"); the allowlist grants
  permission to contain literals, it does not assert the file is untouched.
* Scan rule 1 cannot be literals-only: `spiritual_background.dart` paints a full-screen light sheet in
  dark mode with `Container(color: AppTheme.cream)` and contains **zero** raw literals.
* **55 `Theme.of(context).brightness` occurrences in 19 files**, of which the four helper files hold
  18 (home_page 9, profile_theme_helpers 5, chat_theme 5, content_screens_theme_helpers 5,
  language_selection 4, all_songs 3, meditation_sessions 3, meditation_journey 3, auth_theme_helpers
  3, playlist_screen 3, wallpaper_settings 2, ringtone_settings 2, youtube_playlist_section 2,
  splash_screen 1, reminders_screen 1, profiles_list 1, meditation_history 1, design_tokens 1,
  icon_registry 1).
* **2 `platformBrightness` reads**, both in `main.dart` (lines 422, 469); this change adds a third,
  also in `main.dart`.
* **3 `SystemUiOverlayStyle` producers outside `main.dart`** (main_scaffold 220, now_playing 123,
  onboarding 253).

### Sealed fixed-palette screens

**Decision: the seven immersive story/media screens are sealed, not migrated.** Six of them already
carry an in-code contract — `grep -rln "intentional fixed-palette exception" lib` returns exactly
`kalpataru_page.dart`, `kalpataru_experiences_widget.dart`, `chakra_landing_page.dart`,
`guru_journey_page.dart`, `kundalini_science_page.dart`, `now_playing_screen.dart` — each citing
"Checkpoint 32 (Requirement 14.7)" and stating that the file "does **not** read
`DesignTokens.of(context)`, by design, and is left unchanged here rather than migrated". Three of
them are additionally kept outside `MainScaffold`'s `ShellRoute` precisely so they can paint their
own fixed dark backdrop (`router.dart:264`, `:268`, `:276` are top-level routes).

| File | Literals | Palette refs | Why it is sealed |
| --- | --- | --- | --- |
| `lib/features/kalpataru/kalpataru_page.dart` | 128 | 24 | In-code exception. Full-bleed slideshow: fixed dark backdrop + fixed white info card per slide, plus a fixed-black `_LightboxScreen` photo viewer |
| `lib/features/kundalini_science/kundalini_science_page.dart` | 92 | 0 | In-code exception, same treatment |
| `lib/features/chakras/chakra_landing_page.dart` | 67 | 7 | In-code exception, same treatment |
| `lib/features/guru_journey/guru_journey_page.dart` | 59 | 18 | In-code exception, same treatment |
| `lib/features/audio/now_playing_screen.dart` | 28 | 8 | In-code exception: black scrim over blurred album art, white controls — the universal media-player convention. Its **overlay-style handling still changes** (see "System chrome") |
| `lib/features/kalpataru/kalpataru_experiences_widget.dart` | 18 | 12 | In-code exception. Its only call site is `kalpataru_page.dart:1938`, **inside that page's fixed white card**, and it paints no background of its own — tokenizing its `AppTheme.textPrimary`/`textSecondary` headings would put theme-flipping text on a fixed white plate, i.e. manufacture the exact defect this change exists to remove |
| `lib/features/chakras/chakra_detail_page.dart` | 39 | 0 | **New exemption, flagged for sign-off.** No in-code comment today, but it is `chakra_landing_page`'s detail sibling on the top-level `/chakra-detail` route, with the same shape: a per-chakra saturated full-screen backdrop (`_bgColors`), white-on-backdrop chrome, and a fixed white card with `Color(0xFF3A2A2A)` body text. It reads **zero** theme values, so it is already self-consistent. The same comment block is added to it in this commit |

**Why sealing is safe, and checkable:** `grep -n 'Theme\.of(context)\|textTheme\|colorScheme\|
DesignTokens\.of' <file>` returns **nothing but comment lines** in all seven files. Every fill and
every foreground in them is fixed, so the pair is fixed on both sides — there is no theme-flipping
color to mismatch, in either theme, which is exactly why these screens are not in the "39 files that
co-occur a fixed-light background with a theme-derived text color" list and were not in the field
report. Scan **rule 6** turns that into an assertion: these seven paths may contain literals, and
must contain no theme read. The moment a theme read appears, the file fails the gate and has to be
migrated properly.

**The per-file grep is not sufficient on its own, and one file already escapes it.**
`kalpataru_page.dart:1940` instantiates `YouTubePlaylistSection`, which reads the theme
(`youtube_playlist_section.dart:19` calls `DesignTokens.of(context)` and `:20-27` branch on
`Theme.of(context).brightness`) — so slide 7's subtree flips today, inside a file whose seal says
nothing does. A grep scoped to seven files cannot see a theme-reading *child*. Two things close that:

* **`fixedPalette: true`** at that one call site, so the guest paints the host's palette and the
  subtree stops flipping (the mechanism is specified under "`PlaylistConfig.fixedPalette`").
* **Rule 6's second clause**, which scans each sealed file for constructor invocations of any widget
  that reads the theme and fails unless the widget is on the "renders inside a sealed host" list with
  its fixed-palette argument supplied at that call site. That list has exactly one entry today:
  `YouTubePlaylistSection` in `kalpataru_page.dart:1941 (fixedPalette: true)`.

`YouTubePlaylistSection` is the only guest that needs the carve-out. The other composed child,
`KalpataruExperiencesWidget` (`kalpataru_page.dart:1938`), is itself one of the seven sealed files,
and no sealed file instantiates `AppIcon` (`grep -c 'AppIcon('` is **0** in all seven) or any other
token-reading `lib/core/widgets` component. That is a fact about today's code, not a guarantee —
the guarantee is the scan clause, which re-derives it on every run.

Consequences recorded elsewhere in this document: the four files are out of the migration queue; the
`chakra_landing_page.dart:366` row leaves the light-fill table; the 12 chakra hues and the Kalpataru
slide accents leave the accent discussion; and on the six-combination checklist these screens are
checked for *"renders exactly as today in both themes, and the status bar is correct after being
popped"* rather than for tokenization.

**Why not the alternative.** Revoking the exception and migrating all seven would re-theme 431
literals, require light-mode designs for seven screens that are intentionally dark in both themes,
and contradict four approved in-code contracts — for screens nobody complained about. Note the
authority question the review raised and which I could not resolve from the repo: Requirement 14.7
(`requirements.md:237`) is the "confirm each modernized screen renders correctly in both palettes"
criterion and contains **no** exemption clause; the exemption's real authority is the six in-code
comment blocks plus `tasks.md:396-398` (task 32, marked `[x]`). Worth an explicit nod from the
approver, since this revision relies on it.

### Migration queue

Highest-literal files that actually migrate (regenerated from command A, with the sealed and
role-exempt files removed):

| Count | File | Disposition |
| --- | --- | --- |
| 51 | `lib/features/learnings/widgets/native_hls_player.dart` | **exempt** — video chrome over video; the surrounding sheet in `day_video_screen.dart` tokenizes |
| 39 | `lib/features/home/home_page.dart` | tokenize (primary defect site) |
| 39 | `lib/core/theme/app_theme.dart` | **exempt by role** — the raw palette |
| 37 | `lib/features/learnings/day_video_screen.dart` | tokenize + player exemption |
| 36 | `lib/features/settings/ringtone_settings_page.dart` | tokenize |
| 32 | `lib/features/notifications/notifications_page.dart` | tokenize |
| 29 | `lib/features/meditation/meditation_timer_page.dart` | tokenize |
| 27 | `lib/features/meditation/meditation_history_page.dart` | tokenize |
| 26 | `lib/features/onboarding/onboarding_screen.dart` | tokenize (no theme awareness today) + overlay-style restore |
| 25 | `lib/features/guruji_connect/guruji_connect_page.dart` | tokenize |
| 22 | `lib/test_audio_api.dart` | **exempt** — unrouted dev scratch page |
| 22 | `lib/features/meditation/meditation_journey_page.dart` | tokenize |
| 20 | `lib/features/learnings/widgets/cloudflare_video_player.dart` | **exempt** — player surface |
| 19 | `lib/features/reminders/reminders_screen.dart` | tokenize |
| 19 | `lib/features/learnings/widgets/hls_video_player.dart` | **exempt** — player surface |
| 18 | `lib/features/learnings/class_days_list_screen.dart` | tokenize |
| 17 | `lib/features/video/youtube_player.dart` | **exempt** — player surface |
| 17 | `lib/features/settings/wallpaper_settings_page.dart` | tokenize; previews exempt from dimming |
| 16 | `lib/features/learnings/learnings_page.dart` | tokenize |
| 14 | `lib/features/profile/profile_edit_screen.dart` | tokenize |
| 14 | `lib/features/events/events_page.dart` | tokenize |
| 13 | `lib/features/auth/all_permissions_screen.dart` | tokenize |
| 12 | `lib/features/songs/all_songs_page.dart` | tokenize |
| 11 | `lib/features/meditation/meditation_sessions_page.dart` | tokenize |
| 11 | `lib/features/home/widgets/youtube_playlist_section.dart` | tokenize per the role table in "Per-card accent hues" on the `fixedPalette: false` path; `accentColor`/`bgColor` **retained** on `PlaylistConfig` and a `fixedPalette` flag added for the sealed Kalpataru host |
| 11 | `lib/core/widgets/mini_audio_player.dart` | tokenize |
| 10 | `lib/features/reminders/reminder_form_screen.dart` | tokenize |
| 10 | `lib/features/notifications/notification_detail_screen.dart` | tokenize |
| 10 | `lib/features/chat/theme/chat_theme.dart` | rewritten as token lookups |
| 10 | `lib/core/theme/content_screens_theme_helpers.dart` | rewritten as token lookups |
| 9 | `lib/features/auth/notification_permission_screen.dart` | tokenize |
| 9 | `lib/core/widgets/offline_banner.dart` | tokenize: plate → `colors.inverseSurface`, body text and icon → `colors.onInverseSurface`, Retry chip → `colors.accentFill` + `colors.onAccent`. **Not** a `warning`-colored bar |
| 9 | `lib/core/widgets/auth_guard.dart` | tokenize |
| 8 | `lib/features/profile/profile_screen.dart` | tokenize |
| 8 | `lib/features/language/language_selection_screen.dart` | tokenize |
| 7 | `lib/features/reminders/widgets/preset_reminder_card.dart` | tokenize |
| 7 | `lib/features/profile/profile_theme_helpers.dart` | rewritten as token lookups |
| 7 | `lib/core/theme/design_tokens.dart` | **exempt by role** — token definitions |
| 6 | `lib/main.dart` | the debug `ErrorWidget` and the `child == null` placeholder keep `Colors.white` (pre-theme, debug-only) — **exempt**; the overlay style tokenizes |
| 6 | `lib/features/learnings/widgets/simple_hls_player.dart` | **exempt** — player surface |
| 6 | `lib/features/auth/permission_screen.dart` | tokenize |
| 6 | `lib/features/auth/login_screen.dart` | tokenize |
| 5 | `lib/features/auth/enhanced_profile_setup_screen.dart` | tokenize |
| ≤5 | 24 further files (incl. `lib/core/router.dart` **2**, `lib/core/widgets/otp_input_widget.dart` **1**) | tokenize in the same pass |

Files with **zero** raw literals but fixed-light `AppTheme` references, which only rule 1's extended
form catches: `lib/core/widgets/spiritual_background.dart`, `lib/core/icons/icon_registry.dart` (the
latter for its brightness branch), and the bulk of the 728 references spread across the feature
directories above.

**39 files co-occur a fixed-light background with a theme-derived text color** — the precise defect
signature. Ranked by fixed-light-literal count: `home_page.dart` (45), `meditation_timer_page.dart`
(18), `ringtone_settings_page.dart` (14), `wallpaper_settings_page.dart` (14),
`auth_theme_helpers.dart` (14), `day_video_screen.dart` (13), `profile_theme_helpers.dart` (12),
`chat_theme.dart` (12), `language_selection_screen.dart` (11), `meditation_journey_page.dart` (10),
`notifications_page.dart` (10), `guruji_connect_page.dart` (10), `meditation_sessions_page.dart` (10),
`meditation_history_page.dart` (9), `theme_manager.dart` (9), `profile_edit_screen.dart` (7),
`enhanced_profile_setup_screen.dart` (7), `learnings_page.dart` (7), `all_songs_page.dart` (7),
`content_screens_theme_helpers.dart` (7), `youtube_playlist_section.dart` (6), `offline_banner.dart`
(6), `login_screen.dart` (5), `benefits_page.dart` (5), `class_days_list_screen.dart` (4),
`notification_detail_screen.dart` (3), `all_permissions_screen.dart` (3), `events_page.dart` (2),
`permission_screen.dart` (2), `notification_permission_screen.dart` (2), `profile_setup_screen.dart`
(2), `playlist_screen.dart` (2), `auth_guard.dart` (2), `group_create_screen.dart` (2),
`profiles_list_screen.dart` (1), `core/widgets/permission_screen.dart` (1),
`profile_selection_screen.dart` (1), plus the two token-definition files.

**Files that paint ≥5 literals with zero theme awareness** (no `Theme.of`, no `DesignTokens.of`) and
still migrate: `onboarding_screen.dart` (26), `mini_audio_player.dart` (11), `reminder_form_screen.dart`
(10), `preset_reminder_card.dart` (7), plus `otp_input_widget.dart` (1) and `router.dart` (2). The
other members of that set are now accounted for elsewhere: `chakra_detail_page.dart` (39) is sealed,
`test_audio_api.dart` (22) and `main.dart` (6) are role-exempt, and `cloudflare_video_player.dart`
(20), `hls_video_player.dart` (19), `youtube_player.dart` (17) and `simple_hls_player.dart` (6) are
player chrome.

### Intentionally fixed (the scan's allowlist)

| What | Why |
| --- | --- |
| `lib/core/theme/app_theme.dart`, `design_tokens.dart` | The raw palette and the token definitions — literals are the point |
| `lib/core/theme/theme_manager.dart`, `lib/core/theme/system_overlay.dart`, `lib/main.dart` (the overlay-style call sites) | The theme builder, the one legal overlay-style producer, and the one legal `platformBrightness` reader. Permission to contain literals, not a claim the files are unchanged |
| **Sealed immersive screens**: `kalpataru_page.dart`, `kalpataru_experiences_widget.dart`, `chakra_landing_page.dart`, `chakra_detail_page.dart`, `kundalini_science_page.dart`, `guru_journey_page.dart`, `now_playing_screen.dart` | Checkpoint 32 / Requirement 14.7 immersive story and media screens: fixed dark backdrop + fixed white card over full-bleed photo, deliberately theme-independent, zero theme reads. Granted **only** while rule 6's seal holds |
| Brand logo assets and `splash_screen.dart`'s logo, its one brightness branch, and the `errorBuilder` placeholder (`AppTheme.beige`/`primary`) | Brand identity; the logo PNG has alpha so it sits on either canvas. The light background stays `#FFFFFF` to byte-match `flutter_native_splash.yaml`'s `color`, while the dark side already reads `AppColorTokens.dark.background` and so tracks the new `#151210` automatically |
| Video-player chrome (`native_hls_player`, `hls_video_player`, `cloudflare_video_player`, `simple_hls_player`, `youtube_player`, and the fullscreen parts of `day_video_screen` **by line-level suppression**) | Controls sit over video, which is neither light nor dark; black scrim + white glyphs is correct in both themes |
| `now_playing_screen.dart` and `onboarding_screen.dart` overlay styles (rule 5) | Full-bleed media; exempt only on the condition that `dispose()` replays the `overlayStyleFor(themeManager.resolvedBrightness)` value captured in `initState`, and that neither file constructs a `SystemUiOverlayStyle` of its own |
| Wallpaper/ringtone *preview* media in `wallpaper_settings_page.dart` | The user is judging the asset; dimming would misrepresent it |
| `main.dart`'s debug `ErrorWidget` and pre-theme `Container(color: Colors.white)` | Runs before/outside the theme, debug-only |
| `lib/test_audio_api.dart` | Unrouted dev scratch page |
| The YouTube badge's `Colors.red.shade700` in `youtube_playlist_section.dart` (**line-level suppression**) | Third-party brand mark over a thumbnail; white on `#D32F2F` is **4.98:1** in both themes |
| `android/.../values/colors.xml`'s `ic_launcher_background`, `notification_color` | Launcher icon and OS notification accent — platform-fixed brand values |

**Two allowlist granularities, because file-level alone cannot express this set.** Three entries above
("the fullscreen parts of `day_video_screen`", the YouTube badge, wallpaper previews) are individual
lines inside files that otherwise migrate fully, so the scan also honours a line-level suppression:

```dart
// token-exempt: player chrome over video, correct in both themes
color: Colors.black54,
```

A hit is suppressed when the **immediately preceding line**, or a trailing comment on the hit's own
line, matches `//\s*token-exempt:\s*(.+)` with a non-empty reason. `renderThemeTokenReport` lists
every suppression with its reason and its file, and a test asserts that (a) no suppression has an
empty reason and (b) the total suppression count matches a committed expected number, so suppressions
cannot quietly multiply.

### Audit tooling

New `tool/audit/theme_token_scan.dart`, following the existing `a11y_scan.dart` shape (a pure
`scanThemeTokens(String content)` returning hits with 1-indexed lines, a `renderThemeTokenReport`,
a `main()` that walks `lib/**/*.dart` and writes a markdown report, and a const allowlist of
`path → reason` matching the table above).

Rule 4 needs `a11y_scan.dart`'s balanced-span helper, and **that helper is library-private**
(`_balancedSpans(String, RegExp)` at `a11y_scan.dart:134`, returning `List<_Span>`), so it cannot be
imported. It is lifted into a new `tool/audit/source_spans.dart` as public `balancedSpans` / `Span`,
and `a11y_scan.dart` imports it instead of declaring its own — a pure move, with
`test/tool/audit/a11y_scan_test.dart` as the proof it did not change behavior. Rules:

1. **Fixed colors**: `Color\(0x` | `Colors\.[a-zA-Z]` | the 21-constant `AppTheme\.(…)\b` alternation
   from command B, outside the allowlist. Gradient and shadow constants (`AppTheme.saffronGradient`,
   `softShadow`, …) are matched by a separate, warning-only rule because they carry geometry that the
   token layer does not own.
2. **Platform brightness**: the bare identifier `platformBrightness` — `RegExp(r'platformBrightness')`
   — anywhere in `lib/` outside `lib/main.dart`. Stated as the bare identifier, not
   `MediaQuery…platformBrightness`, because there are **zero** `MediaQuery`-form reads today (both
   existing reads are `platformDispatcher.platformBrightness`) and a new screen would just as likely
   write `MediaQuery.platformBrightnessOf(context)`, `View.of(context).platformBrightness` or
   `PlatformDispatcher.instance.platformBrightness`. The bare identifier catches all of them.
3. **Brightness branches**: `Theme.of(context).brightness` outside `lib/core/theme/**` and
   `splash_screen.dart`. After the migration the four helper files and `icon_registry.dart` no longer
   need it. (Nothing else is allowlisted here: `main_scaffold.dart`'s override is deleted rather than
   themed precisely so this rule stays absolute, and `ThemedAccent` — which revision 2 would have
   needed a fourth exemption for — no longer exists.)
4. **Co-occurrence**, stated against the **post-migration** vocabulary. Within one balanced
   widget-constructor span (`balancedSpans`), a parchment or media-plate fill — `colors.parchment`,
   `colours.parchment`, `parchmentPanel(context)`, `colors.mediaControlPlate` — may not co-occur with
   any foreground other than the ones measured against it: `colors.onParchment`,
   `colors.onParchmentMuted`, `onParchmentText(context)`, `onParchmentMuted(context)`,
   `colors.onMediaControl`, `colors.accentText`, `colors.secondaryText`, `colors.primary`,
   `colors.success`, `colors.warning`, `colors.error`, `colors.outline`. Specifically `textTheme.`,
   `Theme.of(context).colorScheme.on*`, `colors.onSurface`, `colors.onSurfaceMuted` and
   `colors.onBackground` inside such a span are hits. **The pre-migration form**
   (`AppTheme.tagBg|cream|cardSurface|white|beige|inputBg` + `textTheme\.|colorScheme\.on`) is
   retained as a second pattern, so the rule still means something inside the allowlisted files,
   where rule 1 is not checked.

   Revision 2 stated only the pre-migration form, which made rule 4 dead on arrival: all six of its
   fill constants are also in rule 1's 21-constant alternation, so any file that could trip rule 4
   had already tripped rule 1, and the one defect the rule is named as the owner of — a
   `colors.parchment` fill paired with a flipping text color — was exactly what it could not match.
5. **Overlay style**: `setSystemUIOverlayStyle|systemOverlayStyle` outside `lib/main.dart`, with
   `now_playing_screen.dart` and `onboarding_screen.dart` allowlisted. `system_overlay.dart` needs
   no entry: it *builds* a `SystemUiOverlayStyle` and never applies one, so it matches neither
   identifier. A second pattern, `SystemUiOverlayStyle\(` (the constructor, which
   `SystemUiOverlayStyle.light` is not), is a hit anywhere outside `system_overlay.dart` — that is
   what keeps `overlayStyleFor` the single *producer* and not merely the single caller, and it is
   why onboarding's hand-built style at `:253-256` must go.
6. **Seal check** (the inverse of the others), in two clauses:
   a. for each of the seven sealed paths, the file must contain **no** `Theme\.of\(context\)`,
      `DesignTokens\.of\(`, `textTheme` or `colorScheme` occurrence outside comments. Reading the
      top-level `themeManager` is **permitted** — it is not a `BuildContext` lookup, and it is how a
      conditioned screen would obtain the themed style to put back on its way out (the way
      `onboarding_screen.dart` does in `dispose()`; `now_playing_screen.dart` does not restore —
      see "Flutter-side overlay style"); what the clause bans is a theme-derived *color*.
   b. a sealed file may not instantiate a widget that itself reads the theme, unless that widget is
      on the "renders inside a sealed host" list **and** the sealed call site passes the
      fixed-palette argument. One entry: `YouTubePlaylistSection` in `kalpataru_page.dart`, which
      must pass `fixedPalette: true`. Implemented by collecting the class names declared in
      theme-reading files under `lib/` and matching `ClassName(` inside each sealed file, so a new
      theme-reading child cannot be added to a sealed screen silently.

   A hit in either clause means a sealed screen has started reading the theme and must be migrated
   properly rather than keep its literal exemption.

`test/tool/audit/theme_token_scan_test.dart` unit-tests each rule on inline source fixtures —
including a fixture for **both** of rule 4's forms, so the live pattern is covered and not just the
legacy one — and one test asserts the live scan of `lib/` returns **zero non-allowlisted,
non-suppressed hits**. That is the gate that keeps the defect class from returning. Because rule 1
includes the `AppTheme.*` alternation, the gate cannot pass while `spiritual_background.dart`'s
`Container(color: AppTheme.cream)` or any of the other 654 migrating palette references remain.

### Tests that change

* `test/core/theme/design_tokens_test.dart:86-102` — the "`success` is shared, unchanged, across light
  and dark" and "`badge` is shared" assertions become false by design (status colors now have
  per-theme values). Both are rewritten to assert the per-theme values plus their contrast floors.
* `test/core/theme/theme_manager_test.dart` — `onSurface`/`onPrimary` expectations move from
  `AppTheme.textPrimary`/`Colors.white` literals to `colors.onSurface`/`colors.onAccent`; the
  `AppTheme.lightTheme` shape-parity group (`:105-106`) inlines its expected constants.
* `test/core/theme/text_contrast_test.dart` — the `AppTheme.lightTheme` "legacy" group (`:90-93`) is
  deleted with the getter.
* `test/core/theme/theme_preference_persistence_property_test.dart:45` and
  `theme_manager_test.dart:306,317,326,343` — `loadPersistedPreference()` is gone; these move to
  `loadFromPrefs()` with `SharedPreferences.setMockInitialValues`. One case keeps
  `fake_secure_storage_channel.dart` and drives `migrateFromSecureStorage()` to cover the upgrade
  path (seed secure → `loadFromPrefs` finds nothing → migrate → value restored, prefs written, secure
  key deleted).
* `test/core/theme/dark_mode_contrast_test.dart`, `design_tokens_contrast_property_test.dart` —
  extended with the new pairs; the pair table is generated from the token list so a new token cannot
  be added without a row.
* `test/features/home/home_page_test.dart`, `profile_screen_test.dart`, `reminders_screen_test.dart`,
  `ringtone_settings_page_test.dart`, `wallpaper_settings_page_*_test.dart`, `login_screen_test.dart`,
  `enhanced_profile_setup_screen_test.dart` — any literal-color expectation becomes a token
  expectation.
* `test/features/{chakras/chakra_landing_page_test,kalpataru/kalpataru_page_test,kundalini_science/kundalini_science_page_test,guru_journey/guru_journey_page_test}.dart`
  — these four cover **sealed** screens, so their color expectations stay literal; each gains one
  assertion that the screen renders identically under `themeManager.light` and `themeManager.dark`
  (same painted colors), which is the seal expressed as a widget test rather than a source scan.
  `kalpataru_page_test.dart`'s version of that assertion is stated against the configuration the
  page actually builds — *"slide 7 renders identically in both themes **with `fixedPalette: true`**"*
  — and the file gains a second, narrower case asserting that the `PlaylistConfig` at `:1941` does
  pass `fixedPalette: true`, since that single argument is what makes the first assertion true. The
  same test file is the only place the dual-palette path is proven from the host's side;
  `youtube_playlist_section`'s own test covers both paths from the widget's side (token colors under
  `fixedPalette: false`, today's literals under `true`).
* **New** `test/features/home/widgets/youtube_playlist_section_test.dart` — `find test -iname
  "*youtube*" -o -iname "*playlist*"` returns nothing today, and the `fixedPalette` branch is the one
  piece of this change that can silently take the wrong path, so it needs a file: with
  `fixedPalette: false`, pumping in both themes yields the role tokens from the table; with `true`,
  both themes yield the same pixels as `main` (`cfg.accentColor`, `AppTheme.textPrimary`/
  `textSecondary`, `Colors.white`), which is the invariance the sealed host depends on.
* **New** `test/features/onboarding/onboarding_screen_test.dart` — `find test -iname "*onboarding*"`
  returns nothing today, and this screen both migrates (26 literals, no theme awareness) and sets its
  own overlay style, so it needs a file of its own: pumps in both themes, asserts token colors, and
  asserts the themed overlay style is restored after `dispose()`.

## Testability

**Unit (pure, no binding):** token values and every contrast pair the tables enumerate;
`ThemePreference.parsePreference` including the unknown-string and `null` paths; `loadFromPrefs`'s
two paths — a read slower than the budget (`budget: Duration.zero`) **is** applied and does notify,
while a read landing after `markFirstFrameRendered()` is **not** applied, does not notify, and still
leaves `hasStoredPreference` `true`; `_parseColor`'s
hex validation including the 3-digit, 8-digit, empty and null cases; `resolveIconColorFrom` and the
`resolveIconColor` adapter that delegates to it (including the `selected == null → null` case the
call-site change depends on); `overlayStyleFor` for both brightnesses (icon brightness is the inverse
of the background, `systemNavigationBarColor` is the matching `colors.background`); `scanThemeTokens`
rules 1-6 — both clauses of rule 6, with a fixture for a sealed file instantiating a theme-reading
child both with and without the fixed-palette argument — and the line-level suppression parser;
`balancedSpans` after the move to `source_spans.dart`.

**Widget (`testWidgets`):** for each reported screen, pump it twice — once under `themeManager.light`,
once under `themeManager.dark` — and assert the resolved `Text` color against the resolved background
color of the enclosing `DecoratedBox`, computing the live ratio with `contrastRatio()`. This is the
regression test that would have caught the field defects, because it reads the *actual rendered* pair,
not the token table. Covered: `_buildInfoCard`, `_buildOurValues`, `_QuoteRotatorWidget`, the
quick-action label and disc, `main_scaffold`'s app-bar circles (including that their `AppIcon`s
resolve to `onParchment`) and the **absence** of a `systemOverlayStyle` on its `AppBar`,
`profile_screen`'s stat chips, `youtube_playlist_section`'s accent roles on both `fixedPalette`
paths, `offline_banner`'s plate/foreground pair and its `accentFill` Retry chip, and
`onboarding_screen` via its new test file. Plus: `ThemeSettingsPage` renders three options with the
current one marked and an `AppBar` titled `theme_mode`, and tapping an option calls `setPreference`
and changes the page's own colors in the same pump; `dimmedInDark` inserts a `ColorFiltered` with the
artwork multiplier by default, the photo multiplier under `photo: true`, and nothing in light; and a
`ColorScheme` case per theme asserting the fields the field→token table names — in particular that
`outline` is `colors.outline` and not `onBackground`, and that `surfaceTint` is transparent — since
those are the fields the SDK would otherwise fill in silently.

The four sealed story screens with existing test files are tested for *invariance* instead (same
pixels in both themes) — a cheaper and stricter assertion than a token check, and the right one for a
screen whose contract is "this does not follow the theme". For `kalpataru_page_test.dart` that
assertion is made of the page as it is actually built, with `fixedPalette: true` on its playlist
section, since that argument is the only reason the claim is true.

**File-based (plain `test()`):** a new `test/platform/native_theme_config_test.dart` reads the native
config as text and asserts the invariants that have no Dart representation:

```dart
// iterate ALL FOUR styles.xml files, asserting per <style name="NormalTheme"> block
for (final p in ['values', 'values-night', 'values-v31', 'values-night-v31']) {
  final block = normalThemeBlock(File('android/app/src/main/res/$p/styles.xml').readAsStringSync());
  expect(block, contains('<item name="android:colorBackground">@color/window_background</item>'));
  expect(block, contains('<item name="android:forceDarkAllowed">false</item>'));
}
expect(File('ios/Runner/Info.plist').readAsStringSync(), isNot(contains('UIUserInterfaceStyle')));
expect(colorValue('values/colors.xml', 'window_background'), '#FEFAF4');
expect(colorValue('values-night/colors.xml', 'window_background'), '#151210');
// the two artifacts flutter_native_splash actually generates from color_dark
expect(decodeSinglePixel('android/app/src/main/res/drawable-night/background.png'), 0xFF151210);
expect(File('android/app/src/main/res/values-night-v31/styles.xml').readAsStringSync(),
       contains('<item name="android:windowSplashScreenBackground">#151210</item>'));
expect(File('flutter_native_splash.yaml').readAsStringSync(), contains('color_dark: "#151210"'));
```

`normalThemeBlock` extracts the `<style name="NormalTheme">…</style>` substring so the two
`forceDarkAllowed` assertions cannot be satisfied by `LaunchTheme`'s copy — a file-level `contains`
would pass today, while `NormalTheme` stays unprotected in all four files.

**Integration / manual on device:** the six combinations below. Parity (OS-dark vs in-app Dark
producing identical pixels) is the one property a widget test cannot prove: the engine's
`platformBrightness` and the app's `themeMode` are two independent inputs that only meet in a real
`MaterialApp` on a real device, and a test harness sets one by faking the other.

**Contrast dump artifact:** `test/core/theme/token_contrast_matrix_test.dart` both asserts every
threshold and writes the full computed matrix to
`.agents/tasks/dark-theme-overhaul/contrast-dump.md` — foreground, background, light ratio, dark
ratio, target, pass/fail — for every row of the four contrast tables, the three elevation steps, the
six scrim rows against the three stated worst-case pixels, the five `mediaDim` rows, the two
media-control rows, the accent-tint rows at the 0.10 cap (flat tint and tint-over-tint) and the two
`ColorScheme`-named rows. The test writes the row count into
the dump rather than asserting a count stated in prose, so the two can never disagree. Implemented as
a test rather than a `dart run` script because `dart:ui`'s `Color` needs the Flutter SDK, and
`flutter test` is the only runner here that provides it.

## Verification plan

### Environment

There is no `.vscode/` directory in this repo. `run.sh` is **web-only** — it rewrites
`web/index.html` placeholders from `.env.json`, which does not exist — and `build-and-install.sh` runs
`flutter clean && flutter pub get && flutter build apk --release|--debug` with **no**
`--dart-define-from-file` at all. So neither script yields a mobile run command and both are reported
here as-is rather than paraphrased.

The env file that exists and carries every key the app reads via `String.fromEnvironment`
(`API_BASE_URL`, `GOOGLE_CLIENT_ID`, `ONESIGNAL_APP_ID`; the three `COMETCHAT_*` keys are absent, so
chat degrades — acceptable for theme verification) is **`.env.local.json`**:

```bash
# Android
flutter emulators --launch Pixel_API_37          # or: emulator -avd <name>
flutter devices                                   # confirm emulator-5554
flutter run -d emulator-5554 --debug --dart-define-from-file=.env.local.json

# iOS
open -a Simulator
flutter run -d <simulator-id> --debug --dart-define-from-file=.env.local.json

# Release-shaped sanity check
flutter build apk --release --dart-define-from-file=.env.local.json
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Toggle the OS theme without leaving the session:

```bash
adb shell "cmd uimode night yes"          # / no
xcrun simctl ui booted appearance dark    # / light
```

### The six combinations

Each is checked on: Home (quote card, quick actions, Our Vision, Our Mission, Our Values), Profile,
Settings → Appearance, Reminders, All Songs, one video screen, and **Onboarding** (26 literals, no
theme awareness today, and it sets its own overlay style). Mandatory on combinations 2, 5 and 6,
where a missed literal is visible.

The seven **sealed** screens (Kalpataru, Kundalini Science, Chakra landing, Chakra detail, Guru
Journey, the Kalpataru experiences strip, Now Playing) are checked differently, because their contract
is that they do *not* follow the theme: on combinations 1 and 6, confirm each renders exactly as it
does on `main` today, and — the only behavioral change they carry — confirm that **after popping Now
Playing and Onboarding the status bar is correct again** under both OS modes and all three
preferences. **Kalpataru slide 7 is called out by name** on those two combinations: it hosts
`YouTubePlaylistSection` with `fixedPalette: true`, so it is the one place where an identical-pixels
check is actually checking a code path (the guest's fixed-palette branch) rather than the absence of
one. If slide 7 differs between combinations 1 and 6, the flag is not being honored.

| # | OS | In-app | Expected |
| --- | --- | --- | --- |
| 1 | Light | System | Light palette |
| 2 | Dark | System | Dark palette — **the combination the field report came from** |
| 3 | Light | Light | Light palette — pixel-identical to #1 |
| 4 | Dark | Light | Light palette — pixel-identical to #1 (OS must not leak through) |
| 5 | Light | Dark | Dark palette — pixel-identical to #2 |
| 6 | Dark | Dark | Dark palette — pixel-identical to #2 |

Parity for 1/3/4 and 2/5/6 is checked by screenshot comparison (`adb exec-out screencap -p` /
`xcrun simctl io booted screenshot`) at the same scroll position **after the app has settled** — not
on the launch frame, which carries the accepted native-window limitation documented above. Images go
in `.agents/tasks/dark-theme-overhaul/`.

Also verified per platform: the preference survives a cold start (`adb shell am force-stop` then
relaunch; `simctl terminate`/`launch`); flipping the OS theme while in-app Light/Dark changes nothing;
flipping it under System repaints within one frame; the status bar and navigation bar follow the
effective theme in both OS modes **on a `MainScaffold` screen specifically** (the regression finding 1
describes); `now_playing_screen` and `onboarding_screen` leave the status bar correct after being
popped; no light flash on launch in combination 6.

Gates, in order:

1. `flutter analyze` — clean.
2. `flutter test` — green, including the token scan's zero-hit gate (rules 1-6 plus the suppression
   count), the contrast matrix, the sealed-screen invariance tests and the native-config test.
3. `node verify_translations.js` — exit 0. This needs **both** the `en.json` BOM strip and the
   `onb_slide1_subtitle` Telugu key; with only the BOM strip it still exits 1 (803 vs 802 keys).
4. `./test_translations.sh` — green, **run last**: its lines 82-85 execute `flutter clean` and
   `flutter pub get`, so it mutates the build and is not a read-only check. Every assertion it makes
   is also made by step 3 plus the pubspec asset declaration, so if the `hi.json` cleanup is deferred,
   dropping this gate is the acceptable fallback — but then say so, rather than claiming it passes.

## Out of this change

Layout, typography scale, animation and iconography are untouched — this is a color/theming change
plus one settings screen. Explicitly **out of scope or backlogged**, each with its reason stated
above:

* Re-exporting the three no-alpha brand PNGs with real transparency (would let `dimmedInDark` be
  dropped for them) — backlogged; brand assets, guarded by
  `test/audit/protected_asset_preservation_test.dart`, and needs whoever owns the source art.
* Native `MainActivity`/`AppDelegate` launch-theme selection so the pre-engine frame can honor an
  in-app override — backlogged; native work on the launch path for a sub-400 ms cosmetic difference
  in two of six combinations.
* A `hi` locale — out of scope; `test_translations.sh`'s references to it are deleted instead.
* **Theming the seven sealed immersive screens** — out of scope by the Checkpoint 32 contract. If the
  approver wants them themed, that is a separate change of comparable size (431 literals) which also
  has to decide what replaces "fixed dark backdrop" in light mode. **Their existing fixed-palette
  contrasts are out of scope with them**, including the one this change comes closest to touching:
  the Kalpataru playlist section's `#C4622D` label on its fixed white card, **4.09:1**. Sealing it
  preserves it; fixing it means tokenizing the host.
* Per-playlist decorative accent hues — removed rather than paired; see the light-mode consequence
  stated in "Per-card accent hues".


## Responses to design review findings (revision 2's review)

> **Kept for history.** Three of the responses below were themselves superseded by revision 3's
> review: #4 and #5 (`PlaylistConfig.accentColor`/`bgColor` are **retained**, not deleted — see
> "`PlaylistConfig.fixedPalette`") and #1 (the two conditioned overlay-style screens now capture
> `overlayStyleFor(...)` in `initState` — see "Flutter-side overlay style"). Where this table and the
> body of the document disagree, **the body wins**; the "Revision 4 changelog" at the end records
> every such change.

Every finding was reproduced in the worktree before being acted on; where a figure is quoted below I
recomputed it rather than trusting either document. The review's 55 contrast rows, gradient
worst-cases, elevation steps, scrim rows, `mediaDim` rows, quote-band rows and "today's defect"
figures all reproduce with the formula in `contrast_ratio.dart`, so none of them moved in this
revision.

| # | Sev | Response | Where |
| --- | --- | --- | --- |
| 1 | HIGH | **Addressed, taking the review's fix.** The `main_scaffold.dart:220-223` `systemOverlayStyle` is **deleted**, not themed — a themed version would be one rule-5 hit plus two rule-3 hits in a file on neither allowlist, so the zero-hit gate could not pass. Verified `main.dart:594-595` already wraps the app in the themed `AnnotatedRegion`, so deletion needs no replacement code. The "three overrides" table now reads one deleted, two conditioned. | "Flutter-side overlay style", "Other confirmed instances" |
| 2 | HIGH | **Addressed, taking option (a), and extended.** The in-code exception is honored: `grep -rln "intentional fixed-palette exception" lib` returns **six** files, not four — the review missed `kalpataru_experiences_widget.dart` and `now_playing_screen.dart`, and the latter was *also* queued for tokenizing in revision 2, the same contradiction one file over. A seventh, `chakra_detail_page.dart`, is added as a **new, flagged** exemption (same shape, same top-level route, zero theme reads; the comment block is added in this commit). All seven leave the migration queue, the light-fill table and the tokenization checklist, keeping only "status bar correct after pop". Verified the seal is real: those files contain **no** `Theme.of(context)`/`textTheme`/`colorScheme`/`DesignTokens.of` outside comments, which is why they cannot have the reported defect — and the seal is now scan **rule 6** plus a widget-level invariance test rather than a blind pass. `kalpataru_experiences_widget.dart` deserves its own note: its only call site is inside `kalpataru_page.dart`'s fixed white card and it paints no background, so tokenizing its headings would have *created* the defect. Counts restated: 431 sealed literals + 69 palette refs; migrating surface 598 + 654 = **1,252**. Requirement 14.7's lack of an exemption clause is flagged for the approver. | new "Sealed fixed-palette screens", allowlist, queue, scope table, verification |
| 3 | HIGH | **Addressed, taking the review's wording.** Rule 4 is restated against `colors.parchment` / `parchmentPanel(context)` / `colors.mediaControlPlate` with the twelve measured foregrounds enumerated, and the pre-migration form is retained as a second pattern so the rule still bites inside allowlisted files. A fixture for the new form is added to the scan's test. Also fixed an implementability gap the review's text implies: `_balancedSpans`/`_Span` are **library-private** in `a11y_scan.dart:134`, so "reuse" means lifting them into a new `tool/audit/source_spans.dart` as `balancedSpans`/`Span`. | rule 4, "Audit tooling" |
| 4 | MED | **Addressed by removing the mechanism, the review's second option.** `ThemedAccent` and `kThemedAccents` are **deleted**. Once the sealed screens take the 12 chakra/slide hues out of scope, the remaining instances are three `PlaylistConfig.accentColor` values and one backend-supplied event hex — so there is nothing left that needs a per-instance pair. Every accent use in `youtube_playlist_section.dart` is mapped to a role token in a 14-row table with measured ratios, and the event hue is `decor` with a validation rule. Two real defects surfaced while doing this: the light `#E65100` and `#C4622D` label colors were **3.79** and **4.09** (both failing 4.5), and `accentText` on the existing 0.12 accent tint is **4.49** — 0.01 under the floor — which is why the tint alpha is capped at **0.10** (4.60). The light-mode consequence (the purple section loses its hue) is stated for objection, with the rejected pair alternative and its measured ratios. | "Per-card accent hues" rewritten |
| 5 | MED | **Addressed — and the premise was wrong in a useful way.** `PlaylistConfig.bgColor` is **never read**: `grep -rn 'bgColor' lib` yields the field, the constructor parameter and the three call-site arguments, and no `cfg.bgColor` anywhere. It is dead data, deleted with its arguments, moving **zero** pixels. So both disputed rows (`home_page.dart:1783` `#FFF3EE`, `:1793` `#FAF4FF`) leave the light-fill table, and revision 2's "the lavender card loses its hue" decision was a decision about a color that has never been painted. | light-fill table, "Per-card accent hues" |
| 6 | MED | **Addressed.** Reproduced exactly: on a BOM-stripped copy, `verify_translations.js` exits 1 with 803 vs 802 keys and `onb_slide1_subtitle` missing. The key is added to `te.json` (`ఆధ్యాత్మిక సంస్థ`) as a tenth string row, and the gate's claim is now "needs both the BOM strip and this key". | "Strings" |
| 7 | MED | **Addressed, with the exact edits.** There is no loop: `hi.json` is hardcoded at lines 23-28, 48-53, 59, 63 and 65, and line 59's unguarded `json.load` would make line 65 an integer-comparison error if only the presence check were removed. Specified as a five-row edit table. Also recorded that lines 82-85 run `flutter clean`/`flutter pub get`, so the gate is build-mutating and runs last, with "drop the gate" named as the fallback. | "Strings", "Gates" |
| 8 | MED | **Addressed.** Confirmed the unawaited `loadPersistedPreference()` at `main.dart:425` (`:424` is `addListener(_onThemeChanged)`, which stays — the wiring snippet above has always had this right). It is **deleted**, and the method itself is removed rather than aliased so a second caller cannot reappear; the seed at `:421-423` and `addListener` stay. The double-load consequence (concurrent migration, redundant notify) is stated. | "`main.dart` wiring", "`ThemeManager` changes" |
| 9 | MED | **Addressed, taking the review's split.** `loadFromPrefs()` is the only pre-`runApp` read, bounded at 300 ms; `migrateFromSecureStorage()` is unbounded and runs in a post-frame callback guarded by `hasStoredPreference`. The error table loses the migration-timeout row and gains a row stating the accepted one-time post-frame flip on the upgrade launch. | "Persistence", "`ThemeManager` changes", "`main.dart` wiring", error table |
| 10 | MED | **Addressed.** The move is now specified: `theme_manager.dart:478` and `main_scaffold.dart:368`/`:380` go to `colors.surfaceElevated`, and `dialogTheme`/`snackBarTheme` are added (verified absent — the file declares nine sub-themes, none of them those two). All five land on already-measured pairs, so no new rows. | "Lines, icons, status" |
| 11 | MED | **Addressed.** The call site is written out with the `selected == null → null` fall-through preserved, and both app-bar discs now pass `color: colors.onParchment` explicitly (they are `const AppIcon(..., size: 38)` with no color today, so they were relying on `appBarTheme.iconTheme`, which this design points at `onBackground`). Covered by the existing `onParchment \| parchment` row and by a widget assertion. | "Other confirmed instances" |
| 12 | MED | **Addressed.** The three rows are added and independently recomputed — `error \| inputFillColor` **5.25/7.42**, `accentText` **4.85/8.90**, `secondaryText` **5.02/8.88** — matching the review exactly, with a note that `InputDecorationTheme.errorStyle` is pinned to `colors.error`. | "Content on surfaces" |
| 13 | NIT | **Addressed, taking the review's fix.** Both "58 pairs" claims are deleted. The document now names the row *groups* the matrix test asserts, and the test writes the count into `contrast-dump.md` so prose cannot drift from the enumeration. | "Lines, icons, status", "Testability" |
| 14 | NIT | **Addressed.** `#8A8178` → **0.225** (and `#948C84`'s 0.266 → **0.267**, plate-vs-parchment 4.57 → **4.58**, both rounding). Recomputed; nothing downstream moves — the chosen `#A79F96` row is unchanged at 0.352 / 3.09. | `mediaDim` table |
| 15 | NIT | **Addressed.** Independently reproduced all three: `AppTheme.*` outside `lib/core/theme/` is **781**, remainder **53**; `DesignTokens.of(` is **119** across 45 files; `AppTheme.softShadow` is **23**. | "Enumerated scope", "Field signatures" |
| 16 | NIT | **Addressed structurally rather than one-by-one.** A convention note at the top pins every citation to commit `7896dfc` and makes the **symbol name authoritative**, so the numbers cannot rot into lies. The specific ones: `appBarTheme.iconTheme` `:363`, `chipTheme.backgroundColor` `:509` (the `ChipThemeData(` opener is `:508`), chakra lists `:24-39`, `spiritual_background.dart` `:11-12` (the `Container` and its `color:`), `tasks.md:191` for task 19. One correction to the review: `_buildValueItem`'s `gradient: AppTheme.primaryGradient` is at **`:2000`**, as revision 2 said — `grep -n` puts `_buildValueItem` at `:1993` and the gradient seven lines later; the review's `:2001` is off by one. | header convention note, all citations |
| 17 | NIT | **Addressed.** Confirmed `find test -iname "*onboarding*"` is empty. A new `test/features/onboarding/onboarding_screen_test.dart` is specified (both themes, token colors, overlay-style restoration). The four sealed screens' existing test files change purpose instead: they assert cross-theme invariance. | "Tests that change" |
| 18 | NIT | **Addressed.** The row is `2.38 decor \| 8.60 decor \| —`. | accent table |
| 19 | NIT | **Addressed.** "a **new** free function … beside the equally new `mediaScrim` defined further below; neither exists in the file today." | "Re-expressing the broken screens" |
| 20 | NIT | **Addressed.** The replacement keeps both properties: `bodyMedium?.copyWith(height: 1.7, letterSpacing: 0.2, color: colors.onParchmentMuted)`, verified against `home_page.dart:1893-1896`. | home_page table |
| 21 | NIT | **Addressed.** A scope-decision paragraph states that reverting Requirement 6.5's `flex_color_scheme` adoption and deleting `AppTheme.lightTheme` need approver sign-off, and — new — names the fallback if sign-off is withheld (`copyWith` the derived fields; `@Deprecated` the getter plus a scan rule), so declining does not block the rest of the design. | "Why `flex_color_scheme` goes away" |

**Changes in this revision that no finding asked for**, flagged so the next reviewer can object
rather than discover them:

1. `mediaControlPlate` / `onMediaControl` (a second fixed pair) replace routing the
   `Colors.white`@0.92 play disc to `surfaceElevated`. Revision 2's instruction would have painted a
   `#262120` disc over a photo in dark with a `#D98250` glyph at **2.43:1**. The new pair is identical
   in both themes by design and measures **4.36** worst case.
2. `thumbnailPlaceholderBase` (`#C4622D` / `#3A2A22`) — the per-video HSL placeholder gradient had no
   token, and HSL-rotating a light terracotta in dark mode reproduces the "too bright" complaint.
3. A **line-level** `// token-exempt: <reason>` suppression for the scan, because three allowlist
   entries revision 2 wrote (the fullscreen parts of `day_video_screen`, wallpaper previews, the
   YouTube brand badge) are lines inside files that otherwise migrate, which a file-level allowlist
   cannot express. Suppressions are listed in the report, must carry a reason, and their total is
   asserted.
4. An external-input validation rule for the backend `colorHex` (6 hex digits, else `colors.primary`),
   which revision 2 did not treat as an external input at all because it believed the event hue was a
   declared constant.
5. `home_page.dart`'s ten `AppTheme.tagBorder` card borders and the `#EDD5BC`@0.50 event-row divider
   are given explicit destinations (`parchmentBorder` vs `divider` by role); revision 2 covered only
   the one at `:1258`.

## Revision 4 changelog

All 14 findings in revision 3's review (`design-review.md` / `design-review.json`) are applied, each
as the prescribed `fix`. No token hex moved and no previously-verified ratio was recomputed; the only
new measured pairs are the three the findings called for. Two findings offered a choice, and the
option taken is recorded with the finding.

| # | Sev | Resolution | Where it landed |
| --- | --- | --- | --- |
| 1 | HIGH | **Option (a).** `PlaylistConfig.accentColor` and `bgColor` are **retained** (both are `required`, and the third construction site is the sealed `kalpataru_page.dart:1941`), and a new `fixedPalette` flag — default `false`, passed as `true` by that one sealed call site — selects between the role tokens and today's literals. Kalpataru therefore stays sealed, its only edit being that argument. The invariance assertion is restated as "slide 7 renders identically in both themes **with `fixedPalette: true`**", and the pre-existing hole it exposed (a sealed host rendering a theme-reading guest, true on `main` today) is closed by extending scan rule 6 with a second clause covering widgets a sealed file instantiates. The Kalpataru section's own `#C4622D` label (4.09:1 on its fixed white card) stays as-is and is named in "Out of this change" so the seal is not read as a clean bill of health. | new "`PlaylistConfig.fixedPalette`" subsection; "Per-card accent hues" resolution table; "Sealed fixed-palette screens"; scan rule 6b; invariants table; migration queue; "Tests that change" (+ a new `youtube_playlist_section_test.dart`); six-combination checklist; "Out of this change" |
| 2 | HIGH | `_overlayStyleFor` **moves** out of `_SpiritualAppState` into the new `lib/core/theme/system_overlay.dart` as public top-level `overlayStyleFor(Brightness)`, with its body taking the nav-bar color from `colors.background` (identical to the `scaffoldBackgroundColor` it read before) and absorbing `systemNavigationBarContrastEnforced: false` from step 6's literal. `main.dart` imports it. `now_playing_screen.dart` and `onboarding_screen.dart` capture `overlayStyleFor(themeManager.resolvedBrightness)` in `initState` and replay it in `dispose()`; neither calls `Theme.of(context)` anywhere, least of all during unmount. Rule 6a now states that reading the top-level `themeManager` inside a sealed file is permitted, because it is not a `BuildContext` lookup and does not produce a painted color. | new "Flutter-side overlay style" preamble + both snippets; architecture diagram; rule 3; `main.dart` wiring step 6; scan rules 5 and 6a; the scan allowlist's two overlay entries; "Testability" (unit case for `overlayStyleFor`) |
| 3 | MED | Five rows added to the `home_page.dart` migration table covering the three unassigned `AppTheme.tagBg` fills: `:1318`/`:1323` → `parchment`/`parchmentBorder` (or `primary`@**0.10**/@0.30 when `isVeryClose`), the `:1326-1334` 11px-bold label → `isVeryClose ? accentText : onParchmentMuted` (4.60/7.48 on the tint, 5.97/7.44 on parchment — the label was accent-as-text at **3.53:1**), and the `:1566`/`:1677` card fills → `parchment` with their `:1610`/`:1621` and `:1721`/`:1732` text children bound to `onParchment`/`onParchmentMuted`. Noted that all six `tagBg` sites now have a destination and that the light pixels do not move (`tagBg` and `parchment` light are both `#FFF3E8`), so the golden allowlist gains no fill row. | `home_page.dart` migration table + the paragraph after it |
| 4 | MED | The accent-tint cap applies to **any** accent tint, not only text-bearing ones. `:658` drops from 0.15 to 0.10, and its row is restated against the nested composite it actually paints (`primary`@0.10 over `primary`@0.10 over `surface` = `#F4E1D7` / `#422D22`), measuring **3.23 / 4.45** — new rows. Recorded that the 3.62/5.18 revision 3 quoted were the flat-0.10 ratios and that the real 0.15-nested figures were 3.05 / 4.09. The matrix test asserts two cap rows: accent-on-tint and accent-on-(tint-over-tint). | `youtube_playlist_section.dart` role table; the cap paragraph; invariants table; "Testability" contrast dump |
| 5 | MED | New bound pair `inverseSurface` / `onInverseSurface` (light `#323232`/`#FFFFFF` — today's exact values, zero light pixels move; dark `#3A332C`/`#E8E3DC`), with its measured row **12.82 / 9.74**. `offline_banner.dart`'s queue entry is restated from "(`warning` token)" to plate → `inverseSurface`, body/icon → `onInverseSurface`, Retry chip → `accentFill` + `onAccent` (5.20/6.39, already measured), and the design states plainly that the banner is **not** a warning-colored bar, so no `onWarning`/`onError`/`onSuccess` token is introduced. Token count 34 → **36**. | "Field signatures"; "Lines, icons, status" (token table, ratio table, new paragraph); "Other confirmed instances" (new bullet); migration queue; architecture diagram |
| 6 | MED | New "`ColorScheme` field → token" table in "Architecture", covering every field the review named (`outline`, `outlineVariant`, `onSurfaceVariant`, the `surfaceContainer*` ladder, `surfaceTint`, `errorContainer`/`onErrorContainer`, `inversePrimary`, `tertiary`/`onTertiary`, `scrim`, `shadow`) plus the new `inverseSurface` pair. "Why `flex_color_scheme` goes away" now states the SDK fallback chain (`color_scheme.dart:1050-1338`) that makes writing only the nine required fields produce a near-white dark `outline` and an accent `surfaceTint`. Two `ColorScheme`-named matrix rows added (`onSurfaceVariant \| surfaceContainerHighest` 5.80/6.48 and `outline \| surface` 3.88/3.69 — the already-measured token figures), plus a per-theme `ColorScheme` widget case. | "Architecture" (new subsection); "Why `flex_color_scheme` goes away"; "Lines, icons, status" matrix enumeration; "Testability" |
| 7 | MED | The 300 ms deadline moves **inside** `loadFromPrefs({Duration budget})` as a `Timer`-set `_loadWindowClosed` flag that makes a late completion a no-op, and step 4b drops its `.timeout` so there is one deadline. `hasStoredPreference` is set from the value **before** the window check, so a discarded late read still suppresses `migrateFromSecureStorage` instead of letting it re-notify; the palette for the launch is unaffected and the stored value applies from the next launch. The error table's timeout row is rewritten to describe that path. | "`ThemeManager` changes" (new snippet + two consequences); "Persistence"; `main.dart` wiring step 4b; error table; "Testability" unit list |
| 8 | NIT | Three citations corrected: `resolveIconColor` `:136-146` → **`:135-143`**; `_buildColorScheme` "lines 191-230" → **`:192-232`**; response #8's `main.dart:424` → **`:425`**, with the parenthetical that `:424` is `addListener(_onThemeChanged)`, reconciling it with the wiring snippet (which was already right). | "Other confirmed instances"; "Why `flex_color_scheme` goes away"; response #8; the wiring snippet's comment |
| 9 | NIT | The playlist header row is split: `:357`/`:367` → `onBackground` / `onSurfaceMuted` on **`background`** (16.22/14.61 and 6.26/7.60), `:561` → `onSurface` on `surface` (16.86/13.54), with a note that revision 3's single row named the wrong background for two of its three sites. | `youtube_playlist_section.dart` role table (last two rows) |
| 10 | NIT | The `profile_screen.dart` row is split into `:308` (chip fill `#E0F2F1` → `surfaceElevated`, ΔL 0.028, 1.031) and `:311` (`valueColor` `#00897B` → `success` `#2E7D32`, ΔL **0.038**, old↔new **1.188**), with the new value's already-measured 4.57 against `surfaceElevated` and the old teal's 3.73 on its chip stated, so the one visible light-mode hue change is on the golden allowlist by itself. | light-fill table + the paragraph after it |
| 11 | NIT | States that the legacy secure key **is** `ThemeManager.preferenceStorageKey` (`'theme_preference'`, `theme_manager.dart:123`), that the constant is retained with its doc comment retargeted to `SharedPreferences`, and that the stale `loadPersistedPreference` references at `:8-10`, `:50-51` and `:120-121` are updated when the method is removed. | "Persistence" (new paragraph) |
| 12 | NIT | `resolveIconColorFrom(AppColorTokens, bool?)` is introduced as the pure implementation (keeping the `selected == null → null` fall-through), the `:294-295` call site delegates to it, and `resolveIconColor(Brightness, bool?)` is kept as a thin adapter over it for its existing tests — so there is one implementation and no caller-less function. | "Other confirmed instances → `icon_registry.dart`"; "Testability" |
| 13 | NIT | `theme_mode` gets its consumer: `AppBar(title: Text(context.tr('theme_mode')))` on `ThemeSettingsPage`, asserted by the page's widget test. | "Where it lives"; "Testability" |
| 14 | NIT | New error-table row for `prefs.setString` failing inside `migrateFromSecureStorage` (recoverable, secure key not deleted, retries next launch, `debugPrint` only), plus an explicit statement in "Persistence" that the secure delete is strictly conditional on the prefs write succeeding. | error table; "Persistence" |

**One change no numbered finding asked for**, flagged rather than buried: the purple playlist
accent's dark-mode ratio is corrected from **2.26:1** to **1.84:1** (`#6A1B9A` on `#1E1A17`). The
review reported this under "Unverified / Wrong Assumptions" as the only ratio in revision 3 it could
not reproduce; I recomputed it and the review is right. Nothing downstream moves — the conclusion was
and is that the purple fails in dark and needs some change.
