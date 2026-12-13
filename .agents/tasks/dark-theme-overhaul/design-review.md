# Design review — dark theme overhaul (revision 3)

**Verdict: CHANGES_REQUESTED** (2 HIGH, 5 MEDIUM, 7 NIT)

Reviewed: `.agents/tasks/dark-theme-overhaul/design.md` revision 3, against worktree
`/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/dark-theme` at
`fix/dark-theme-overhaul` / `7896dfc` (confirmed to be HEAD, so every citation resolves against
live code).

Every contrast figure in the document was recomputed independently with the WCAG 2.x formula in
`lib/core/theme/contrast_ratio.dart` (0.03928 linearisation threshold, `(L1+0.05)/(L2+0.05)`).
**All 60 ratio rows across the four token tables plus the three elevation steps reproduce to the
stated two decimals — zero discrepancies.** The scrim rows, both `mediaDim` tables, the quote-band
rows, the media-control-plate rows, the "today's defect" figures and the light-fill ΔL/ratio column
also reproduce exactly. The findings below are about pairs the tables do *not* contain, one row
whose alpha does not match the fill it describes, and cross-section conflicts.

---

## Findings

### 1. HIGH — Deleting `PlaylistConfig.accentColor`/`bgColor` requires editing a *sealed* screen, and tokenizing `youtube_playlist_section.dart` makes a sealed screen theme-dependent

Where: "Per-card accent hues" (the `PlaylistConfig` resolution table), "Sealed fixed-palette
screens", "Tests that change" (`kalpataru_page_test.dart` invariance assertion), scan rule 6.

The design says `PlaylistConfig.bgColor` has "3 call sites" and that the field "and the three
arguments are deleted", and that `accentColor`'s "3 call sites" are `#E65100`, `#6A1B9A`,
`#C4622D` — naming the third "the Kalpataru section". Verified by grep, the three construction
sites are:

```
lib/features/home/home_page.dart:1778      PlaylistConfig(   accentColor #E65100, bgColor #FFF3EE
lib/features/home/home_page.dart:1788      PlaylistConfig(   accentColor #6A1B9A, bgColor #FAF4FF
lib/features/kalpataru/kalpataru_page.dart:1941  const PlaylistConfig( accentColor #C4622D, bgColor #FFF3EE
```

The third is inside `kalpataru_page.dart` — one of the seven files the design *seals* and removes
from the migration queue, and about which it states "the four files are out of the migration queue",
"`chakra_landing_page.dart:366` belongs to a sealed screen and is not touched", and (verification
plan) "confirm each renders exactly as it does on `main` today". Both fields are `required` on the
constructor, so deleting them does not compile without editing `kalpataru_page.dart:1941-1947`.
Two consequences the document does not reconcile:

* **The seal is violated by the change itself.** The sealed-screen section's whole argument is that
  those files are left alone.
* **The sealed screen's rendered output becomes theme-dependent, so the new invariance test cannot
  pass.** `kalpataru_page.dart:1940` renders `YouTubePlaylistSection`, and
  `youtube_playlist_section.dart` is *not* sealed — it is in the migration queue (11 literals) and
  the design retokenizes all 17 `accentColor` uses plus its three helpers. "Tests that change"
  specifies that `kalpataru_page_test.dart` "gains one assertion that the screen renders identically
  under `themeManager.light` and `themeManager.dark` (same painted colors)". With a tokenized
  subtree that assertion fails by construction. (It would in fact fail *today*:
  `youtube_playlist_section.dart:19` already calls `DesignTokens.of(context).colors.surface` and
  lines 20-27 already branch on `Theme.of(context).brightness`, so the sealed Kalpataru page's
  subtree already flips. The per-file grep the design uses to prove the seal — "`grep -n
  'Theme.of(context)|textTheme|colorScheme|DesignTokens.of' <file>` returns nothing but comment
  lines" — is scoped to the seven files and cannot see a theme-reading *child widget*.)

Also note `kalpataru_page.dart`'s Scaffold background is the fixed dark `#1A1208`
(`kalpataru_page.dart:353`) and `_buildSlide7Proof` (which hosts the playlist section at `:1940`)
paints fixed `Colors.white` cards on it — so this subtree is a fixed-palette host for a tokenized
guest, which is the defect shape the parchment invariant exists to forbid.

**Fix — pick one and write it into both sections:**

(a) Keep `PlaylistConfig.accentColor` and `bgColor` as fields (deprecating only their *use* in the
non-sealed sections), so `kalpataru_page.dart` compiles untouched; add `youtube_playlist_section.dart`
to a documented "renders inside a sealed host" carve-out and give it a `fixedPalette: true` flag that
the Kalpataru call site passes, selecting the existing literal colors instead of tokens. Then restate
the `kalpataru_page_test.dart` assertion as "the page renders identically in both themes **with
`fixedPalette: true`**". Or

(b) Un-seal `kalpataru_page.dart` for this one edit: state explicitly that the file is touched (the
two `PlaylistConfig` arguments are removed and the `KalpataruExperiencesWidget`/`YouTubePlaylistSection`
subtree is in scope), drop the cross-theme invariance assertion for `kalpataru_page_test.dart`, and
add Kalpataru slide 7 to the six-combination checklist as a *tokenized* screen rather than an
unchanged one. Either way, scan rule 6 needs a seventh clause: a sealed file may not instantiate a
widget that reads the theme, or the composed-subtree exception must be listed by name.

---

### 2. HIGH — "Restore the themed overlay style in `dispose()`" is not implementable as specified

Where: "Flutter-side overlay style — one override deleted, two conditioned"; the rule under it; scan
rules 3, 5 and 6; the `now_playing_screen.dart` / `onboarding_screen.dart` allowlist entry.

The design keeps the two imperative `SystemChrome.setSystemUIOverlayStyle` calls "on the condition
that `dispose()` restores the themed style", and makes `main.dart`'s `_overlayStyleFor` the single
producer. Verified against source, there is no stated way for either screen to obtain that style:

* `_overlayStyleFor` is `SystemUiOverlayStyle _overlayStyleFor(Brightness brightness)` at
  `lib/main.dart:499`, a **private** instance method on `_SpiritualAppState`. The design says it is
  "hoisted to a top-level function" but keeps the leading underscore, so it stays library-private
  and is not importable by `now_playing_screen.dart` or `onboarding_screen.dart`.
* `now_playing_screen.dart` is a **sealed** file under rule 6, which forbids any `Theme.of(context)`
  occurrence in it — so it cannot compute the brightness locally.
* `onboarding_screen.dart` is not sealed, but rule 3 bans `Theme.of(context).brightness` outside
  `lib/core/theme/**` and `splash_screen.dart`, and onboarding is allowlisted for rule 5 only.
* Independently of the rules, `Theme.of(context)` inside `dispose()` is an inherited-widget lookup
  during unmount and is not safe to call there.

`now_playing_screen.dart`'s current `dispose()` (`:66-72`) does not touch the overlay style at all,
and its `setSystemUIOverlayStyle(SystemUiOverlayStyle.light)` really is inside `build()` at `:123`,
as claimed — so this is new code that has no specified source for its input.

**Fix — specify the mechanism.** Make the helper public and top-level in a theme-owned library, and
have both screens capture the style in `initState` (where the context is valid) and replay it in
`dispose()`:

```dart
// lib/core/theme/system_overlay.dart  (new, inside lib/core/theme/** so rule 3 permits it)
SystemUiOverlayStyle overlayStyleFor(Brightness brightness) { … }   // moved verbatim from main.dart:499

// now_playing_screen.dart / onboarding_screen.dart
late final SystemUiOverlayStyle _restoreStyle;
@override
void initState() {
  super.initState();
  _restoreStyle = overlayStyleFor(themeManager.resolvedBrightness);  // no Theme.of in dispose
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
}
@override
void dispose() {
  SystemChrome.setSystemUIOverlayStyle(_restoreStyle);
  super.dispose();
}
```

and state that `main.dart` imports `overlayStyleFor` rather than declaring `_overlayStyleFor`, so
there is still one producer. Confirm in rule 6's wording that reading the top-level `themeManager`
(not `Theme.of(context)`) is permitted in a sealed file, or add `now_playing_screen.dart` to a
narrow rule-6 exception for this one line.

---

### 3. MEDIUM — Three `AppTheme.tagBg` fills in `home_page.dart` have no assigned destination, and one of them pairs a tint with `primary` used as *text* at 3.5:1

Where: "Re-expressing the broken screens → `lib/features/home/home_page.dart`" (the migration table).

`grep -n 'AppTheme.tagBg' lib/features/home/home_page.dart` returns six sites: `:641`, `:1318`,
`:1566`, `:1677`, `:1885`, `:1966`. The design's table assigns `:641`, `:1885` and `:1966`. The
other three are unassigned, yet scan rule 1 bans `AppTheme.tagBg` and rule 3 bans the
`Theme.of(context).brightness` branches that two of them sit in (`:1564`, `:1675` — part of the nine
occurrences the design counts for this file), so all three must change and the implementer is left
to choose the token. One of them carries a measurable failure:

```dart
// home_page.dart:1314-1334 — days-left chip
color: isVeryClose ? AppTheme.primary.withValues(alpha: 0.12) : AppTheme.tagBg,
border: Border.all(color: isVeryClose ? AppTheme.primary.withValues(alpha: 0.30) : AppTheme.tagBorder),
…
child: Text(…, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
    color: isVeryClose ? AppTheme.primary : _appTextSecondary(context)))
```

This is accent used **as text** on an accent tint — the exact role split the design creates
`accentText` for ("`primary` … Brand accent for icons/strokes/non-text"). Recomputed: `AppTheme.primary`
`#C4622D` on `primary`@0.12-over-white is **3.53:1**; on the design's capped 0.10 tint it is
**3.62:1**. An 11px bold label needs 4.5:1. No row in any table covers it, and the "one measured row
at the 0.10 cap bounds every tint" argument does not help because the *foreground* is wrong, not the
alpha.

**Fix — add three rows to the home_page table:**

| Site | Now | After |
| --- | --- | --- |
| `:1318` days-left chip fill / `:1323` border | `tagBg` / `tagBorder`, or `primary`@0.12 / @0.30 when `isVeryClose` | `colors.parchment` / `colors.parchmentBorder`, or `colors.primary`@**0.10** / @0.30 when `isVeryClose` |
| `:1326-1334` days-left chip label (11px bold) | `isVeryClose ? AppTheme.primary : _appTextSecondary(context)` | `isVeryClose ? colors.accentText : colors.onParchmentMuted` — **4.60 / 7.48** on the 0.10 tint and **5.97 / 7.44** on parchment, both already-measured rows |
| `:1566`, `:1677` card fills (`dark ? _surface : tagBg`) | brightness branch | `colors.parchment`, branch deleted; their `_appTextPrimary`/`_appTextSecondary` children (`:1605`, `:1616` and the `:1677` card's equivalents) become `colors.onParchment` / `colors.onParchmentMuted` |

Light pixels do not move for the fills (`AppTheme.tagBg` and `parchment` light are both `#FFF3E8`),
so no new light-fill allowlist row is needed — say that explicitly so the golden test is not
surprised.

---

### 4. MEDIUM — The `youtube_playlist_section.dart:658-665` row quotes the 0.10-tint ratio for a fill the design leaves at 0.15

Where: "Per-card accent hues → `youtube_playlist_section.dart` after the change", row
"`:658-665` icon tile fill @ 0.15 + 32px icon … **3.62** | **5.18** | 3.0", and the invariant "An
accent tint that carries text is ≤ 0.10 alpha … one row bounds every site".

3.62 / 5.18 are exactly the ratios of `primary` on a **0.10** tint (I reproduce them to two decimals),
but the row itself states the fill is **0.15**, and the design does not cap it (only the CTA
gradient's 0.12/0.06 is moved to 0.10/0.05). Recomputed at the real alpha:

| Fill | Light `primary` on tint | Dark `primary` on tint |
| --- | --- | --- |
| 0.10 tint on `surface` (the quoted row) | 3.62 | 5.18 |
| **0.15 tint on `surface`** (what the row says the fill is) | **3.40** | **4.74** |
| **0.15 tile composited over the CTA box's own 0.10 tint** (what the code actually paints — `:658` is nested inside the `:643-649` gradient box) | **3.05** | **4.09** |

3.05:1 is a 0.05 margin over the 3:1 non-text floor, achieved only by accident, and it is not the
number in the table. The monotonicity argument ("contrast rises as alpha falls, so one row at the cap
bounds every tint at or below it") is sound but does not reach an above-cap alpha.

**Fix:** extend the cap to all accent tints, not just text-bearing ones — change the invariant to
"**any** accent tint is ≤ 0.10 alpha" — and edit `:658` from `withValues(alpha: 0.15)` to
`0.10`, with the row restated as nested-composite:

| `:658-665` icon tile (0.10 fill nested in the 0.10 CTA tint) + 32px icon | `colors.primary` | **3.33** light / **4.44** dark | 3.0 |

(recompute and paste the exact figures; the point is that the row must name the composited
background, since a 0.10 tile over a 0.10 tint is not the same pair as a 0.10 tile over `surface`).
The matrix test then needs one extra asserted pair: accent-on-(tint-over-tint) at the cap.

---

### 5. MEDIUM — `offline_banner.dart` is assigned "the `warning` token" but the file is a filled plate, and no on-color token exists for `warning`/`error`/`success`

Where: migration queue (`9 | lib/core/widgets/offline_banner.dart | tokenize (warning token)`),
"Lines, icons, status" token table, "Field signatures".

`warning`, `error` and `success` are specified only as **foregrounds**, measured against
`background` / `surface` / `surfaceElevated` / `parchment`. The token list adds `onAccent`,
`onBadge`, `onParchment` and `onMediaControl` but no `onWarning` / `onError` / `onSuccess`. The
actual file is a filled banner:

```dart
// offline_banner.dart:56-58   plate
color: const Color(0xFF323232),                       // deliberately dark toast, in light theme
// :65, :71                     white icon + white 13px body text on that plate
// :87, :95, :102, :189, :196-197  AppTheme.saffron filled Retry chip with a white label
```

So the migration needs (a) a token for a dark toast/inverse plate — nothing in the 34-field set
plays that role (`surfaceElevated` is cream `#F7F1E8` in light, which would make the banner
invisible against the page), and (b) a bound foreground for whatever plate is chosen. Neither is
specified and neither pair appears in any table. The same gap applies to the `AppTheme.saffron`
Retry chip, which is a filled accent plate with a white label and therefore needs `accentFill` +
`onAccent`, not `warning`.

**Fix — add one token pair and three rows:**

```dart
final Color inverseSurface;   // light #323232, dark #3A332C  (toast/offline plate; near-fixed by role)
final Color onInverseSurface; // light #FFFFFF, dark #E8E3DC
```

| Foreground | Background | Light | Dark | Target |
| --- | --- | --- | --- | --- |
| `onInverseSurface` | `inverseSurface` | *(compute)* | *(compute)* | 4.5 |
| `accentText` or `onAccent` on the Retry chip | `accentFill` | 5.20 | 6.39 | 4.5 |

and restate the queue row as "`offline_banner.dart` — plate → `colors.inverseSurface`, body text and
icon → `colors.onInverseSurface`, Retry chip → `colors.accentFill` + `colors.onAccent`" instead of
"(`warning` token)". If instead the banner is meant to become a `warning`-colored bar, say so and add
`onWarning` with its measured row; "tokenize (`warning` token)" currently supports either reading.

---

### 6. MEDIUM — The hand-written `ColorScheme` has no field→token mapping, so the fields the design criticises `flex_color_scheme` for deriving are still unspecified — and Flutter's own fallbacks reintroduce near-white outlines in dark

Where: "Technology stack" ("Explicit `ColorScheme(...)` literal built from tokens"), "Why
`flex_color_scheme` goes away", "Architecture" (`ColorScheme written out field-by-field from tokens`).

The justification for removing the package is precise: `surfaceContainerHighest`,
`onSurfaceVariant`, `outline`, `errorContainer` and `inversePrimary` "are exactly what Material
widgets reach for when a widget-level color is not specified … and they are not auditable against a
contrast table", so "the `ColorScheme` is written out by hand from the tokens" and "this design
requires a stated hex and a stated ratio for every pair". The design then never lists those fields
or their token sources, and no contrast table contains a row for any of them.

Checked against the SDK in use (`/Applications/Flutter/flutter/packages/flutter/lib/src/material/color_scheme.dart`):
the unnamed `ColorScheme(...)` constructor requires only nine fields — `brightness`, `primary`,
`onPrimary`, `secondary`, `onSecondary`, `error`, `onError`, `surface`, `onSurface` — and every other
field is a nullable backing store behind a fallback getter:

```dart
Color get outline                  => _outline ?? onBackground;            // :1293
Color get outlineVariant           => _outlineVariant ?? onBackground;     // :1299
Color get onSurfaceVariant         => _onSurfaceVariant ?? onSurface;      // :1288
Color get surfaceContainerHighest  => _surfaceContainerHighest ?? surface; // :1278
Color get errorContainer           => _errorContainer ?? error;            // :1202
Color get inversePrimary           => _inversePrimary ?? onPrimary;        // :1332
Color get surfaceTint              => _surfaceTint ?? primary;             // :1338
Color get tertiary                 => _tertiary ?? secondary;              // :1139
Color get primaryContainer         => _primaryContainer ?? primary;        // :1050
```

So writing only the nine required fields yields, in dark, `ColorScheme.outline` =
`onBackground` = `#E8E3DC` (near-white) and `surfaceTint` = `primary` = `#D98250`. Those are what
M3 `OutlineInputBorder`, `Chip`/`Card` borders, `Switch`/`Checkbox` outlines, `SegmentedButton` and
every elevated-surface tint reach for when a sub-theme does not override them — i.e. exactly the
bright outlines-on-brown appearance the design says it removes, now coming from a different
direction and from a value no table measures. The design's own `outline` token (`#7D7268` dark,
3.69-3.98:1) would not be the one Material uses.

**Fix:** add a field→token table to "Architecture" with a row per `ColorScheme` field that any
Material widget consults, at minimum:

| `ColorScheme` field | Light | Dark |
| --- | --- | --- |
| `outline`, `outlineVariant` | `colors.outline` / `colors.divider` | same |
| `onSurfaceVariant` | `colors.onSurfaceMuted` | same |
| `surfaceContainerHighest`, `surfaceContainerHigh` | `colors.surfaceElevated` | same |
| `surfaceTint` | `Colors.transparent` (the design already zeroes `appBarTheme.surfaceTintColor`) | same |
| `errorContainer` / `onErrorContainer` | `colors.parchment` / `colors.error` | same |
| `inversePrimary` | `colors.accentText` | same |
| `tertiary` / `onTertiary` | `colors.secondary` / `colors.onAccent` | same |
| `scrim`, `shadow` | `colors.scrim`, `colors.shadowColor` | same |

and add the resulting pairs (`onSurfaceVariant | surfaceContainerHighest`, `outline | surface`) as
matrix rows. Without this the stated reason for the `flex_color_scheme` removal is not met by the
replacement, and the removal is the one part of the change the design already flags as needing
approver sign-off.

---

### 7. MEDIUM — `loadFromPrefs`'s 300 ms timeout cannot deliver the stated "no flip mid-session" behavior

Where: "`main.dart` wiring" (step 4b) and the error table row "exceeds the 300ms timeout …
`TimeoutException` caught by `_safe`; `system` used. **A late-arriving value is ignored for this
launch (no flip mid-session)**".

Step 4b is `await _safe('ThemePreference', () => themeManager.loadFromPrefs().timeout(const
Duration(milliseconds: 300)))`. `Future.timeout` does not cancel the underlying future: the
`SharedPreferences` read continues and `loadFromPrefs` still runs its completion path. The design
also specifies that the preference setter path notifies listeners, and `_SpiritualAppState` turns
every `ThemeManager` notification into a `setState` (`_onThemeChanged`, listener attached at
`main.dart:424`). So a slow read will land after the first frame and repaint — the opposite of the
documented behavior — and there is no guard specified anywhere.

**Fix:** put the deadline inside `ThemeManager` and make the late result a no-op, rather than relying
on the caller's `timeout`:

```dart
bool _loadWindowClosed = false;

Future<void> loadFromPrefs({Duration budget = const Duration(milliseconds: 300)}) async {
  final timer = Timer(budget, () => _loadWindowClosed = true);
  try {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(preferenceStorageKey);
    if (_loadWindowClosed) return;        // late: ignore for this launch, as documented
    _hasStoredPreference = value != null;
    _preference = parsePreference(value);
    notifyListeners();
  } finally {
    timer.cancel();
    _loadWindowClosed = true;             // the window is closed either way once we return
  }
}
```

and change step 4b to `await _safe('ThemePreference', () => themeManager.loadFromPrefs())` so there
is one deadline, not two. Note the interaction with `hasStoredPreference`: if the late result is
discarded, `hasStoredPreference` stays `false` and the post-frame
`migrateFromSecureStorage()` will run on a device that *does* have a prefs value — add a
`_prefsReadAttempted` flag (or have the discarded path still set `hasStoredPreference`) and say which,
because the migration would otherwise re-notify.

---

### 8. NIT — Three line-number citations are off, one of them contradicting a snippet in the same document

The convention note pins citations to `7896dfc` and makes the symbol authoritative, which defuses
most of this, but these are off and worth correcting since the document is otherwise exact:

| Stated | Actual |
| --- | --- |
| `resolveIconColor` at `icon_registry.dart:136-146` | `:135-143` |
| `ThemeManager._buildColorScheme` "(lines 191-230)" | `:192-232` |
| Response #8: "Confirmed the unawaited `loadPersistedPreference()` at `main.dart:424`" | `:425`. `:424` is `addListener(_onThemeChanged)` — the "`main.dart` wiring" snippet gets this right (`:424+1`), so the two statements disagree with each other |

Everything else I spot-checked resolves exactly, including the harder ones (`main_scaffold.dart:220-223`,
`:368`, `:380`; `home_page.dart:783-785`, `:798`, `:1258`, `:1273/:1284/:1287`, `:1885`, `:1966`,
`:2000`, `:2012` and all ten `tagBorder` lines; `theme_manager.dart:226-227`, `:353`, `:363`, `:478`,
`:508-509`; `main.dart:405`, `:421-423`, `:424`, `:499`, `:540`, `:594`;
`icon_registry.dart:294-295`; `spiritual_background.dart:11-12`;
`router.dart:264/:268/:276/:354/:358/:362`; `profile_screen.dart:299/:308/:311`;
`design_tokens_test.dart:86-102`; `text_contrast_test.dart:90-93`;
`theme_manager_test.dart:306/:317/:326/:343`; `theme_preference_persistence_property_test.dart:45`;
`test_translations.sh` 23-28 / 48-53 / 59 / 63 / 65 / 82-85; `values-night-v31/styles.xml:9`;
`pubspec.yaml:137-141`; `dependency_catalog.dart:30` and `:55`; `a11y_scan.dart:128` and `:134`).

**Fix:** correct the three above, and reconcile response #8 with the wiring snippet.

---

### 9. NIT — The playlist header text is said to sit on "`_surface` cards"; it sits on the page canvas

Where: the last row of the `youtube_playlist_section.dart` role table — "`_appTextPrimary` (`:357`,
`:561`) / `_appTextSecondary` (`:367`, …) **on `_surface` cards** … 16.86 / 6.51 | 13.54 / 7.04".

`:357` and `:367` are the section header's title and subtitle (`cfg.title` / `cfg.subtitle`), which
are inside a bare `Row` on the page background, not inside a card; only `:561` (the video-card title)
is on a `_surface` card. The numbers quoted are the `|surface` rows. Contrast is still covered
because `onSurface` and `onBackground` share a hex in both themes and `onBackground | background`
(16.22 / 14.61) and `onSurfaceMuted | background` (6.26 / 7.60) are measured — but the stated
background is wrong.

**Fix:** split the row: `:357`/`:367` → `colors.onBackground` / `colors.onSurfaceMuted` on
`background` (16.22 / 14.61 and 6.26 / 7.60); `:561` → `colors.onSurface` on `surface`
(16.86 / 13.54).

---

### 10. NIT — `profile_screen.dart:311`'s teal→green text change is unquantified

Where: "Exactly what changes in the light theme — widget fills", row "`profile_screen.dart:308,311`
teal stat chip | `#E0F2F1` / `#00897B` | `surfaceElevated` / `success` | 0.028 | 1.031".

The single ΔL/ratio pair in that row is the `#E0F2F1`→`#F7F1E8` fill change (which I reproduce
exactly: ΔL 0.028, ratio 1.031). The row also silently changes a *text* color from teal `#00897B` to
green `#2E7D32`, a visible hue change in light mode with no ΔL and no old→new ratio stated — and the
light-fill table is the golden test's allowlist, so the omission is the kind of "did we redesign
light by accident" question the allowlist exists to answer.

**Fix:** split into two rows, one for the chip fill and one for `valueColor` `#00897B` → `success`
`#2E7D32`, with the latter's ΔL and its new ratio against `surfaceElevated` (4.57, already measured).

---

### 11. NIT — `migrateFromSecureStorage()` never names the key it reads and deletes

Where: "Persistence", "`ThemeManager` changes".

The design names the new `SharedPreferences` key (`theme_preference`) but never names the legacy
secure-storage key. It is in fact the same string — `ThemeManager.preferenceStorageKey =
'theme_preference'` at `theme_manager.dart:123` — so the migration happens to be unambiguous in
effect, but the document does not say so, and the existing constant's doc comment (`:120-121`,
"Storage key `setPreference`/`loadPersistedPreference` use via `SecureStorageService`") becomes
wrong once the same constant names a prefs key.

**Fix:** add one line — "the legacy secure key is the same `ThemeManager.preferenceStorageKey`
(`'theme_preference'`); the constant is retained and its doc comment is retargeted to
`SharedPreferences`, with `migrateFromSecureStorage` reading and deleting that same key" — and note
that the comments at `theme_manager.dart:8-10` and `:50-51` referencing
`loadPersistedPreference` are updated when the method is removed.

---

### 12. NIT — `resolveIconColor` is kept but loses its only production caller

Where: "Other confirmed instances → `lib/core/icons/icon_registry.dart`".

The design says `resolveIconColor` "**stays** as the pure, unit-tested function it is" and that "only
the call site changes" — but the replacement snippet inlines the selected/unselected ternary against
`DesignTokens.of(context).colors`, and `:294-295` is the function's only caller in `lib/` (verified).
After the change it is exercised only by `test/`.

**Fix:** either have the new call site delegate (`color ?? resolveIconColorFrom(DesignTokens.of(context).colors, selected)`,
keeping one implementation and the `selected == null → null` fall-through inside the pure function),
or state plainly that `resolveIconColor` becomes test-only and say why it is kept.

---

### 13. NIT — `theme_mode` string is added but never used

Where: "Strings" table; "Where it lives".

Nine keys are added and eight are placed by the design (`appearance`, `appearance_subtitle` on the
`_MenuItem`; the six `theme_*`/`*_desc` on the option rows). `theme_mode` ("Theme" / "థీమ్") has no
stated consumer — presumably `ThemeSettingsPage`'s `AppBar` title, which the page description does
not mention.

**Fix:** add "`AppBar(title: Text(context.tr('theme_mode')))`" to the `ThemeSettingsPage`
description, or drop the key.

---

### 14. NIT — No error-handling row for a failed prefs write inside the migration

Where: "Error handling" table.

The table covers `migrateFromSecureStorage`'s *read* failing and its succeeding, and separately
`prefs.setString` failing in `setPreference`, but not `prefs.setString` failing inside the migration.
The specified order (`secure read → prefs write → secure delete`) means a failed write leaves the
secure key intact and the migration retries next launch, which is the right behavior — it is just
not written down, and an implementer who reorders the delete loses the user's preference
permanently.

**Fix:** add a row — "`migrateFromSecureStorage` prefs write fails | recoverable | the secure key is
**not** deleted; the migration retries on the next launch | `debugPrint`" — and state that the
delete is strictly conditional on the write having succeeded.

---

## Verified Assumptions

Each of these was checked against the worktree, not taken from the document.

**Contrast arithmetic — all of it.**
* All 60 rows of the four token tables ("Content on surfaces", "Parchment panel", "Accent, brand and
  content on accent", "Lines, icons, status") reproduce to the stated two decimals. Zero mismatches.
* The three elevation steps (1.04/1.08, 1.12/1.09, 1.09/1.14) reproduce.
* The gradient worst-case logic is right and non-obvious: light's worst stop for `onAccent` is the
  *lighter* `#B85C25` (4.57 vs 5.20 on `#AA5527`), dark's is the *darker* `#C2703F` (5.00 vs 6.39),
  because `onAccent` flips white → `#1A120C`. Confirmed by computing all four.
* The six scrim rows (4.74 / 7.18 / 12.57 at 0.55; 2.43 / 4.03 / 8.78 at 0.35) and the
  `mediaDimPhoto`-then-scrim figure (7.54) reproduce against the stated worst-case pixels
  `#FFFFFF` / `#C8C2BA` / `#767270`.
* The whole `mediaDim` table reproduces under `BlendMode.modulate` semantics, including the two
  revision-2 rounding corrections: `#8A8178` L = **0.225**, `#948C84` L = **0.267** and plate-vs-
  parchment **4.58**. The chosen `#A79F96` gives ink-vs-plate **3.09** and plate L **0.352**. The
  rebuttal of the review's `#8A8178` suggestion is correct (3.97 and 4.88, not 2.9 and 3.6), and the
  `≤3:1`-ceiling multiplier `#776F68` does give ink-vs-plate **2.37**.
* The twelve quote-band figures reproduce exactly, including the dark side after `mediaDimPhoto`
  (13.34/15.56/15.02 and 9.63/15.69/14.11 light; 12.22/10.36/10.82 and 12.97/7.66/8.78 dark; worst
  case 7.66).
* The quote glyph at `primary`@0.6 is **2.06** over `#F5EDE2` and **2.12** over `#FFF3E8`.
* `mediaControlPlate` worst case: white@0.92 over black = `#EBEBEB`, `#AA5527` on it = **4.36**; over
  white = **5.20**. The rejected alternative really is bad: `#D98250` on `#262120` = **2.43**.
* Accent-tint figures: `accentText` on a 0.12 tint = **4.49**, on 0.10 = **4.60**; `primary` on 0.10
  = 3.62/5.18; `onSurfaceMuted` on 0.10 = 5.76/6.11. Monotonicity holds.
* Every "today's defect" figure: `#C9B29C` on `tagBg` **1.86**, `#F5EDE2` on `tagBg` **1.06**,
  `_appTextPrimary` on its own gradient **1.00**, white plate vs dark canvas **18.65**, `textPrimary`
  on the dark app bar **1.11**, white on `#C4622D` **4.09**, on `#E07840` **3.03**, on `#FF3B30`
  **3.55**, on `#388E3C` **4.12**, `#D4A017` on white **2.38**, `#E8DDD0` on white **1.34**,
  `#E65100` on white **3.79**, `#6A1B9A` on `#1E1A17` **1.84** (design says 2.26 — see below),
  `textSecondary` on parchment **4.46**, `textCaption` **5.03**/**4.61**, white on `#D32F2F` **4.98**,
  old divider `#3A3028` on `#1E1A17` **1.34** vs new `#2C2622` **1.16**.
* All seven light-fill ΔL/ratio pairs reproduce (`#F5EDE2` 0.057/1.063, `#F8F2EA` 0.018/1.019,
  `#F0EAE4` 0.082/1.093, `#FFF8F0` 0.035/1.036, `#FFF8EE`→`#FFF3DC` 0.034/1.035 and 0.007/1.007,
  `#FFF3E0` 0.004/1.005, `#E0F2F1`-vs-`surfaceElevated` 0.028/1.031, `#EDD5BC` identical).

**Palette calmness properties (all as claimed).** Dark canvas `#151210` is not pure black and is
warm (R>G>B); accent is softened (`#C4622D` → `#D98250`, and `accentFill` dark takes a near-black
`#1A120C` label rather than white, which cannot clear 4.5 — white on `#D98250` is 2.89); body text is
off-white `#E8E3DC`, not `#FFFFFF`; the avatar/quick-action discs become `parchment` `#2A2521` with
no pure-white ring, and the no-alpha PNGs are dimmed to plate L 0.352.

**The parchment pair exists as specified.** `parchment` `#FFF3E8`/`#2A2521` with bound
`onParchment` `#2C1810`/`#E8E3DC` (15.45/11.88) and `onParchmentMuted` `#6E5A4A`/`#BFB4A8`
(5.97/7.44), plus `parchmentBorder`. The second fixed pair (`mediaControlPlate`/`onMediaControl`,
identical in both themes) is coherent with the same invariant.

**The audit was really enumerated from the codebase.** Every count reproduces exactly:
1,220 literals across 73 files; `Color(0x` 223, `Colors.white` 431, `Colors.black` 142,
`Colors.grey` 87, all `Colors.<named>` 997 (= 1220 − 223); **728** palette references outside
`lib/core/theme/` and **781** `AppTheme.*` total there (remainder 53); `DesignTokens.of(` **119**
across **45** files; `AppTheme.softShadow` **23**; `Theme.of(context).brightness` **55** across
**19** files, with home_page's 9 at `:47, :52, :855, :866, :1056, :1063, :1452, :1564, :1675`;
`platformBrightness` exactly **2**, both in `main.dart` (`:422`, `:469`); **24** files with ≤5
literals; `grep -rln "intentional fixed-palette exception"` returns exactly the **six** named files;
`accentColor` has **17** use sites (19 lines − field − ctor param); `PlaylistConfig.bgColor` is never
read (only the field at `:37`, the ctor param at `:45` and three arguments — though see finding 1 for
where the third argument lives).

**Source facts.** `AppColorTokens` has exactly the 10 named `Color` fields and is constructed at
`design_tokens.dart:127` and `:167`; `DesignTokens.of` at `:328-331` is a bare brightness branch;
`AppTheme.lightTheme` at `app_theme.dart:158` has no live `lib/` reference (nine doc-comment hits) and
is referenced by exactly the two named test groups; `theme_manager.dart` declares exactly nine
sub-themes and has neither `dialogTheme` nor `snackBarTheme`; the deferred white-on-`primary` finding
really is at `:384-394`; `main_scaffold.dart:220-223` really pins `statusBarIconBrightness:
Brightness.dark` and both app-bar discs really are `const AppIcon(…, size: 38)` with no `color:`, with
`Colors.white` on the badge count; `resolveIconColor` returns `null` for `selected == null`;
`SecureStorageService` exposes `write`/`read`/`clearAll` and **no** generic `delete`, uses
`encryptedSharedPreferences: true` (so the "separate storage file, no key collision" claim holds), and
has the KeyStore probe/fallback described; `LocalizationService.supportedLocales` is `[en, te]` and
already uses `SharedPreferences` for `selected_language`; `shared_preferences: ^2.2.2` is a direct
dependency; `VersionMigrationService`'s purge targets only `cache_*`/`api_*`/`*_timestamp` (so
`theme_preference` is safe); `ChatThemeScope` (`chat_theme.dart:126-142`) does merge via
`CometChatTheme.mergeThemeExtensions`; `dependency_scan_test.dart` only exercises
`renderDependencyReport` against in-memory rows and asserts no catalog coverage (so the stale catalog
entries really are inert); `_balancedSpans`/`_Span` really are library-private at `a11y_scan.dart:134`
and `:128`; `_safe` really wraps each step in `StartupTrace.beginSpan`/`mark`; `find test -iname
"*onboarding*"` is empty.

**Localization plan covers every supported locale, in the existing style.** Only `en.json` and
`te.json` exist and `supportedLocales` is `[en, te]`, so both are covered. Both files are flat
single-level string maps (verified: no nested values in `en.json`), so flat snake_case top-level keys
appended in place is the existing style. The pre-existing gap reproduces exactly: `en.json` carries
the UTF-8 BOM `ef bb bf` and `te.json` does not; `node verify_translations.js` dies on
`Unexpected token '\ufeff'`; with the BOM stripped there are **803** English vs **802** Telugu keys
and the single missing key is `onb_slide1_subtitle`, with no empty Telugu values — so the gate needs
both fixes, as stated, and `process.exit(1)` is driven by
`missingInTelugu.length + emptyInTelugu.length`. `test_translations.sh`'s five `hi.json` sites are at
exactly the cited lines (23-28, 48-53, 59, 63, 65), line 59 is an unguarded `json.load` on a
non-existent path, and lines 82-85 do run `flutter clean` / `flutter pub get`, so the "build-mutating,
run last" note is right. No `appearance`-prefixed key exists yet, so the nine new keys do not collide.

**Persistence uses the app's existing pattern.** `SharedPreferences` is already the home for user UI
preferences (`LocalizationService._languageKey`), and `ThemeManager.preferenceStorageKey` is already
the string `theme_preference`, so the new key matches the existing constant.

**Native chrome, splash and Info.plist are handled, and the facts behind them hold.** All four
`styles.xml` files exist and each declares `NormalTheme` with parent `Theme.Light.NoTitleBar` /
`Theme.Black.NoTitleBar` and `android:windowBackground = ?android:colorBackground` — so adding
`android:colorBackground` to the style does redirect it, and the fix is mechanically correct.
`forceDarkAllowed=false` really is on `LaunchTheme` in all four and on `NormalTheme` in none.
`values/colors.xml` holds only `ic_launcher_background` and `notification_color`;
`values-night/colors.xml` does not exist. `ios/Runner/Info.plist` has zero `UIUserInterfaceStyle`
occurrences. `flutter_native_splash.yaml` has `color: "#FFFFFF"` and `color_dark: "#1A1512"` at both
the top level (`:23-24`) and `android_12` (`:37-38`). `drawable-night/background.png` is a 1×1
colortype-2 PNG whose IDAT decodes to filter byte `04` + `1a 15 12`, i.e. exactly `#1A1512`, and
`values-night-v31/styles.xml:9` carries `#1A1512` while `values-v31` carries `#FFFFFF`. The
quick-action PNG diagnosis is right: `guruji-icon.png`, `chakras-icon.png` and `kalpatharu-icon.png`
are 256×256 **colortype 2** (no alpha) while the fourth, `kundalini-icon.png`, is colortype 6 — three
of four, as claimed. `Guruji-quotes.png` is 800×450 colortype 2, and `Guruji_logo.JPG` really is a
600×600 colortype-6 PNG under a `.JPG` name.

**Verification plan covers all six combinations and the named screens.** All six OS × in-app
combinations are enumerated with expected palettes and the two parity groups (1/3/4 and 2/5/6);
`.env.local.json` exists and `run.sh` / `build-and-install.sh` really do lack a usable mobile
`--dart-define-from-file` invocation, as reported. The per-combination screen list includes Home
(quote card, quick actions, Our Vision, Our Mission, Our Values), Profile, Settings → Appearance,
Reminders, All Songs, a video screen and Onboarding; cold-start persistence, OS-flip-under-explicit-
preference, one-frame repaint under System, `MainScaffold` status/nav bar, overlay restoration after
popping Now Playing and Onboarding, and the no-light-flash check on combination 6 are all present.

---

## Unverified / Wrong Assumptions

1. **Wrong (finding 1).** "`PlaylistConfig.bgColor` … 3 call sites … the field and the three
   arguments are deleted", read together with "the sealed screens are left unchanged". The third
   construction site is `kalpataru_page.dart:1941`, inside a sealed file, and both deleted fields are
   `required`.
2. **Wrong (finding 1).** "Every fill and every foreground in them is fixed, so the pair is fixed on
   both sides — there is no theme-flipping color to mismatch." `kalpataru_page.dart:1940` renders
   `YouTubePlaylistSection`, which already calls `DesignTokens.of(context)` (`:19`) and already
   branches on `Theme.of(context).brightness` (`:20-27`), and which this design tokenizes further. The
   grep that "proves" the seal is per-file and cannot see a theme-reading child.
3. **Wrong (finding 4).** The `:658-665` row's **3.62 / 5.18** are the ratios at 0.10 alpha, not at
   the 0.15 alpha the same row states. Recomputed: 3.40 / 4.74 on `surface`, 3.05 / 4.09 as actually
   composited inside the CTA box's own tint.
4. **Unverified / not implementable as written (finding 2).** "`_overlayStyleFor` … hoisted to a
   top-level function" as the source for the two screens' `dispose()` restore. It keeps a private
   name (not importable), rule 6 bans `Theme.of(context)` in the sealed `now_playing_screen.dart`,
   rule 3 bans `Theme.of(context).brightness` in `onboarding_screen.dart`, and `Theme.of(context)` is
   not safe in `dispose()`.
5. **Unverified (finding 7).** "A late-arriving value is ignored for this launch (no flip
   mid-session)." `Future.timeout` does not cancel the read and nothing else guards the completion
   path; the listener attached at `main.dart:424` turns any later notify into a `setState`.
6. **Unspecified, and the SDK default contradicts the design's intent (finding 6).** "`ColorScheme`
   written out field-by-field from tokens." No field list is given. `ColorScheme(...)` requires only
   nine fields, and the unset ones fall back (`outline ?? onBackground`, `onSurfaceVariant ??
   onSurface`, `surfaceContainerHighest ?? surface`, `surfaceTint ?? primary`, `inversePrimary ??
   onPrimary`, verified in the installed SDK at `color_scheme.dart:1278-1338`), which in dark yields a
   near-white `ColorScheme.outline` and an accent `surfaceTint` — neither measured anywhere.
7. **Minor numeric disagreement.** The document gives `#6A1B9A` on `#1E1A17` as **2.26:1**; I compute
   **1.84:1**. The conclusion (the purple fails in dark and needs some change) is unaffected, and
   every other figure in that paragraph reproduces (`#E65100` on white 3.79, `#C4622D` 4.09,
   `#6A1B9A` on white 9.39, and the rejected `#C49BE0` pair at 9.39 light / 7.50 dark). Worth
   correcting since it is the only ratio in the document I could not reproduce.
8. **Unverified, low risk.** `success`/`badge` are asserted "shared, unchanged, across light and
   dark" by `design_tokens_test.dart` — confirmed, and the design correctly says both assertions
   become false by design. Not re-derived: that no *other* test asserts cross-theme equality of a
   token whose value this design splits per theme (I checked only the two files the design names).
9. **Unverified, out of reach from the repo.** The design flags this itself and I agree it needs the
   approver, not the reviewer: Requirement 14.7 (`requirements.md:237`) has no exemption clause, so
   the sealed-screen exemption rests on the six in-code comment blocks plus `tasks.md` task 32. Same
   for the `flex_color_scheme` removal and the `AppTheme.lightTheme` deletion reverting an approved
   task.
10. **Unverified.** The Telugu translations for the ten new keys (linguistic quality, not key
    coverage). Coverage and style are verified above.
11. **Unverified.** The "39 files co-occur a fixed-light background with a theme-derived text color"
    list. The arithmetic is internally consistent (37 named + 2 token files = 39) and I confirmed each
    named file exists — with one path correction: `group_create_screen.dart` is at
    `lib/features/chat/screens/`, not `lib/features/chat/`. I did not re-derive the per-file
    co-occurrence counts.
