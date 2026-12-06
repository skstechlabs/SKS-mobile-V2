# Footer-flush-bottom gap — root cause and fix plan

## Environment (evidence)

- `flutter --version`: Flutter 3.38.5, stable channel, Dart 3.10.4.
- `flutter doctor -v`: Android SDK 36.1.0, Xcode 26.4, 4 devices available —
  used `emulator-5554` (sdk gphone16k arm64, Android 17 / API 37) and
  `iPhone 17 Pro` simulator (iOS 26.2).
- `android/local.properties` has no explicit `flutter.targetSdkVersion`
  override, so the value comes from the bundled Flutter Gradle plugin:
  `/Applications/Flutter/flutter/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt`
  hardcodes `compileSdkVersion = 36` and `targetSdkVersion = 36`. `android/app/build.gradle.kts`
  uses `targetSdk = flutter.targetSdkVersion` directly (minSdk is pinned to 26 for
  CometChat, unrelated to this bug) — **targetSdk is 36 (Android 16)**.
- Flutter's own `SystemUiMode` docs
  (`packages/flutter/lib/src/services/system_chrome.dart`, read directly) state: *"If your
  app targets Android SDK 16 (API 36) or later, then your Flutter app uses
  `SystemUiMode.edgeToEdge` by default on Android... There is no way to opt
  out."* Flutter's breaking-change note
  (docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge)
  confirms this has applied since Flutter 3.27 whenever the app targets
  `flutter.targetSdkVersion`, i.e. **edge-to-edge is already the Flutter-level
  default here, with no native opt-out used** (confirmed: no
  `windowOptOutEdgeToEdgeEnforcement` anywhere in `android/app/src/main/res/values*/styles.xml`).
- `android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt` never calls
  `WindowCompat.setDecorFitsSystemWindows(window, false)`, `enableEdgeToEdge()`,
  or touches `window.isNavigationBarContrastEnforced`. Edge-to-edge is relied
  on **implicitly**, purely through the Flutter-framework default above — there
  is no explicit, version/mode-independent native request for it.

## What was actually observed (not guessed)

The app was run live (not just read) on both platforms; screenshots are saved next to this file.

**Android, gesture navigation (default emulator nav mode)** — `android-before-gesture-nav-OK.png`.
Pixel-sampled with Python/PIL down the last ~140px of the screenshot: solid white
(`255,255,255`) continues uninterrupted all the way to the literal last pixel row
(y=2423 of 2424), with only the thin grey gesture-handle pill painted on top.
**No gap.** `_buildBottomNav`'s `SafeArea(top:false)` + `Container(color: colors.surface)`
correctly fills the inset in this mode.

**Android, 3-button navigation** — switched live with
`adb shell cmd overlay enable com.android.internal.systemui.navbar.threebutton`
(no code change, no reinstall) — `android-before-3button-nav-BUG.png`.
Pixel-sampled the same way: the footer's white (`255,255,255`) fill stops at
y≈2297, and from y≈2298 to the bottom edge (y=2423 — **126px, ≈52dp** at this
device's density) the pixels are `~(253-254, 250-251, 245-246)`, i.e. the app's
plain **cream `Scaffold.backgroundColor`** (`DesignTokens...colors.background`,
confirmed to be this same cream value by sampling the login screen's
background in the same run), not the footer bar's white `colors.surface`. The
system's three-button icons are drawn inside that cream strip. **This is
exactly the user's reported bug**: a white rounded nav bar, then a visible
strip of differently-colored (and, in dark theme, would read as genuinely dark)
space, before the real screen edge. The strip height (~52dp) matches a
standard 3-button navigation bar, not a gesture bar (~24dp) — i.e. Flutter's
edge-to-edge handling for this screen is not sizing/painting the inset
correctly once the taller 3-button bar is in play, because the app never
explicitly drives native edge-to-edge itself and is instead fully dependent on
the implicit, targetSdk-triggered Flutter default, which this test shows is
not robust to every navigation mode on this engine/version combination.

**iOS, iPhone 17 Pro simulator (iOS 26.2)** — `ios-before-OK.png`. Pixel-sampled
down the last 120px: solid white continues to the literal last row (y=2621 of
2622) with just the home-indicator pill drawn on top. **No gap on iOS.**

## Root cause

**(b) — Android edge-to-edge is not handled explicitly/robustly at the native
level.** The app currently relies entirely on Flutter's framework-level
default (`SystemUiMode.edgeToEdge`, auto-enabled because `targetSdk=36`) with
no corresponding native call in `MainActivity.kt`
(`WindowCompat.setDecorFitsSystemWindows` / `enableEdgeToEdge`). That implicit
path demonstrably works for gesture navigation but leaves an unpainted,
wrong-sized strip under 3-button navigation, where the Scaffold's generic
background color shows through below the footer instead of the footer's own
surface color reaching the true screen edge. iOS is unaffected — its
home-indicator safe-area handling is a separate, already-correct code path.
This is not a one-off Dart layout bug in `main_scaffold.dart`'s widget tree
(`Scaffold.body`'s `Positioned(bottom: 0)` + `SafeArea(top:false)` is the right
general shape, and it already works for gesture nav); it is the lack of an
explicit, native edge-to-edge request that would make the system correctly
and consistently report/paint the inset regardless of navigation mode.

## Fix plan

### Android

1. In `android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt`, add an
   explicit edge-to-edge request at the top of `onCreate()`, before
   `super.onCreate()`-driven engine work and before `createSksNotificationChannel()`:
   ```kotlin
   import androidx.core.view.WindowCompat

   override fun onCreate(savedInstanceState: Bundle?) {
       WindowCompat.setDecorFitsSystemWindows(window, false)
       if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
           window.isNavigationBarContrastEnforced = false
       }
       super.onCreate(savedInstanceState)
       createSksNotificationChannel()
   }
   ```
   `setDecorFitsSystemWindows(window, false)` is the same androidx call the
   task brief and Android's own migration guides recommend; it makes the
   window explicitly, natively edge-to-edge on every OS version/navigation
   mode the app supports (minSdk 26+), instead of leaving that solely to the
   Flutter-side implicit default. Disabling `isNavigationBarContrastEnforced`
   stops Android from drawing its own grey/black legibility scrim over the
   3-button icons once the app is reliably edge-to-edge and already provides
   its own contrast (white bar, dark icons) — without this, the system scrim
   could otherwise visually compete with the already-correct `colors.surface`
   fill. `androidx.core` (for `WindowCompat`) is already a transitive
   dependency via the Flutter embedding; no new Gradle dependency should be
   needed, but if the import fails to resolve, add
   `implementation("androidx.core:core-ktx:1.13.1")` to
   `android/app/build.gradle.kts`.
2. Leave `android/app/src/main/res/values/styles.xml` and
   `values-v31/styles.xml` as they are (`windowDrawsSystemBarBackgrounds=false`,
   `windowLayoutInDisplayCutoutMode=shortEdges`) — these are legacy flags that
   Android 15+ already ignores, and removing them is unnecessary; do **not**
   add `windowOptOutEdgeToEdgeEnforcement` (that would turn edge-to-edge back
   *off*, the opposite of what's needed, and per Flutter's own docs is liable
   to crash on Android 16+ anyway).
3. Do not touch `lib/core/widgets/main_scaffold.dart`'s existing
   `SafeArea(top:false)` / `Container(color: colors.surface)` structure in
   `_buildBottomNav`, nor `lib/main.dart`'s `SystemChrome.setSystemUIOverlayStyle`
   calls — once the native window is explicitly edge-to-edge, Flutter's own
   `MediaQuery.padding.bottom` should correctly report the true inset in every
   navigation mode, and the current Dart-side padding/fill logic is already
   the correct shape to consume it (proven correct for gesture nav already).
   Nav tap targets are unaffected: the 44–46dp icons sit inside the
   `SizedBox(height: barHeight)` *above* the `SafeArea`-added padding, so only
   the background extends into the home-indicator/gesture-bar area, never a
   tappable icon.
4. **Preserve the two existing uncommitted edits** — do not revert or
   conflict with `lib/core/icons/icon_system.dart`'s `AppIcon.color` override,
   `lib/core/icons/icon_registry.dart`, or `main_scaffold.dart`'s white
   meditation icon / music-note icon changes already in the working tree.
5. Verify: run `flutter run -d emulator-5554 --debug`, open the Home tab, and:
   - `adb -s emulator-5554 exec-out screencap -p > after-gesture.png` (default
     gesture nav) — pixel-sample the last 140px column as done above; expect
     solid `255,255,255` (or the active theme's surface color) all the way to
     the last row.
   - `adb -s emulator-5554 shell cmd overlay enable com.android.internal.systemui.navbar.threebutton`,
     relaunch (`adb shell am start -n com.spiritual.app/.MainActivity`), then
     `adb -s emulator-5554 exec-out screencap -p > after-3button.png` — expect
     the same solid surface color (no cream/background strip) all the way to
     the last row, with only the 3-button icons overlaid on it, no separate
     colored band beneath the rounded footer.
   - Restore gesture nav afterwards:
     `adb -s emulator-5554 shell cmd overlay enable com.android.internal.systemui.navbar.gestural`.
   - Also re-check one non-Home full-screen route (e.g. `/meditation/timer`)
     in 3-button mode, since it shares the same `MainScaffold`/`_buildBottomNav`.

### iOS

No native change needed — `ios-before-OK.png` plus the pixel sampling above
show the footer already reaches the true bottom edge flush with the home
indicator. As a regression guard once the Android fix lands, re-run on the
iPhone 17 Pro simulator (`flutter run -d <ios-simulator-id> --debug`,
`xcrun simctl io booted screenshot after-ios.png`) and confirm the same
flush result (solid surface color to the last pixel row) — this also
protects against any accidental spillover from the Android-only
`MainActivity.kt` change, which cannot affect iOS but should still be
re-verified as part of the same PR.

## Files to change

- `android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt` (only file requiring an edit).

## Evidence files in this folder

- `android-before-gesture-nav-OK.png` — Android, gesture nav, no bug (baseline).
- `android-before-3button-nav-BUG.png` — Android, 3-button nav, bug reproduced.
- `ios-before-OK.png` — iOS simulator, no bug (baseline).
