# Implementation Plan

## Overview

This task list implements the iOS ringtone and wallpaper fixes described in
`design.md`: it adds the missing `RingtoneChannel.swift`/`WallpaperChannel.swift`
native handlers and their `AppDelegate.swift`/`Info.plist` registration, fixes
the iOS branching in `ringtone_settings_page.dart` and `wallpaper_service.dart`/
`wallpaper_settings_page.dart` (including the new Lock/Home/Both target
choice), and removes the redundant ringtone-page refresh icon — all while
leaving every Android code path byte-for-byte unchanged. Work proceeds
exploration-first: bug condition and preservation tests are written and run
against the unfixed code before any fix is implemented, then re-run
unchanged to validate each fix.

## Tasks

- [x] 1. Write bug condition exploration tests (BEFORE any fix)
  - **Property 1: Bug Condition** - iOS Ringtone/Notification/Wallpaper Failures on Unfixed Code
  - **CRITICAL**: These tests MUST FAIL (or demonstrate the defect) on unfixed code — failure confirms the bugs exist
  - **DO NOT attempt to fix the test or the code when it fails**
  - **NOTE**: These tests encode the Expected Behavior from design.md Properties 1–6 — they will validate the fix when they pass after implementation
  - **GOAL**: Surface concrete counterexamples for each of the 6 bug-condition cases in `isBugCondition` (design.md)
  - **Scoped PBT Approach**: These are deterministic, platform-gated bugs (not numeric-range bugs), so scope each sub-case to the concrete failing input rather than a generated range:
    - 1a. `(platform='ios', page='ringtone', action='setRingtone')`: on unfixed code, stub `Platform.isAndroid=false` and call `_set('ringtone')` → assert it shows the generic "Only supported on Android" snackbar (confirms 1.1)
    - 1b. `(platform='ios', page='ringtone', action='setAppNotification')`: stub iOS and call `_set('appNotification')` → assert the same generic snackbar appears and no permission-request call is ever made (confirms 1.2)
    - 1c. `(platform='ios', page='ringtone', action='checkState')`: stub iOS and call `_checkAllStates()` → assert it returns immediately with `_ringtoneEnabled`/`_appNotificationEnabled` both unchanged from their initial `false`, and no channel method is invoked (confirms 1.3)
    - 1d. `(page='ringtone', action='viewRefreshIcon')`: pump `RingtoneSettingsPage` on either platform → assert an `IconButton` with `Icons.refresh` exists in the `AppBar.actions` (confirms 1.4, present on both platforms)
    - 1e. `(platform='ios', page='wallpaper', action='setWallpaper')`: stub iOS/mock the `com.spiritual.app/wallpaper` channel to return `MissingPluginException` and call `setWallpaperByIndex(0)` → assert the exception propagates uncaught as `MissingPluginException` (confirms 1.5)
    - 1f. `(page='wallpaper', action='viewWallpaperDialog')`: pump the `_setSpecificWallpaper` confirmation dialog on either platform → assert it only renders "Cancel"/"Set Wallpaper" actions with no Lock/Home/Both choice widget (confirms 1.6)
  - Run each sub-case against the UNFIXED code
  - **EXPECTED OUTCOME**: Each sub-case reproduces the documented defect (1a–1c, 1e show the wrong/crashing behavior; 1d, 1f confirm the missing/redundant UI)
  - Document the counterexample observed for each sub-case (exact message text, exception type, or missing widget) to confirm root cause before implementing
  - Mark task complete when all 6 sub-case tests are written, run against unfixed code, and the counterexamples are documented
  - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.6_

- [x] 2. Write preservation property tests (BEFORE implementing fix)
  - **Property 2: Preservation** - Android Ringtone/Notification/Wallpaper and Cross-Platform Preview/Cache Unchanged
  - **IMPORTANT**: Follow observation-first methodology — run each case below on UNFIXED code first and record actual output, then write the assertion against that observed output
  - 2a. Observe on unfixed code: `_set('ringtone')` and `_set('appNotification')` on Android, across `checkPermission` ∈ {granted, denied}, call `checkRingtone`/`checkAppNotification`/`setRingtone`/`setAppNotification`/`resetRingtone`/`resetAppNotification` with the exact same channel method names and argument maps as today
  - 2b. Observe on unfixed code: `setWallpaperByIndex(index)` on Android with no target override → calls native `setWallpaper` with `{'path': file.path}` only (no `target` key) and applies to home screen only (today's implicit default)
  - 2c. Observe on unfixed code: `_togglePreview()` Play/Stop Preview state transitions (`_isPlaying` true→false, audio source load/play/stop) on both platforms — identical regardless of platform
  - 2d. Observe on unfixed code: broken-URL hiding (`_brokenUrls` tracking in `wallpaper_settings_page.dart`) and the CDN fetch/cache/1-hour-TTL logic in `wallpaper_service.dart` (`_ensureLoaded`, `_listCacheTtl`) — identical on both platforms
  - Write property-based tests (using `glados`, already a dev dependency) generating random `(platform, type, permissionGranted)` tuples for 2a and random `WallpaperTarget`-irrelevant Android calls for 2b, asserting the observed Android behavior is invariant to platform value when platform='android'
  - Verify all tests PASS on UNFIXED code (this is the baseline to preserve)
  - Mark task complete when tests are written, run, and passing on unfixed code
  - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7_

- [x] 3. Implement iOS native RingtoneChannel.swift
  - [x] 3.1 Create `ios/Runner/RingtoneChannel.swift`
    - Implement `register(with:)` registering a `FlutterMethodChannel` named `com.spiritual.app/ringtone`
    - Implement `setAppNotification(path, title)`: check `UNUserNotificationCenter.current().getNotificationSettings()`; if `.notDetermined` request `[.alert, .sound, .badge]`; if denied return `FlutterError(code: "NOTIFICATION_PERMISSION_DENIED")`; copy bundled `sivoham_ringtone.caf` into `<Application Home Directory>/Library/Sounds/sivoham_ringtone.caf`; persist `UserDefaults` flag `ios_app_notification_sound_enabled`; return `true`
    - Implement `checkAppNotification`: return `true` only if the `UserDefaults` flag is set AND current authorization is still `.authorized`
    - Implement `resetAppNotification`: clear the `UserDefaults` flag; return `true`
    - Implement `checkRingtone`/`checkPermission`: return `false`
    - Implement `openSettings`: open `UIApplication.openSettingsURLString`; return `true`
    - Implement `setRingtone`: return `FlutterError(code: "NOT_SUPPORTED", message: "iOS has no API to set the system ringtone")`
    - Implement a default case returning `FlutterMethodNotImplemented` for any other method
    - _Bug_Condition: isBugCondition(input) for (platform='ios', page='ringtone', action IN {setAppNotification, checkState})_
    - _Expected_Behavior: Properties 2, 3 from design.md_
    - _Preservation: Property 7 — no changes to MainActivity.kt or Android ringtone behavior_
    - _Requirements: 2.2, 2.3_

  - [x] 3.2 Add unit tests for `RingtoneChannel` (Swift/XCTest)
    - Test permission-state branching (`notDetermined`/`authorized`/`denied`) for `setAppNotification`, independent of UI
    - Test `checkAppNotification` returns `false` when `UserDefaults` flag is set but authorization has since been revoked
    - Test `setRingtone` always returns the `NOT_SUPPORTED` `FlutterError`
    - _Requirements: 2.1, 2.2, 2.3_

- [x] 4. Implement iOS native WallpaperChannel.swift
  - [x] 4.1 Create `ios/Runner/WallpaperChannel.swift`
    - Implement `register(with:)` registering a `FlutterMethodChannel` named `com.spiritual.app/wallpaper`
    - Implement `setWallpaper(path, target)`: check `PHPhotoLibrary.authorizationStatus(for: .addOnly)`; if `.notDetermined` request `PHPhotoLibrary.requestAuthorization(for: .addOnly)`; if `.denied`/`.restricted` return `FlutterError(code: "PHOTOS_PERMISSION_DENIED")`; if `.authorized`/`.limited` save via `PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL:)` and return `true`/`false` per completion handler's `success`
    - Accept but do not natively use the `target` argument (`"lock"`/`"home"`/`"both"`) — Dart uses it only to tailor post-save instructions
    - Implement `openSettings`: same `UIApplication.openSettingsURLString` pattern as `RingtoneChannel`
    - Implement `scheduleWallpaperAlarm`/`cancelWallpaperAlarm`: return `false` (no iOS background rotation capability; avoids `MissingPluginException` if ever reached)
    - _Bug_Condition: isBugCondition(input) for (platform='ios', page='wallpaper', action='setWallpaper')_
    - _Expected_Behavior: Property 5 from design.md_
    - _Preservation: Property 9, 10 — no changes to Android WallpaperManager logic or rotation_
    - _Requirements: 2.5_

  - [x] 4.2 Add unit tests for `WallpaperChannel` (Swift/XCTest)
    - Test permission-state branching (`notDetermined`/`authorized`/`limited`/`denied`/`restricted`) for `setWallpaper`
    - Test `scheduleWallpaperAlarm`/`cancelWallpaperAlarm` return `false` rather than throwing
    - Test the `target` argument is accepted for all three values (`lock`/`home`/`both`) without affecting the native save call
    - _Requirements: 2.5, 2.6_

- [x] 5. Register both channels in AppDelegate.swift and declare the Photos add-only permission
  - [x] 5.1 Update `ios/Runner/AppDelegate.swift`
    - After `GeneratedPluginRegistrant.register(with: self)`, obtain `window?.rootViewController as? FlutterViewController`
    - Call `RingtoneChannel.register(with: controller.binaryMessenger)` and `WallpaperChannel.register(with: controller.binaryMessenger)`
    - Keep the `return super.application(...)` call and existing structure otherwise unchanged
    - _Bug_Condition: isBugCondition(input) — root cause "no iOS FlutterMethodChannel registration at all"_
    - _Expected_Behavior: Properties 1–6 from design.md (both channels must exist for any iOS fix to take effect)_
    - _Requirements: 2.1, 2.2, 2.3, 2.5, 2.6_

  - [x] 5.2 Update `ios/Runner/Info.plist`
    - Add `NSPhotoLibraryAddUsageDescription` with a description such as "We need permission to save wallpaper images to your Photos library."
    - Leave the existing `NSPhotoLibraryUsageDescription` key untouched (unrelated, out of scope per design.md)
    - _Bug_Condition: isBugCondition(input) for (platform='ios', page='wallpaper', action='setWallpaper')_
    - _Expected_Behavior: Property 5 from design.md_
    - _Requirements: 2.5_

- [x] 6. Fix `lib/features/settings/ringtone_settings_page.dart`

  - [x] 6.1 Remove blanket iOS guard in `_checkAllStates()`
    - Remove `if (!Platform.isAndroid) return;`
    - Query `checkAppNotification` on both platforms
    - Only query `checkRingtone` on Android; leave `_ringtoneEnabled` as `false` on iOS (rendered via the new "not available" path, not as "SET")
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='ringtone', action='checkState')_
    - _Expected_Behavior: Property 3 from design.md — accurate ON/SET badge for App Notification Sound; Phone Ringtone shown as not-available_
    - _Preservation: Property 7 — Android branch of checkRingtone/checkAppNotification unchanged_
    - _Requirements: 2.3_

  - [x] 6.2 Replace blanket iOS guard in `_set(type)` with per-type routing
    - Remove `if (!Platform.isAndroid) { _snack('Only supported on Android', ...); return; }`
    - Add branch: `type == 'ringtone' && !Platform.isAndroid` → call new `_showIOSRingtoneGuidanceDialog()` and return; **do not invoke the native channel**
    - Add branch: `type == 'appNotification' && !Platform.isAndroid` → call `_channel.invokeMethod<bool>('checkNotificationPermission')`; if denied, set `_pendingType = 'appNotification'` and show `_showPermissionDialog(type)` with iOS-specific copy (reusing the existing resume-retry mechanism unchanged); if granted, fall through to `_executeSet(type)` exactly as today
    - Leave all existing Android branches untouched
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='ringtone', action IN {setRingtone, setAppNotification})_
    - _Expected_Behavior: Properties 1, 2 from design.md_
    - _Preservation: Property 7 — Android `_set()` behavior unchanged for all permission states_
    - _Requirements: 2.1, 2.2_

  - [x] 6.3 Add `_showIOSRingtoneGuidanceDialog()`
    - New `AlertDialog` (same visual shape as `_showPermissionDialog`) stating iOS has no API for apps to set the system ringtone, with manual steps (Settings → Sounds & Haptics → Ringtone) and a single "Got it" dismiss button
    - No settings deep-link — there is no permission to grant for this case
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='ringtone', action='setRingtone')_
    - _Expected_Behavior: Property 1 from design.md_
    - _Requirements: 2.1_

  - [x] 6.4 Update `_showPermissionDialog(type)` `names` map and Steps copy
    - Add `'appNotification': 'app notification sound'` entry to the `names` map
    - Branch the "Steps:" body by `Platform.isAndroid` vs iOS (iOS steps: Settings → Notifications → SKS → Allow Notifications)
    - _Expected_Behavior: Property 2 from design.md_
    - _Preservation: Property 7 — Android Steps copy and flow unchanged_
    - _Requirements: 2.2_

  - [x] 6.5 Add `isAvailableOnPlatform` parameter to `_buildCard`/`_buildCardContent`
    - Default `true`; for the ringtone card, pass `isAvailableOnPlatform: Platform.isAndroid`
    - When `false`, render a neutral grey "info" pill instead of the orange "SET" call-to-action or green "ON" badge, visually distinct from both states
    - The pill still calls `_set(type)` on tap so the guidance dialog from 6.3 remains reachable
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='ringtone', action='checkState')_
    - _Expected_Behavior: Property 3 from design.md_
    - _Requirements: 2.3_

  - [x] 6.6 Remove the AppBar refresh icon
    - Delete the `actions: [IconButton(icon: Icons.refresh, ...)]` entry from the `AppBar` in `build()`
    - Do not add a replacement control — the existing `didChangeAppLifecycleState(resumed)` refresh continues to keep state in sync
    - _Bug_Condition: isBugCondition(input) where (page='ringtone', action='viewRefreshIcon')_
    - _Expected_Behavior: Property 4 from design.md_
    - _Requirements: 2.4_

  - [x] 6.7 Verify bug condition exploration tests (1a–1d) now pass
    - **Property 1: Expected Behavior** - iOS Ringtone Page Fixes
    - **IMPORTANT**: Re-run the SAME sub-case tests (1a–1d) from task 1 — do NOT write new tests
    - Run sub-cases 1a, 1b, 1c, 1d from task 1 against the fixed code
    - **EXPECTED OUTCOME**: All four PASS (iOS shows guidance/requests permission instead of the generic message; state check queries real iOS state; refresh icon is gone)
    - _Requirements: 2.1, 2.2, 2.3, 2.4_

  - [x] 6.8 Verify preservation sub-case 2a and 2c still pass
    - **Property 2: Preservation** - Android Ringtone/Notification and Preview Unchanged
    - **IMPORTANT**: Re-run the SAME tests from task 2 — do NOT write new tests
    - Run sub-cases 2a and 2c from task 2 against the fixed code
    - **EXPECTED OUTCOME**: Both PASS (confirms no regressions to Android ringtone/notification flows or cross-platform preview)
    - _Requirements: 3.1, 3.2, 3.3_

  - [x] 6.9 Update/extend `test/features/settings/ringtone_settings_page_test.dart`
    - Add coverage: `_set('ringtone')` on iOS never invokes the method channel
    - Add coverage: `_set('appNotification')` on iOS invokes `checkNotificationPermission` before `setAppNotification`
    - Add coverage: `_checkAllStates()` calls `checkAppNotification` on both platforms and `checkRingtone` only on Android
    - Add coverage: AppBar no longer renders an `Icons.refresh` `IconButton`
    - Keep existing `AppIcon`/semantic-label assertions in this file unchanged
    - _Requirements: 2.1, 2.2, 2.3, 2.4_

- [x] 7. Fix `lib/core/services/wallpaper_service.dart`

  - [x] 7.1 Add `WallpaperTarget` enum and argument mapping
    - Add `enum WallpaperTarget { lockScreen, homeScreen, both }`
    - Add private `String _targetArg(WallpaperTarget t)` mapping to `'lock'|'home'|'both'`
    - _Expected_Behavior: Property 6 from design.md_
    - _Requirements: 2.6_

  - [x] 7.2 Add typed exception for Photos permission denial
    - Add a `PhotosPermissionDeniedException` class (thrown on iOS when the channel returns `PlatformException(code: 'PHOTOS_PERMISSION_DENIED')`)
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='wallpaper', action='setWallpaper')_
    - _Expected_Behavior: Property 5 from design.md_
    - _Requirements: 2.5_

  - [x] 7.3 Add `WallpaperSetOutcome` result type
    - Add a small result value, e.g. `class WallpaperSetOutcome { final bool appliedDirectly; final bool savedToPhotos; ... }`, so callers know which snackbar/dialog flow to show
    - _Expected_Behavior: Properties 5, 6 from design.md_
    - _Requirements: 2.5, 2.6_

  - [x] 7.4 Update `setWallpaperByIndex` signature and platform branching
    - Change signature to `setWallpaperByIndex(int index, {WallpaperTarget target = WallpaperTarget.homeScreen})`
    - Keep the existing `kIsWeb` guard, `_ensureLoaded()` call, index validation, and `_downloadImageFromCDN()` call unchanged
    - **Android branch**: call `platform.invokeMethod('setWallpaper', {'path': file.path, 'target': _targetArg(target)})`; return `WallpaperSetOutcome(appliedDirectly: true, savedToPhotos: false)` on success
    - **iOS branch**: call the same method name `'setWallpaper'` with the same args; catch `PlatformException(code: 'PHOTOS_PERMISSION_DENIED')` and rethrow as `PhotosPermissionDeniedException`; on success return `WallpaperSetOutcome(appliedDirectly: false, savedToPhotos: true)`
    - Persist `_prefKeyCurrentIndex`/`_prefKeyLastUpdate` exactly as today on success, on both platforms
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='wallpaper', action='setWallpaper') OR (page='wallpaper', action='viewWallpaperDialog')_
    - _Expected_Behavior: Properties 5, 6 from design.md_
    - _Preservation: Property 9, 10 — Android image-processing and CDN/cache logic unchanged_
    - _Requirements: 2.5, 2.6_

  - [x] 7.5 Confirm `_setNextWallpaper()` (auto-rotation) stays unchanged
    - Verify it continues to call the legacy `platform.invokeMethod('setWallpaper', {'path': file.path})` with no `target` override, implicitly defaulting to home-screen behavior
    - No code change expected here beyond confirming it is unaffected by 7.4's new optional parameter (default value preserves today's behavior)
    - _Preservation: Property 9 from design.md_
    - _Requirements: 3.4, 3.5_

  - [x] 7.6 Verify bug condition exploration sub-case 1e now passes
    - **Property 1: Expected Behavior** - iOS Wallpaper Save-to-Photos, No Crash
    - **IMPORTANT**: Re-run the SAME test (1e) from task 1 — do NOT write a new test
    - Run sub-case 1e against the fixed `setWallpaperByIndex`
    - **EXPECTED OUTCOME**: PASSES — no `MissingPluginException` propagates; a `PhotosPermissionDeniedException` is thrown instead when permission is denied, or a `savedToPhotos` outcome is returned on success
    - _Requirements: 2.5_

  - [x] 7.7 Verify preservation sub-case 2b still passes
    - **Property 2: Preservation** - Android Wallpaper Default Target Unchanged
    - **IMPORTANT**: Re-run the SAME test (2b) from task 2 — do NOT write a new test
    - Run sub-case 2b against the fixed `setWallpaperByIndex`
    - **EXPECTED OUTCOME**: PASSES — calling with no explicit `target` still applies to the home screen only on Android, matching today's default
    - _Requirements: 3.4_

  - [x] 7.8 Add/extend unit and property-based tests in `test/core/services/`
    - Unit test: `setWallpaperByIndex` maps each `WallpaperTarget` to the correct `_targetArg` channel argument
    - Unit test: Android branch returns `appliedDirectly: true`; iOS branch returns `savedToPhotos: true` on success, and throws `PhotosPermissionDeniedException` on `PHOTOS_PERMISSION_DENIED`
    - Property-based test (using `glados`): generate random `WallpaperTarget` values and assert the Android channel argument and the outcome's `appliedDirectly`/`savedToPhotos` flags vary correctly and exhaustively with platform and target, while the downloaded-image/CDN-cache path stays constant
    - _Requirements: 2.5, 2.6, 3.4, 3.6, 3.7_

- [x] 8. Fix `lib/features/settings/wallpaper_settings_page.dart`

  - [x] 8.1 Replace the confirmation dialog body with a 3-way target picker
    - In `_setSpecificWallpaper(index)`, replace the Cancel/"Set Wallpaper" dialog body with a `RadioListTile<WallpaperTarget>` group for Lock Screen / Home Screen / Both, defaulting to Home Screen
    - Keep Cancel/Confirm actions; return the chosen `WallpaperTarget` (not just a bool) from the dialog
    - _Bug_Condition: isBugCondition(input) where (page='wallpaper', action='viewWallpaperDialog')_
    - _Expected_Behavior: Property 6 from design.md_
    - _Requirements: 2.6_

  - [x] 8.2 Wire the chosen target through to the service call
    - After confirmation, call `_wallpaperService.setWallpaperByIndex(index, target: chosenTarget)`
    - _Expected_Behavior: Property 6 from design.md_
    - _Requirements: 2.6_

  - [x] 8.3 Handle `WallpaperSetOutcome` on success
    - If `appliedDirectly` (Android): show the existing green "Wallpaper set successfully!" snackbar, unchanged
    - If `savedToPhotos` (iOS): show the success snackbar, then a follow-up instructional dialog tailored to `chosenTarget` (e.g. "Saved to Photos. Open Photos → select the image → Share → Use as Wallpaper → choose Lock Screen / Home Screen / Both.")
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='wallpaper', action='setWallpaper')_
    - _Expected_Behavior: Property 5, 6 from design.md_
    - _Preservation: Property 9 — Android success snackbar unchanged_
    - _Requirements: 2.5, 2.6_

  - [x] 8.4 Handle `PhotosPermissionDeniedException` on failure
    - Catch this typed exception specifically (before the generic `catch (e)` block) and show a Settings-guiding dialog ("Open Settings" → calls `openSettings` on `WALLPAPER_CHANNEL`) instead of the generic red error snackbar
    - Leave the existing `kIsWeb`/"Mobile Only Feature" dialog path and the generic `catch (e)` fallback for any other error unchanged
    - _Bug_Condition: isBugCondition(input) where (platform='ios', page='wallpaper', action='setWallpaper')_
    - _Expected_Behavior: Property 5 from design.md_
    - _Requirements: 2.5_

  - [x] 8.5 Verify bug condition exploration sub-case 1f now passes
    - **Property 1: Expected Behavior** - Wallpaper Target Choice Honored
    - **IMPORTANT**: Re-run the SAME test (1f) from task 1 — do NOT write a new test
    - Run sub-case 1f against the fixed dialog
    - **EXPECTED OUTCOME**: PASSES — the dialog now renders the Lock/Home/Both `RadioListTile` choice on both platforms
    - _Requirements: 2.6_

  - [x] 8.6 Verify preservation sub-cases 2b and 2d still pass
    - **Property 2: Preservation** - Wallpaper Defaults, Broken-URL Handling, and Cache Unchanged
    - **IMPORTANT**: Re-run the SAME tests from task 2 — do NOT write new tests
    - Run sub-cases 2b and 2d against the fixed page/service
    - **EXPECTED OUTCOME**: Both PASS — default-target Android behavior, broken-URL hiding, and CDN cache/TTL logic are unaffected
    - _Requirements: 3.4, 3.6, 3.7_

  - [x] 8.7 Update/extend `test/features/settings/wallpaper_settings_page_test.dart`
    - Add coverage: confirmation dialog renders exactly 3 `RadioListTile<WallpaperTarget>` options defaulting to Home Screen
    - Add coverage: confirming the dialog calls `setWallpaperByIndex` with the chosen `target`
    - Add coverage: a `PhotosPermissionDeniedException` thrown by the service surfaces a Settings-guiding dialog, not the generic red error snackbar
    - Add coverage: a `savedToPhotos` outcome shows the success snackbar followed by the tailored instructional dialog; an `appliedDirectly` outcome shows only the existing success snackbar
    - _Requirements: 2.5, 2.6_

- [x] 9. Checkpoint - Ensure all tests pass
  - Run the full exploration suite (task 1, sub-cases 1a–1f) against the FIXED code — confirm all now PASS
  - Run the full preservation suite (task 2, sub-cases 2a–2d) against the FIXED code — confirm all still PASS
  - Run all new/updated unit and property-based tests (3.2, 4.2, 6.9, 7.8, 8.7)
  - Run `flutter analyze` and the full `flutter test` suite to confirm no unrelated regressions
  - Manually verify on an iOS simulator: Ringtone page shows guidance for Phone Ringtone, works for App Notification Sound, no refresh icon; Wallpaper page shows the Lock/Home/Both picker and saves to Photos without a `MissingPluginException`
  - Manually verify on an Android device/emulator: all existing ringtone/notification/wallpaper flows behave exactly as before, now with the new Lock/Home/Both picker correctly mapped to native flags
  - Ask the user if questions arise
  - _Requirements: all (2.1–2.6, 3.1–3.7)_

## Notes

- **Execution order is linear**: tasks 1 and 2 (exploration and preservation
  tests) MUST run first, against the unfixed code, before any fix task.
  From there, tasks 3–8 proceed in numeric order, each verifying the
  relevant sub-cases from tasks 1 and 2 against the fixed code as it goes;
  task 9 is the final checkpoint once every prior task is complete.
- **File groups that touch disjoint files** (and so could be worked in any
  relative order without conflicting, even though they're listed
  sequentially): the iOS-native track (task 3 `RingtoneChannel.swift`, task 4
  `WallpaperChannel.swift`, task 5 `AppDelegate.swift`/`Info.plist`) is
  independent of the Dart ringtone-page track (task 6
  `ringtone_settings_page.dart`), which in turn is independent of the
  wallpaper track (tasks 7–8, `wallpaper_service.dart` then
  `wallpaper_settings_page.dart`). Within the wallpaper track, task 8 depends
  on the `WallpaperTarget` enum, `PhotosPermissionDeniedException`,
  `WallpaperSetOutcome`, and updated `setWallpaperByIndex` signature added in
  task 7, so task 7 must be finished before task 8 starts.
- **Testing approach**: sub-tasks 6.7/6.8, 7.6/7.7, and 8.5/8.6 re-run the
  exact exploration/preservation tests from tasks 1 and 2 (no new tests) to
  confirm each fix resolves its bug case without regressing Android or
  cross-platform behavior. New unit/property-based test coverage is added
  separately in 3.2, 4.2, 6.9, 7.8, and 8.7. Task 9 is the final full-suite
  checkpoint covering all of the above plus `flutter analyze` and manual
  iOS/Android verification.
