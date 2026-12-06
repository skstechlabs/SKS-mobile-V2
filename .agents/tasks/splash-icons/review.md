# Native branded splash + home quick-action PNG icons

Two commits on top of `75b4033`: a native (pre-Flutter-engine) splash screen branded with `Guruji_logo.JPG` via `flutter_native_splash`, and a swap of the four home-page quick-action vector glyphs (About Gurudev, Kundalini, Chakras, Kalpataru) for PNG assets. The splash fix adds `FlutterNativeSplash.preserve()` as the first statement in `main()` and `FlutterNativeSplash.remove()` once `splash_screen.dart` has painted its first frame, with Android (`values{,-night}/styles.xml`, new `values-v31`/`values-night-v31` for Android 12+, `launch_background.xml` per density/night) and iOS (`LaunchScreen.storyboard`, `LaunchImage`/`LaunchImageDark` imagesets, `Info.plist`) all generated consistently by the tool rather than hand-edited. The icon swap adds an optional `imageAssetPath` on `_QuickAction`, keeping `iconId` and the `IconMapping` registry entries as a fallback, and renders via `Image.asset` with `BoxFit.contain` inside the existing 80×80 circle. Watch for: the splash background-color sourcing is an approximation of a gradient, not an exact match (likely, cosmetic only); the `.JPG`-extension file actually being PNG bytes required a duplicate copy as generator input (confirmed, documented, no asset removed).

**Verdict**: APPROVED

## High-level view

The splash fix is a clean, minimal-surface-area change: one line added to `main()` right after `WidgetsFlutterBinding.ensureInitialized()`, one line added to `splash_screen.dart` right after the first-frame await, and the rest is `flutter_native_splash`-generated platform config. No startup logic, auth checks, or routing order changed. The existing `CircularProgressIndicator` in `splash_screen.dart` already satisfies the "visible loading indicator" requirement and was correctly left untouched rather than duplicated.

Colors for the native splash (`#FFFFFF` light, `#1A1512` dark) are pulled from the app's actual theme tokens (`AppTheme.white`, `AppColorTokens.dark.background`), so the native-to-Flutter handoff has no visible color jump. The `android_12` block is populated in parallel with the legacy config so Android 12+ devices get the same branding instead of falling back to a generic circle. All generated Android/iOS files (styles.xml variants, launch_background.xml, storyboard, imagesets, Info.plist, Podfile.lock) match standard `flutter_native_splash:create` output and are internally consistent; the new `LaunchBackground.imageset` is picked up automatically because `Assets.xcassets` is referenced as a single folder in the Xcode project, not as individual file entries.

The icon swap is additive and backward-compatible: `_QuickAction` gained an optional field, the vector fallback path still exists for any future slot that doesn't set `imageAssetPath`, and the `iconId`/`IconMapping` registry entries used elsewhere (e.g. `app_icon_registry_init.dart`) are untouched. `BoxFit.contain` was chosen specifically to handle the non-square `kundalini-icon.png` (170×256) without cropping, at the cost of that one icon being visually narrower than its three square siblings — same asymmetry the previous vector `flame` glyph already had, so no new visual regression.

The accompanying test update swaps the assertions from locating `AppIcon` to locating the `Image.asset` by asset path, and additionally asserts `AppIcon` is *not* rendered for these four slots — a stricter check than before, not a weakened one. No functionality, route, or icon-id mapping was removed in either commit.

<details>
<summary>Issues (2)</summary>

1. **Splash background color is an approximation, not an exact match** — `flutter_native_splash.yaml`'s `color`/`color_dark` are solid colors (`#FFFFFF`/`#1A1512`) picked to match the dominant color of `splash_screen.dart`'s gradient background, but the gradient itself (`[white, beige@30%, white]`) isn't reproducible by a flat native splash background. This is an inherent limitation of `flutter_native_splash`, not a bug, but worth knowing if a future design pass tightens the splash gradient — the native splash color will need re-syncing by hand.
2. **Duplicate PNG copy of `Guruji_logo.JPG` as generator input** — `assets/images/splash/guruji_logo_splash.png` is a byte-identical copy of `Guruji_logo.JPG`, kept only because `flutter_native_splash` requires a `.png` extension. This adds ~0.5MB to the repo/app bundle for a file that duplicates existing content. Low priority: could be removed from pubspec assets (it isn't declared as a Flutter asset, only referenced by the generator config) or regenerated on demand instead of committed, if repo size becomes a concern.

</details>

<details>
<summary>Details</summary>

### preserve()/remove() balance

`FlutterNativeSplash.preserve()` is the very first call in `main()`, before any other initialization (fonts, Firebase, audio service). `FlutterNativeSplash.remove()` is called exactly once, inside `splash_screen.dart`'s existing first-frame-await block. No other code path in the diff calls either method, so there's no unbalanced preserve-without-remove and no risk of the native splash being torn down before Flutter has painted anything. The two added lines are the only changes to `main.dart` and `splash_screen.dart` — auth-check order, routing, and the rest of startup are untouched.

### iOS asset catalog

The new `LaunchBackground.imageset` directory isn't referenced by name anywhere in `project.pbxproj`. That's expected rather than a broken reference: `Assets.xcassets` is a single folder reference in the Xcode project (`lastKnownFileType = folder.assetcatalog`), so any new imageset inside it is picked up without a project-file edit.

</details>

---

<details>
<summary>File map</summary>

- `lib/main.dart` — adds `FlutterNativeSplash.preserve()` as the first line of `main()`.
- `lib/features/splash/splash_screen.dart` — adds `FlutterNativeSplash.remove()` after first-frame paint.
- `flutter_native_splash.yaml` — new generator config (colors, image paths, android_12 block).
- `pubspec.yaml` / `pubspec.lock` — adds `flutter_native_splash: ^2.4.7` as a regular dependency.
- `assets/images/splash/guruji_logo_splash.png` — new, byte-identical PNG copy of `Guruji_logo.JPG` for generator input.
- `android/app/src/main/res/values{,-night}/styles.xml` — updated with splash-related window attributes.
- `android/app/src/main/res/values-v31/styles.xml`, `values-night-v31/styles.xml` — new, Android 12+ SplashScreen API styles.
- `android/app/src/main/res/drawable{,-v21,-night}/launch_background.xml` — regenerated to layer background + splash bitmap.
- `android/app/src/main/res/drawable-*/{background,splash,android12splash}.png` — new, generated per-density splash assets.
- `ios/Runner/Base.lproj/LaunchScreen.storyboard` — adds `LaunchBackground` full-bleed layer and updated constraints.
- `ios/Runner/Assets.xcassets/LaunchImage.imageset/` — updated with branded images and new dark variants.
- `ios/Runner/Assets.xcassets/LaunchBackground.imageset/` — new background color assets (light/dark).
- `ios/Runner/Info.plist` — reformatted plus added `UIStatusBarHidden: false`.
- `ios/Podfile.lock` — adds `flutter_native_splash` pod entry.
- `lib/features/home/home_page.dart` — adds optional `imageAssetPath` on `_QuickAction`, renders PNGs for the 4 quick-action circles.
- `test/features/home/home_page_test.dart` — updated assertions to match PNG rendering, still covers sizing/shape/navigation/alignment.
- `.agents/tasks/splash-icons/verification.md` — evidence file (commands run, manual device verification).

Full diff: `git -C "/Users/srinath/SKS Techlabs/SKS-mobile-V2" diff 75b4033 main`

</details>
