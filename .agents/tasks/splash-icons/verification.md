# Verification — splash-icons (Items 1 & 2)

Baseline: commit `75b4033` on `main`. Work done directly on `main` (no worktree).

## ITEM 1 — Native branded splash (no blank white screen)

### Config used (`flutter_native_splash.yaml`)
- `color: "#FFFFFF"` / `android_12.color: "#FFFFFF"` — sourced from
  `AppTheme.white` (`lib/core/theme/app_theme.dart`), which is the dominant
  color of `splash_screen.dart`'s background gradient
  (`[AppTheme.white, AppTheme.beige.withValues(alpha: 0.3), AppTheme.white]`).
- `color_dark: "#1A1512"` / `android_12.color_dark: "#1A1512"` — sourced from
  `AppColorTokens.dark.background` (`lib/core/theme/design_tokens.dart`),
  the app's dark-mode background token.
- `image` / `image_dark` / `android_12.image` / `android_12.image_dark`:
  `assets/images/splash/guruji_logo_splash.png`. `assets/images/Guruji_logo.JPG`
  is actually PNG-encoded bytes under a `.JPG` extension (confirmed via
  `file`/`sips`: "PNG image data, 600 x 600, 8-bit/color RGBA"), and
  `flutter_native_splash` requires a `.png` input file, so a byte-identical
  `.png` copy was made at `assets/images/splash/guruji_logo_splash.png`
  purely as generator input. The original `Guruji_logo.JPG` is untouched and
  still used by `splash_screen.dart`, `sks_loader.dart`, and
  `flutter_launcher_icons`.
- `android: true`, `ios: true`, `web: false`, `android_12:` block included.

Package: `flutter_native_splash: ^2.4.7` added as a regular `dependency`
(not `dev_dependency`) in `pubspec.yaml`, because its runtime API
(`FlutterNativeSplash.preserve`/`.remove()`) is imported by app code that
ships in the release build — a dev_dependency import from `lib/` trips the
`depend_on_referenced_packages` lint. Pinned to 2.4.7 rather than the latest
published 2.4.8 because 2.4.8 requires `meta ^1.18.0`, conflicting with the
Flutter-SDK-pinned `flutter_test`'s `meta 1.17.0` (installed Flutter 3.38.5).

### preserve()/remove() placement
- `lib/main.dart`, first line of `main()`: `FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding)`,
  immediately after `WidgetsFlutterBinding.ensureInitialized()`, before any
  other initialization.
- `lib/features/splash/splash_screen.dart`, inside `_performInitialization()`'s
  "Step 1: Waiting for first frame" block, immediately after
  `await WidgetsBinding.instance.endOfFrame`: `FlutterNativeSplash.remove()`.
  This hands off from the native splash to the app's own `SplashScreen`
  (which already has its own `CircularProgressIndicator` loading indicator —
  see below) right when it has actually painted, with no gap.
- No change to startup logic/order (auth checks, routing) — only this one
  added line in `main()` and one added line in `splash_screen.dart`.

### Existing loading indicator (verified, not replaced)
`splash_screen.dart`'s `build()` already shows a `CircularProgressIndicator`
below the Guruji_logo.JPG image while `_isLoading` is true (switching to a
check-mark icon once navigation is decided) — this predates this change and
already satisfies "visible loading indicator while async startup work is in
flight." Left unchanged; no new spinner was added.

### Commands run
- `flutter pub get` — resolved `flutter_native_splash: ^2.4.7`.
- `dart run flutter_native_splash:create` — generated:
  - Android: `drawable{,-night}/launch_background.xml`,
    `drawable{,-v21,-night,-night-v21}/{background,splash}.png`,
    `drawable-{hdpi,mdpi,xhdpi,xxhdpi,xxxhdpi}/{splash,android12splash}.png`
    and `drawable-night-{hdpi,mdpi,xhdpi,xxhdpi,xxxhdpi}/...`,
    `values{,-night}/styles.xml` (updated), `values-v31/styles.xml` and
    `values-night-v31/styles.xml` (new — Android 12+ `windowSplashScreenBackground`
    + `windowSplashScreenAnimatedIcon`, confirmed `#FFFFFF`/`#1A1512` resp.).
  - iOS: `ios/Runner/Assets.xcassets/LaunchImage.imageset/{LaunchImage,LaunchImage@2x,LaunchImage@3x}.png`
    (updated to the branded logo), `LaunchImageDark{,@2x,@3x}.png` (new dark
    variant), `Contents.json` (updated), `LaunchBackground.imageset/` (new),
    `Base.lproj/LaunchScreen.storyboard` (updated), `Info.plist` (updated for
    status-bar visibility).
- `flutter analyze` — exactly 1 error (`lib/test_audio_infrastructure.dart:103`
  `undefined_method isAudioCached`), matching the documented pre-existing
  baseline; 382 total issues (was 384 before — 2 fewer because moving
  `flutter_native_splash` to a regular dependency avoided 2
  `depend_on_referenced_packages` infos it would otherwise have introduced
  in `main.dart`/`splash_screen.dart`). No new issues.
- `flutter test` — 1165 passed (after fixes below), 1 skipped, exactly 1
  failure: `test/widget_test.dart` "Counter increments smoke test" (the
  documented pre-existing stale-Counter failure). No new test failures.
- `flutter build apk --debug` — succeeded (`build/app/outputs/flutter-apk/app-debug.apk`).
- `flutter build ios --debug --no-codesign` — succeeded (`build/ios/iphoneos/Runner.app`).
- `flutter build ios --debug --no-codesign --simulator` — succeeded
  (`build/ios/iphonesimulator/Runner.app`), built separately to actually
  launch on the available iOS Simulator (device-arch builds aren't
  simulator-runnable).

### Emulator/simulator launch (actually launched, screenshots taken)
- **Android** (`sdk gphone16k arm64`, API 37, `emulator-5554`): installed
  `app-debug.apk` via `adb install`, launched via
  `adb shell am start -n com.spiritual.app/.MainActivity`. Screenshots taken
  at ~0ms/~1s/~3s after launch: frame 1 already shows the full branded
  Guruji circular logo on a white background (no blank/white-only frame at
  any captured instant); by frame 3 the app had already reached the
  language-selection screen. Proceeded through language selection → login →
  notification-permission → home page; confirmed the quick-action PNG icons
  (see Item 2) render correctly and tapping "Kalpataru" navigates to
  `/kalpataru` (slideshow page loaded, "1/9").
- **iOS** (`iPhone 17 Pro`, iOS 26.2 Simulator): installed/launched via
  `xcrun simctl install`/`launch`. Screenshots at ~0.3s/~1.3s/~3.3s: frame 1
  is the universal, OS-level transient black frame every iOS app shows for
  a few ms at process spinup (before any app/launch-screen content paints —
  not something `flutter_native_splash`/this app's config controls); frame 2
  (~1s later) shows the correctly branded native splash (the full "Siva
  Kundalini Sadhana / Moksha Guru Sri Jeeveswara Yogi" circular logo on
  white); frame 3 shows the login screen already loaded. No blank
  *white* screen at any point — the fix's actual target.

## ITEM 2 — Home quick-action icon replacement

`lib/features/home/home_page.dart`:
- `_QuickAction` gained an optional `imageAssetPath` field (default `null`);
  `iconId`/the `IconMapping` registry entries are unchanged/kept.
- The 4 quick-action instances now set `imageAssetPath` to
  `assets/images/icons/{guruji,kundalini,chakras,kalpatharu}-icon.png`
  respectively (paths already in `assets/images/icons/`, already a declared
  pubspec asset directory — no pubspec change needed for these 4 PNGs).
- `_buildQuickActionItem`: inside the same unchanged 80x80 circular
  `Container` (`AppTheme.tagBg`/`tagBorder`/shadow) → `ClipOval` → `Center`,
  renders `Image.asset(action.imageAssetPath!, width: 80, height: 80, fit:
  BoxFit.contain)` when `imageAssetPath` is set, else falls back to the
  original `AppIcon(action.iconId, size: 80)`.

### Icon sizing check
Verified actual PNG dimensions via `file`:
- `guruji-icon.png`: 256×256 (square)
- `kundalini-icon.png`: 170×256 (narrower — a lotus-bloom graphic, not a
  square badge)
- `chakras-icon.png`: 256×256 (square)
- `kalpatharu-icon.png`: 256×256 (square)

`BoxFit.contain` inside a fixed 80×80 box was chosen (over `cover`) so no
PNG's artwork is ever cropped — each image scales down uniformly to fit
within the same 80×80 bounding box regardless of its own aspect ratio, so
none of the 4 can render larger than its neighbors; the only difference is
that the narrower `kundalini-icon.png` ends up visually narrower (not
shorter) than the 3 square icons, same as how the vector `flame` glyph it
replaced was also narrower than `user-round`/`flower-2`/`tree-deciduous`.
Confirmed visually on-device (Android screenshot): all 4 circles render at
the same size, same row, same top-Y offset.

### Commands run
- `flutter analyze` — 0 new issues from this change (see combined Item 1+2
  run above).
- `flutter test test/features/home/home_page_test.dart` — initially 11
  failures (tests asserted the 4 quick-action slots render `AppIcon`, which
  is no longer true now that they render the PNGs per this task). Updated
  the test file to locate the new `Image.asset(imageAssetPath)` instead of
  `AppIcon` for these 4 ids (same assertions otherwise: exactly one match,
  80×80 circular tap target preserved, navigation preserved, all 4 circles'
  top-Y stay aligned across every text-scale/width case already covered).
  Re-ran: all 27 tests in this file pass.
- Full `flutter test` re-run after the fix: 1165 passed, 1 skipped, 1
  failure (the documented pre-existing `widget_test.dart` one) — no
  regression.
- Manually verified on the Android emulator (screenshot): "About Gurudev" /
  "Kundalini" / "Chakras" / "Kalpataru" render their new PNGs, all 4 circles
  level in one row, tapping "Kalpataru" navigates to `/kalpataru` (routes
  for the other 3 — `/guru-journey`, `/kundalini-science`, `/chakras` —
  unchanged in source, covered by the updated navigation test above).

## Files changed
- `pubspec.yaml` (added `flutter_native_splash` dependency)
- `pubspec.lock`
- `flutter_native_splash.yaml` (new)
- `assets/images/splash/guruji_logo_splash.png` (new — generator input only)
- `lib/main.dart` (`FlutterNativeSplash.preserve`)
- `lib/features/splash/splash_screen.dart` (`FlutterNativeSplash.remove`)
- `lib/features/home/home_page.dart` (PNG quick-action icons)
- `test/features/home/home_page_test.dart` (updated to match new rendering)
- Generated native splash assets under `android/app/src/main/res/**` and
  `ios/Runner/Assets.xcassets/LaunchImage.imageset/`,
  `ios/Runner/Assets.xcassets/LaunchBackground.imageset/`,
  `ios/Runner/Base.lproj/LaunchScreen.storyboard`, `ios/Runner/Info.plist`.
