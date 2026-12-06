# Footer-flush-bottom — verification (iteration 2)

This supersedes the previous verification.md. The review (`review.json`)
found that the prior fix (commit `cf8060d`, native
`WindowCompat.setDecorFitsSystemWindows` + `window.isNavigationBarContrastEnforced
= false` in `MainActivity.onCreate()`) did not actually close the gap —
the "after" screenshots were pixel-identical to the "before" ones — and
asked for the real root cause of why 3-button nav specifically
mis-renders the bottom inset.

## Environment

- Flutter 3.38.5 (stable), Dart 3.10.4.
- `android/app/build.gradle.kts` → `targetSdk = flutter.targetSdkVersion` →
  36 (Android 16), from the bundled Flutter Gradle plugin.
- Devices: `emulator-5554` (sdk gphone16k arm64, Android 17 / API 37),
  iPhone 17 Pro simulator (iOS 26.2, `9F83A07B-6E8A-4E74-8A99-7F398C3C531F`).

## Re-investigation — why the first fix was a no-op

1. Confirmed the bug still reproduces with the iteration-1 native fix in
   place: on `emulator-5554` with 3-button nav enabled
   (`adb shell cmd overlay enable com.android.internal.systemui.navbar.threebutton`),
   the Home tab's footer still shows a ~126px (48dp) cream-colored strip
   below the white nav bar, with the system's gray 3-button icons floating
   on top of it — pixel-sampled `(253,250,245)`/`(254,251,246)`, i.e.
   `AppTheme.cream` (`0xFFFEFAF4`), not the footer's white
   `colors.surface` (`0xFFFFFFFF`).
2. Instrumented `_buildBottomNav`'s outer `Container` with a `GlobalKey` and
   an `addPostFrameCallback` that logs the actual laid-out `RenderBox`
   size/position:
   `DEBUG_NAVBOX size=Size(411.4, 130.0) topLeft=Offset(0.0, 793.4)
   screenHeight=923.4285714285714 dpr=2.625`. `topLeft.y + size.height ==
   screenHeight` exactly (793.4 + 130.0 = 923.4), and in physical pixels
   that's the literal last row of the 2424px-tall display. **Dart-side
   layout is already 100% correct** — the widget really is sized and
   positioned to reach the true screen edge, with `SafeArea`'s 48dp bottom
   padding correctly computed from `MediaQuery.padding.bottom = 48.0`
   (also confirmed by a temporary debug print at the same call site).
3. Temporarily swapped the Container's `color` to a debug `Colors.limeAccent`
   and rebuilt: the bottom 48dp strip changed from cream to a color
   consistent with lime blended underneath an ~80%-opaque, separately
   painted layer (solving `base·(1−a) + lime·a = measured` for R/G/B gave
   `a ≈ 0.19–0.20` independently for all three channels) — i.e. something
   *outside* the Flutter widget tree paints an ~80% opaque scrim over the
   app's own correctly-rendered pixels in exactly that 48dp strip,
   regardless of what color the app draws there.
4. That "something" is documented directly in the Flutter engine source
   Flutter already ships
   (`engine/.../PlatformPlugin.java`, around `setSystemChromeEnabledSystemUIMode`):
   > "SDK 29 and up will apply a translucent body scrim behind 2/3 button
   > navigation bars to ensure contrast with buttons on the nav and status
   > bars, **unless the contrast is not enforced in the overlay styling**."
   — i.e. Android's own edge-to-edge contrast scrim, which is controlled
   through `SystemChromeStyle.systemNavigationBarContrastEnforced`
   (`PlatformPlugin.java` only calls
   `window.setNavigationBarContrastEnforced(...)` when that Dart-sourced
   field is non-null). The app's existing `SystemUiOverlayStyle` in
   `lib/main.dart` never set this field, so it stayed at the Android
   default (`true`) for the life of the window — the native
   `window.isNavigationBarContrastEnforced = false` set directly in
   `MainActivity.onCreate()` (iteration 1) either never took effect this
   early (window/decor not attached yet) or was superseded by the
   engine's own per-resume `updateSystemUiOverlays()` →
   `setSystemChromeSystemUIOverlayStyle(currentTheme)` sync, which only
   *preserves* whatever the last Dart-sourced value was (never resets a
   null field to `true`, but also never picks up a native-only change
   that Dart never requested).

## Root cause

Android's own **edge-to-edge navigation-bar contrast-enforcement scrim**
(`Window.isNavigationBarContrastEnforced`, default `true` on API 29+) was
never turned off through the channel Flutter's embedding actually
re-applies on every overlay-style sync — `SystemChromeStyle.systemNavigationBarContrastEnforced`
from Dart's `SystemUiOverlayStyle`. The app's `systemNavigationBarColor:
AppTheme.white` request is silently ignored on `targetSdk 36` (Android 15+
no longer honors `Window.navigationBarColor` for edge-to-edge apps), so the
OS falls back to drawing its default translucent contrast scrim over the
true bottom inset — visible as a solid, cream/background-colored band
under 3-button navigation (tall enough, ~48dp, to be obviously visible)
and invisible-by-coincidence under gesture navigation (the gesture pill's
inset is thin enough that the same scrim wasn't visually distinguishable
in the before/after comparisons, though it was present there too). The
Dart-side layout (`SafeArea(top:false)` + `Container(color:
colors.surface)` in `_buildBottomNav`) was already correct — confirmed via
direct `RenderBox` measurement — so this was never a Dart layout bug.

## Fix

**`lib/main.dart`** (the actual fix): added
`systemNavigationBarContrastEnforced: false` to the `SystemUiOverlayStyle`
passed to `SystemChrome.setSystemUIOverlayStyle` in `_runInitialization()`.
This is the one field `PlatformPlugin.java` re-applies via
`window.setNavigationBarContrastEnforced(false)` on every overlay-style
sync (every resume/config change), so it reliably disables the scrim for
the life of the app, on every Android version and every navigation mode,
regardless of whether `systemNavigationBarColor` itself is honored.

**`android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt`**: kept
`WindowCompat.setDecorFitsSystemWindows(window, false)` (harmless, matches
Android's own migration guidance for explicit edge-to-edge). Removed the
native `window.isNavigationBarContrastEnforced = false` call added in
iteration 1 — confirmed ineffective by this investigation, and misleading
to keep since the actual fix lives in Dart's `SystemUiOverlayStyle`.
Updated the comment to document why.

No changes to `lib/core/widgets/main_scaffold.dart`'s `_buildBottomNav`
(`SafeArea(top: false)` + `Container(color: colors.surface)` +
`Positioned(bottom: 0)`) — already proven correct by direct measurement.
Nav tap targets are unaffected (icons sit in `SizedBox(height: barHeight)`
above the `SafeArea`-added padding; only the background extends into the
inset).

No change to iOS — it was already flush (home-indicator safe-area handling
is a separate, unaffected code path), and this fix is Android-only
(`systemNavigationBarContrastEnforced` and `WindowCompat` are both no-ops
on iOS).

## Commands run and results

- `adb -s emulator-5554 shell cmd overlay enable
  com.android.internal.systemui.navbar.threebutton` — switched to 3-button
  nav live.
- `flutter run -d emulator-5554 --debug` (several iterations, including a
  `GlobalKey`/`addPostFrameCallback` debug instrumentation and a debug
  `Colors.limeAccent` swap, both fully reverted — `git diff
  lib/core/widgets/main_scaffold.dart` is empty) — used to pin down the
  exact mechanism above.
- After applying the real fix: `adb -s emulator-5554 exec-out screencap -p`
  on the Home tab, 3-button nav →
  `.agents/tasks/footer-flush-bottom/android-after-3button-home-v2.png`.
  Pixel-sampled (x=50/540/950) down the last ~140 rows: solid
  `(255,255,255)` (with only the pre-existing `BoxShadow` blur — a 30–40px
  gradient from `(248,247,247)` to `(255,255,255)`, present before this
  fix too and unrelated to it) all the way to the literal last row
  (y=2423 of 2424). **No cream strip.**
- `adb -s emulator-5554 shell cmd overlay enable
  com.android.internal.systemui.navbar.gestural` (regression check, same
  emulator) → Home tab →
  `.agents/tasks/footer-flush-bottom/android-after-gesture-home-v2.png`.
  Solid white to the last row (y=2423) — matches the pre-existing
  no-bug baseline, no regression.
- Also re-checked the Songs tab (non-Home route sharing the same
  `MainScaffold`/`_buildBottomNav`) in 3-button mode:
  `.agents/tasks/footer-flush-bottom/android-after-3button-songs-v2.png`.
  Solid white to the last row — flush, no gap. (The Classes tab requires
  being logged in; the "skip for now" anonymous session on this emulator
  did not survive the nav-mode-triggered app restart, which is the
  separate, pre-existing login-persistence issue described in the user's
  original request — unrelated to this task and not touched here.)
- `xcrun simctl io 9F83A07B-6E8A-4E74-8A99-7F398C3C531F screenshot` on the
  Home tab (already logged in) →
  `.agents/tasks/footer-flush-bottom/ios-after-v2.png`. Pixel-sampled down
  the last 150 rows: solid white to the literal last row (y=2621 of 2622),
  same shadow-blur dip as the pre-existing baseline. No regression.
- `flutter analyze` — 382 issues total; exactly 1 error
  (`lib/test_audio_infrastructure.dart:103`, `isAudioCached` undefined),
  matching the documented baseline exactly. Zero new errors/warnings.
- `flutter test` — 1166 passed, 1 skipped, 1 failed. The 1 failure is the
  pre-existing stale `Counter increments smoke test` in
  `test/widget_test.dart`, matching the documented baseline exactly. Zero
  new test failures.

## Screenshot files

- Carried over from iteration 1 (still valid "before"/baseline evidence):
  `android-before-gesture-nav-OK.png`, `android-before-3button-nav-BUG.png`,
  `ios-before-OK.png`.
- New "after" evidence for this iteration (fix verified live, not just
  code-reviewed): `android-after-3button-home-v2.png`,
  `android-after-3button-songs-v2.png`, `android-after-gesture-home-v2.png`,
  `ios-after-v2.png`.
- The iteration-1 `android-after-*.png`/`ios-after-OK.png` files are left
  in place for history, but per the review they do not demonstrate a real
  fix (pixel-identical to "before") and should not be read as evidence —
  the `-v2` files above are the current, verified evidence.

## Pre-existing uncommitted edits (included in this commit, not reverted)

- `lib/core/icons/icon_system.dart` + `lib/core/icons/icon_registry.dart` —
  `AppIcon.color` override.
- `lib/core/widgets/main_scaffold.dart` — white meditation icon, music-note
  songs icon.

Both were already committed as part of `cf8060d` in iteration 1 and are
carried through unchanged in this commit too (verified present in
`android-after-3button-home-v2.png` / `android-after-3button-songs-v2.png`:
white meditation icon, music-note songs icon).

## Commit

`468478f` — "fix: disable Android edge-to-edge contrast scrim to close footer gap"
