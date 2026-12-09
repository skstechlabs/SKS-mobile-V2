# iOS Ringtone & Wallpaper Fixes Bugfix Design

## Overview

Two settings features — Sivoham ringtone/notification sound and wisdom wallpapers —
work on Android but fail on iOS because `ios/Runner/AppDelegate.swift` registers no
`FlutterMethodChannel` at all for `com.spiritual.app/ringtone` or
`com.spiritual.app/wallpaper`. Every iOS call either dies behind a
`Platform.isAndroid` guard in Dart (ringtone page) or throws an unhandled
`MissingPluginException` (wallpaper page, which has no guard). A third, unrelated
issue is a redundant manual-refresh icon on the ringtone page that duplicates an
existing lifecycle-driven refresh.

The fix adds the missing iOS native handlers where iOS has a real capability
(app notification sound, saving an image to Photos), and replaces silent/incorrect
failures with honest, platform-appropriate messaging where iOS has **no** capability
at all (setting the system phone ringtone, setting the wallpaper directly). It also
extends the wallpaper confirmation flow to let the user choose Lock Screen / Home
Screen / Both on both platforms, and removes the redundant AppBar refresh icon.

**Strategy, by bug:**

| # | Area | iOS capability? | Fix |
|---|------|------------------|-----|
| 1.1 | Phone ringtone | None (no public API) | Replace generic message with honest iOS guidance; never call the native channel |
| 1.2 | App notification sound | Yes (`UNUserNotificationCenter` + bundled `.caf`) | Implement native iOS handler: request permission, install sound, persist state |
| 1.3 | State check (`_checkAllStates`) | Partial | Query real iOS state for notification sound; show ringtone as "not available," not "SET" |
| 1.4 | Redundant refresh icon | N/A | Remove the AppBar action; keep the existing resume-based refresh |
| 1.5 | Wallpaper `MissingPluginException` | Partial (save to Photos, not direct set) | Implement native iOS handler that saves to Photos and reports success/denial cleanly |
| 1.6 | No Lock/Home/Both choice | Yes, on both platforms | Replace single-button confirm dialog with a 3-way target picker; honor it on both platforms |

No Android native logic (`MainActivity.kt`) or Dart business logic changes except
the ones explicitly listed below — this is additive on iOS and strictly scoped on
the shared Dart layer.

## Glossary

- **Bug_Condition (C)**: Any user action on the Ringtone or Wallpaper settings
  pages that currently produces incorrect, unhelpful, or crashing behavior because
  of the missing iOS native handlers, the redundant refresh icon, or the missing
  wallpaper target choice.
- **Property (P)**: The platform-honest, non-crashing, capability-accurate
  behavior the fixed code must produce for each Bug_Condition case.
- **Preservation**: All Android native logic (`MainActivity.kt`) and all Dart
  behavior not explicitly touched by this fix (CDN fetch/cache/TTL, preview
  playback, broken-URL hiding, Android permission-retry flow) must behave
  identically before and after the fix.
- **RINGTONE_CHANNEL**: The Flutter `MethodChannel` named
  `com.spiritual.app/ringtone`, implemented fully on Android in
  `MainActivity.kt` and currently unimplemented on iOS.
- **WALLPAPER_CHANNEL**: The Flutter `MethodChannel` named
  `com.spiritual.app/wallpaper`, implemented fully on Android in
  `MainActivity.kt` and currently unimplemented on iOS.
- **WallpaperTarget**: A new tri-state choice — `lockScreen`, `homeScreen`, or
  `both` — that the user picks in the wallpaper confirmation dialog, replacing
  the current hardcoded home-screen-only behavior.
- **PHPhotoLibrary add-only authorization**: The iOS API
  (`PHPhotoLibrary.requestAuthorization(for: .addOnly)`) used to request
  permission to *write* a new photo without needing full library read access —
  the least-privilege iOS equivalent of what `NSPhotoLibraryUsageDescription`
  already declares for this app.
- **UNNotificationSound**: The iOS API for referencing a custom sound file
  (`.caf`/`.aiff`/`.wav`, ≤30s) bundled in the app or placed in
  `<Application Home>/Library/Sounds/`, used for local/push notification sounds.

## Bug Details

### Bug Condition

The bug manifests whenever a user on iOS interacts with a ringtone/notification
control or a wallpaper-setting control that assumes Android-only native support,
or whenever either platform's UI exposes a control that is redundant (refresh
icon) or incomplete (missing Lock/Home/Both choice).

**Formal Specification:**

```
FUNCTION isBugCondition(input)
  INPUT: input of type UserAction
    // input.platform : 'ios' | 'android'
    // input.page     : 'ringtone' | 'wallpaper'
    // input.action   : 'setRingtone' | 'setAppNotification' | 'checkState'
    //                 | 'viewRefreshIcon' | 'setWallpaper' | 'viewWallpaperDialog'
  OUTPUT: boolean

  IF input.platform == 'ios' AND input.page == 'ringtone'
     AND input.action == 'setRingtone' THEN
    RETURN true   // 1.1 — generic "Only supported on Android" message

  IF input.platform == 'ios' AND input.page == 'ringtone'
     AND input.action == 'setAppNotification' THEN
    RETURN true   // 1.2 — no permission request, no native handler at all

  IF input.platform == 'ios' AND input.page == 'ringtone'
     AND input.action == 'checkState' THEN
    RETURN true   // 1.3 — _checkAllStates() short-circuits, ON/SET badges are fictional

  IF input.page == 'ringtone' AND input.action == 'viewRefreshIcon' THEN
    RETURN true   // 1.4 — redundant control present on BOTH platforms

  IF input.platform == 'ios' AND input.page == 'wallpaper'
     AND input.action == 'setWallpaper' THEN
    RETURN true   // 1.5 — MissingPluginException surfaces as a raw red snackbar

  IF input.page == 'wallpaper' AND input.action == 'viewWallpaperDialog' THEN
    RETURN true   // 1.6 — no Lock/Home/Both choice offered on EITHER platform

  RETURN false
END FUNCTION
```

### Examples

- **1.1**: iOS user taps SET on "Phone Ringtone" → sees "Only supported on
  Android" (orange snackbar) → no explanation, reads as a disabled feature
  rather than an OS limitation.
- **1.2**: iOS user taps SET on "App Notification Sound" → sees the same
  generic message → no iOS permission prompt is ever shown, no `.caf` sound is
  ever installed, even though iOS fully supports custom notification sounds.
- **1.3**: iOS user opens the Ringtone page → both cards render "SET" (unset)
  regardless of real device state, because `_checkAllStates()` returns
  immediately on `!Platform.isAndroid`.
- **1.4**: Either-platform user sees a refresh icon in the AppBar whose handler
  (`_checkAllStates`) is already invoked automatically on
  `didChangeAppLifecycleState(resumed)` — tapping it does nothing a resume
  wouldn't already do.
- **1.5**: iOS user taps a wallpaper image → `setWallpaperByIndex()` calls the
  native `setWallpaper` method → no iOS handler exists →
  `MissingPluginException(No implementation found for method setWallpaper...)`
  is thrown and surfaces verbatim in a red snackbar.
- **1.6 (edge case)**: Either-platform user taps a wallpaper image → dialog
  only offers Cancel/"Set Wallpaper" → the image is silently always applied to
  the home screen only, with no way to target the lock screen.

## Expected Behavior

### Preservation Requirements

**Unchanged Behaviors:**
- Every Android code path in `MainActivity.kt`'s `setupRingtoneChannel` and
  `setupWallpaperChannel` — `setRingtone`, `setAlarm`, `setAppNotification`,
  `checkRingtone`/`checkAlarm`/`checkAppNotification`, `resetRingtone`/
  `resetAlarm`/`resetAppNotification`, `checkPermission`, `openSettings`, and
  `setWallpaper`'s image decode/fit-center-scale/centered-compose logic.
- Android's "Modify system settings" permission-dialog → open Settings →
  `didChangeAppLifecycleState(resumed)` auto-retry flow for ringtone/alarm.
- "Play Preview"/"Stop Preview" of the bundled Sivoham sound sample, on either
  platform.
- Wallpaper CDN fetch, local cache, and 1-hour TTL refresh logic in
  `wallpaper_service.dart`.
- Broken-wallpaper-URL hiding (`_brokenUrls` tracking) in
  `wallpaper_settings_page.dart`.
- Wallpaper auto-rotation on Android (`AlarmManager`/
  `WallpaperRotationReceiver` + the Dart foreground `Timer`).

**Scope:**
All inputs that do NOT match `isBugCondition` — i.e., anything on Android, plus
the sound-preview and CDN/cache logic on either platform — must be completely
unaffected by this fix.

**Out of scope (explicitly not touched by this fix):** `WallpaperService.enable()`
/ `disable()` / `changeNow()` (the 15-minute auto-rotation toggle) are not listed
in the Bug Analysis and are not changed here. They still call
`scheduleWallpaperAlarm`/`cancelWallpaperAlarm`/the Android-only rotation flow;
on iOS these remain unreachable through the UI covered by this spec. This is a
known latent gap, flagged for a future spec rather than fixed here, per the
"no unrequested changes" rule.

## Hypothesized Root Cause

Confirmed via code inspection (not merely hypothesized):

1. **No iOS `FlutterMethodChannel` registration at all**: `AppDelegate.swift` is
   a stock `FlutterAppDelegate` subclass. It calls
   `GeneratedPluginRegistrant.register(with: self)` and nothing else — no
   `MethodChannel(name: "com.spiritual.app/ringtone", ...)` or
   `.../wallpaper` is ever created, so every `invokeMethod` call against either
   channel on iOS either hits a `Platform.isAndroid` Dart guard or throws
   `MissingPluginException`.

2. **Dart treats "no iOS implementation" as "disabled," not "platform-limited"**:
   `ringtone_settings_page.dart`'s `_set()` and `_checkAllStates()` both use a
   blanket `if (!Platform.isAndroid)` guard that collapses three different iOS
   realities (ringtone: truly impossible; app notification: fully possible, just
   unimplemented; refresh: irrelevant) into one generic message.

3. **No capability gap analysis for the wallpaper page**: `setWallpaperByIndex()`
   has no platform guard at all (only a `kIsWeb` guard), so the
   `MissingPluginException` is never caught specifically — it falls into the
   generic `catch (e)` block in `_setSpecificWallpaper()`, which only special-cases
   the `kIsWeb` error string.

4. **Unused leftovers suggest incomplete prior iOS work**: `sivoham_ringtone.caf`
   is already an Xcode-bundled resource, and `NSPhotoLibraryUsageDescription` is
   already declared in `Info.plist`, but neither is wired to any Swift code —
   both are exactly the pieces an iOS implementation of notification-sound and
   Photos-save would need.

5. **Confirmation dialog was designed before a target choice was a requirement**:
   `_setSpecificWallpaper()`'s dialog and `setWallpaperByIndex()`/`setWallpaper`
   (native Kotlin) were built with an implicit "home screen only" assumption
   (`setLockScreen` defaults to `false` and is never overridden), so there was
   never a Lock/Home/Both choice to begin with, on either platform.

## Correctness Properties

Property 1: Bug Condition — iOS Phone Ringtone Honest Guidance

_For any_ input where the bug condition holds for `(platform='ios', page='ringtone', action='setRingtone')`,
the fixed `_set('ringtone')` SHALL show iOS-specific explanatory guidance (stating
that iOS has no API for apps to set the system ringtone, with the manual steps)
and SHALL NOT invoke the native `RINGTONE_CHANNEL`.

**Validates: Requirements 2.1**

Property 2: Bug Condition — iOS App Notification Sound Works

_For any_ input where the bug condition holds for `(platform='ios', page='ringtone', action='setAppNotification')`,
the fixed code SHALL request iOS notification permission (showing a
Settings-guiding dialog and retrying on resume if previously denied, mirroring
the Android permission-dialog pattern) and, once granted, SHALL install the
bundled Sivoham sound so the app's custom notification sound is usable on iOS,
giving the same success/error snackbar feedback Android gives today.

**Validates: Requirements 2.2**

Property 3: Bug Condition — iOS Ringtone Page State Accuracy

_For any_ input where the bug condition holds for `(platform='ios', page='ringtone', action='checkState')`,
the fixed `_checkAllStates()` SHALL query the real iOS state for "App
Notification Sound" (accurate ON/SET badge) and SHALL render "Phone Ringtone"
as not-available-on-this-platform rather than as an untouched/incorrect "SET"
state.

**Validates: Requirements 2.3**

Property 4: Bug Condition — Redundant Refresh Icon Removed

_For any_ input where the bug condition holds for `(page='ringtone', action='viewRefreshIcon')`,
the fixed Ringtone page SHALL NOT render an AppBar refresh icon, on either
platform.

**Validates: Requirements 2.4**

Property 5: Bug Condition — iOS Wallpaper Save-to-Photos, No Crash

_For any_ input where the bug condition holds for `(platform='ios', page='wallpaper', action='setWallpaper')`,
the fixed `setWallpaperByIndex()` SHALL NOT throw or surface a
`MissingPluginException`; it SHALL request Photos add-only permission if not
yet granted (guiding the user to Settings if denied), save the image to Photos
once granted, and show clear in-app manual-set instructions.

**Validates: Requirements 2.5**

Property 6: Bug Condition — Wallpaper Target Choice Honored

_For any_ input where the bug condition holds for `(page='wallpaper', action='viewWallpaperDialog')`,
the fixed confirmation dialog SHALL ask the user to choose Lock Screen, Home
Screen, or Both before proceeding, and the fixed code SHALL honor that choice —
on Android by passing the corresponding flag(s) to the existing native
`setWallpaper` implementation, and on iOS by tailoring the manual instructions
to the chosen target(s).

**Validates: Requirements 2.6**

Property 7: Preservation — Android Ringtone/Notification Logic Unchanged

_For any_ input where the bug condition does NOT hold and the platform is
Android, the fixed ringtone/notification code SHALL produce exactly the same
result as the original code — no changes to `MainActivity.kt`'s
`setupRingtoneChannel`, and the Android permission-dialog → Settings →
resume-retry flow SHALL continue to work unchanged.

**Validates: Requirements 3.1, 3.2**

Property 8: Preservation — Sound Preview Unchanged

_For any_ input where the bug condition does NOT hold and the action is
Play/Stop Preview of the Sivoham sample, the fixed code SHALL produce exactly
the same result as the original code, on either platform.

**Validates: Requirements 3.3**

Property 9: Preservation — Android Wallpaper Image Processing Unchanged

_For any_ input where the bug condition does NOT hold and the platform is
Android, the fixed wallpaper-setting code SHALL continue to use the existing
native `WallpaperManager`-based decode/fit-center-scale/centered-compose logic
unchanged, and auto-rotation SHALL continue to fire every 15 minutes via the
existing `AlarmManager`/`WallpaperRotationReceiver` plus Dart foreground timer.

**Validates: Requirements 3.4, 3.5**

Property 10: Preservation — Wallpaper List/Cache and Broken-URL Handling Unchanged

_For any_ input where the bug condition does NOT hold, the fixed code SHALL
continue to hide undecodable wallpaper URLs via the existing broken-URL
tracking, and SHALL continue to use the existing CDN fetch/cache/1-hour-TTL
logic in `wallpaper_service.dart`, on either platform.

**Validates: Requirements 3.6, 3.7**

## Fix Implementation

### iOS native layer (new)

**File**: `ios/Runner/RingtoneChannel.swift` *(new file)*

Registers a handler for `RINGTONE_CHANNEL` (`com.spiritual.app/ringtone`) that
implements only the methods iOS can honestly support, so the channel never
throws `MissingPluginException` for any method the Dart side still calls on iOS:

1. **`setAppNotification(path, title)`**:
   - Check `UNUserNotificationCenter.current().getNotificationSettings()`.
     If `.notDetermined`, request `[.alert, .sound, .badge]` authorization.
     If denied, return a `FlutterError(code: "NOTIFICATION_PERMISSION_DENIED")`.
   - Copy the bundled `sivoham_ringtone.caf` (via `Bundle.main.url(forResource:
     "sivoham_ringtone", withExtension: "caf")`) into
     `<Application Home Directory>/Library/Sounds/sivoham_ringtone.caf` — the
     location iOS requires for `UNNotificationSound(named:)` to resolve a
     custom sound for local and push notifications.
   - Persist a `UserDefaults` flag (`ios_app_notification_sound_enabled`) and
     return `true`.
   - *Assumption, called out explicitly*: the remote push payload's `sound`
     field (configured in the OneSignal dashboard/template) must reference
     `"sivoham_ringtone.caf"` for push notifications to actually play it. That
     backend configuration is outside this app's code and outside this
     bugfix's scope — this fix makes the sound available on-device and makes
     the toggle state accurate; it does not alter OneSignal server config.
   - **Note:** the `path` argument Dart passes today is the bundled `.mp3`
     asset copied to a temp file (used for Android's MediaStore insert). The
     iOS handler ignores `path` and uses the already-bundled `.caf` instead,
     since iOS custom notification sounds must be `.caf`/`.aiff`/`.wav`.
2. **`checkAppNotification`**: return `true` only if the `UserDefaults` flag is
   set AND current notification authorization is still `.authorized` (keeps
   the badge honest if the user later revokes permission in Settings).
3. **`resetAppNotification`**: clear the `UserDefaults` flag; return `true`.
4. **`checkRingtone` / `checkPermission`**: return `false` (iOS has no concept
   of either; Dart no longer calls these for the ringtone type on iOS, see below).
5. **`openSettings`**: `UIApplication.shared.open(URL(string:
   UIApplication.openSettingsURLString)!)`; return `true`. Reused by the
   iOS notification-permission-denied retry flow.
6. **`setRingtone`**: not implemented (`result(FlutterError(code:
   "NOT_SUPPORTED", message: "iOS has no API to set the system ringtone"))`) —
   defensive only; Dart is fixed to never call this on iOS (Property 1).
7. Any other method: `result(FlutterMethodNotImplemented)`.

**File**: `ios/Runner/WallpaperChannel.swift` *(new file)*

Registers a handler for `WALLPAPER_CHANNEL` (`com.spiritual.app/wallpaper`):

1. **`setWallpaper(path, target)`** *(same method name Dart already calls;
   iOS interprets it as "save to Photos" since direct wallpaper-setting has no
   public API)*:
   - Check `PHPhotoLibrary.authorizationStatus(for: .addOnly)`.
   - If `.notDetermined`, request `PHPhotoLibrary.requestAuthorization(for:
     .addOnly)`.
   - If `.denied`/`.restricted`, return `FlutterError(code:
     "PHOTOS_PERMISSION_DENIED")`.
   - If `.authorized`/`.limited`, save the file via
     `PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest
     .creationRequestForAssetFromImage(atFileURL: fileURL) }` and return
     `true`/`false` based on the completion handler's `success`.
   - The `target` argument (`"lock"`/`"home"`/`"both"`) is accepted but not
     used natively — Photos has no API to pre-target an image to a screen.
     Dart uses `target` only to tailor the in-app instructions shown after a
     successful save (Property 6).
2. **`openSettings`**: same `UIApplication.openSettingsURLString` pattern as
   the ringtone channel, reused for the Photos-permission-denied retry flow.
3. **`scheduleWallpaperAlarm` / `cancelWallpaperAlarm`**: `result(false)` —
   iOS has no background wallpaper-rotation capability; out of scope (see
   "Out of scope" above). Returning `false` instead of leaving the method
   unimplemented avoids a `MissingPluginException` if these are ever reached
   from iOS in the future.

**File**: `ios/Runner/AppDelegate.swift`

After `GeneratedPluginRegistrant.register(with: self)`, obtain the root
`FlutterViewController` and register both new handlers:

```swift
GeneratedPluginRegistrant.register(with: self)
if let controller = window?.rootViewController as? FlutterViewController {
  RingtoneChannel.register(with: controller.binaryMessenger)
  WallpaperChannel.register(with: controller.binaryMessenger)
}
return super.application(application, didFinishLaunchingWithOptions: launchOptions)
```

**File**: `ios/Runner/Info.plist`

Add `NSPhotoLibraryAddUsageDescription` (least-privilege add-only key, used by
`PHPhotoLibrary.requestAuthorization(for: .addOnly)`), e.g. "We need
permission to save wallpaper images to your Photos library." The existing
`NSPhotoLibraryUsageDescription` key is left untouched (unrelated, not removed —
out of scope to clean up).

### Dart layer changes

**File**: `lib/features/settings/ringtone_settings_page.dart`

1. `_checkAllStates()`: remove the blanket `if (!Platform.isAndroid) return;`.
   Query `checkAppNotification` on both platforms; only query `checkRingtone`
   on Android (iOS has no ringtone state to check — leave `_ringtoneEnabled`
   `false` and render it via the new "not available" path, not as "SET").
2. `_set(type)`: remove the blanket
   `if (!Platform.isAndroid) { _snack('Only supported on Android', ...); return; }`.
   Replace with per-type, per-platform routing:
   - `type == 'ringtone' && !Platform.isAndroid` → show a new
     `_showIOSRingtoneGuidanceDialog()` (explains the OS limitation and the
     manual Settings steps) and return — **no native call is made** (Property 1).
   - `type == 'appNotification' && !Platform.isAndroid` → call a new
     `_channel.invokeMethod<bool>('checkNotificationPermission')` iOS-only
     pre-check; if denied, set `_pendingType = 'appNotification'` and show the
     existing `_showPermissionDialog(type)` with iOS-specific copy ("Enable
     notifications in Settings," calling `openSettings`), reusing the existing
     resume-retry mechanism unchanged. If granted, fall through to
     `_executeSet(type)` exactly as today.
   - All Android branches are untouched (Property 7).
3. `names` map in `_showPermissionDialog`: add `'appNotification': 'app
   notification sound'` entry (needed now that this dialog can show for that
   type too) and branch the "Steps" copy by `Platform.isAndroid` vs iOS
   (iOS steps: Settings → Notifications → SKS → Allow Notifications).
4. `_buildCard`/`_buildCardContent`: add an `isAvailableOnPlatform` parameter
   (default `true`). For the ringtone card, pass
   `isAvailableOnPlatform: Platform.isAndroid`. When `false`, render a neutral
   grey "info" pill (not the orange "SET" call-to-action, not an "ON" badge) —
   visually distinct from both states per Property 3 — that still calls
   `_set(type)` on tap so the guidance dialog remains reachable.
5. `build()`: remove the AppBar `actions: [IconButton(icon: Icons.refresh, ...)]`
   entirely (Property 4). No replacement control is added.
6. Add `_showIOSRingtoneGuidanceDialog()`: a simple `AlertDialog` (same visual
   shape as `_showPermissionDialog`) explaining iOS has no API for apps to set
   the system ringtone, with manual steps (Settings → Sounds & Haptics →
   Ringtone) and a single "Got it" dismiss button — no settings deep-link
   needed since there's no permission to grant.

**File**: `lib/core/services/wallpaper_service.dart`

1. Add `enum WallpaperTarget { lockScreen, homeScreen, both }` and a private
   `String _targetArg(WallpaperTarget t)` mapping to `'lock'|'home'|'both'`
   for the channel call.
2. `setWallpaperByIndex(int index, {WallpaperTarget target =
   WallpaperTarget.homeScreen})`:
   - Keep the existing `kIsWeb` guard, `_ensureLoaded()`, index validation, and
     `_downloadImageFromCDN()` call unchanged (Property 10).
   - Branch on platform:
     - **Android** (unchanged image source/processing): call
       `platform.invokeMethod('setWallpaper', {'path': file.path, 'target':
       _targetArg(target)})`.
     - **iOS**: call the same method name `'setWallpaper'` with the same args;
       catch `PlatformException(code: 'PHOTOS_PERMISSION_DENIED')` and rethrow
       as a typed `PhotosPermissionDeniedException` so the settings page can
       show a Settings-guiding dialog instead of a generic error.
   - Return a small result value (`WallpaperSetOutcome { appliedDirectly,
     savedToPhotos }`) so the UI knows whether to show Android's existing
     plain success snackbar or iOS's additional manual-instructions dialog.
   - Persist `_prefKeyCurrentIndex`/`_prefKeyLastUpdate` exactly as today on
     success, on both platforms, so the "Current" badge keeps working.
3. `_setNextWallpaper()` (auto-rotation): unchanged — continues to call
   `setWallpaper` with no `target` override, defaulting to `homeScreen`,
   preserving today's Android rotation behavior (Property 9). Not reachable
   on iOS today and left that way (out of scope, see above).

**File**: `lib/features/settings/wallpaper_settings_page.dart`

1. `_setSpecificWallpaper(index)`: replace the Cancel/"Set Wallpaper" dialog
   body with a 3-option choice (e.g. `RadioListTile<WallpaperTarget>` for Lock
   Screen / Home Screen / Both, defaulting to Home Screen to match today's
   implicit default) plus Cancel/Confirm actions (Property 6).
2. After confirmation, call
   `_wallpaperService.setWallpaperByIndex(index, target: chosenTarget)`.
3. On success:
   - If the outcome is `appliedDirectly` (Android): show the existing green
     "Wallpaper set successfully!" snackbar, unchanged.
   - If the outcome is `savedToPhotos` (iOS): show the success snackbar, then
     a follow-up instructional dialog tailored to `chosenTarget` (e.g. "Saved
     to Photos. Open Photos → select the image → Share → Use as Wallpaper →
     choose Lock Screen / Home Screen / Both.").
4. On `PhotosPermissionDeniedException`: show a Settings-guiding dialog
   ("Open Settings" → calls `_wallpaperService` → `openSettings` on
   `WALLPAPER_CHANNEL`) instead of the generic red error snackbar (Property 5).
5. The existing `kIsWeb`/"Mobile Only Feature" dialog path is unchanged.

## Testing Strategy

### Validation Approach

Surface concrete counterexamples on the current (unfixed) iOS behavior first —
confirming the generic-message, `MissingPluginException`, and stale-state
symptoms described in the Bug Analysis — then verify the fix resolves them
while leaving every Android and non-iOS-specific path byte-for-byte unchanged.

### Exploratory Bug Condition Checking

**Goal**: Confirm the root cause (missing iOS channel registration) before
writing the fix, and rule out any other contributing cause.

**Test Plan**: On an iOS simulator/device running the UNFIXED app, exercise
each control and record the actual failure.

**Test Cases**:
1. **iOS Ringtone SET**: tap SET on "Phone Ringtone" → expect the generic
   "Only supported on Android" snackbar (confirms 1.1).
2. **iOS App Notification SET**: tap SET on "App Notification Sound" → expect
   the same generic snackbar, with no OS permission prompt ever appearing
   (confirms 1.2).
3. **iOS Ringtone page load**: open the page fresh → expect both cards to
   render "SET" with no network/native call ever firing (confirms 1.3, via a
   breakpoint/log check in `_checkAllStates`).
4. **iOS Wallpaper tap**: tap any wallpaper image → expect a red snackbar
   containing `MissingPluginException` (confirms 1.5).
5. **Either-platform wallpaper dialog**: tap any wallpaper image → expect the
   confirmation dialog to only offer Cancel/"Set Wallpaper", with no target
   choice (confirms 1.6).

**Expected Counterexamples**: generic/incorrect messaging on iOS ringtone
actions, an unhandled `MissingPluginException` on iOS wallpaper actions, and a
dialog missing the Lock/Home/Both choice on both platforms — all consistent
with "no iOS channel registration" and "no target-choice UI" as root causes.

### Fix Checking

**Goal**: Verify that for every input where the bug condition holds, the fixed
code produces the behavior defined in Properties 1–6.

**Pseudocode:**
```
FOR ALL input WHERE isBugCondition(input) DO
  result := fixedHandler(input)
  ASSERT expectedBehavior(result)   // per Property 1–6, keyed by input.action
END FOR
```

### Preservation Checking

**Goal**: Verify that for every input where the bug condition does NOT hold,
the fixed code produces the same result as the original code (Properties 7–10).

**Pseudocode:**
```
FOR ALL input WHERE NOT isBugCondition(input) DO
  ASSERT originalHandler(input) = fixedHandler(input)
END FOR
```

**Testing Approach**: Property-based testing is most valuable here for the
Dart-side branching logic (`_set`, `_checkAllStates`, `setWallpaperByIndex`),
generating random combinations of `(platform, type, permissionGranted,
target)` to confirm the Android branches never change their observable calls
or return values regardless of the new iOS branches added alongside them.

**Test Plan**: Observe Android behavior on the UNFIXED code for each case
below, then assert the fixed code matches exactly.

**Test Cases**:
1. **Android ringtone/notification set/reset/check**: unchanged across all
   permission states.
2. **Android wallpaper set, default target**: calling
   `setWallpaperByIndex(index)` with no explicit `target` continues to apply
   to the home screen only, matching today's default.
3. **Sound preview**: Play/Stop Preview produces identical player state
   transitions on both platforms.
4. **Broken-URL hiding and CDN cache/TTL**: identical on both platforms.

### Unit Tests

- `RingtoneChannel`/`WallpaperChannel` (iOS, Swift/XCTest): permission-state
  branching (`notDetermined`/`authorized`/`denied`) for both
  `setAppNotification` and `setWallpaper`, independent of UI.
- `ringtone_settings_page.dart`: `_set('ringtone')` on iOS never invokes the
  method channel; `_set('appNotification')` on iOS invokes
  `checkNotificationPermission` before `setAppNotification`; `_checkAllStates`
  calls `checkAppNotification` on both platforms and `checkRingtone` only on
  Android.
- `wallpaper_service.dart`: `setWallpaperByIndex` maps each `WallpaperTarget`
  to the correct channel argument and platform-specific method/outcome.

### Property-Based Tests

- Generate random `(platform, type, permissionState)` tuples for
  `ringtone_settings_page._set` and assert: Android behavior is invariant to
  any iOS-only branch added; iOS `ringtone` never calls the channel; iOS
  `appNotification` always checks permission first.
- Generate random `WallpaperTarget` values and assert the Android channel
  argument and iOS instruction text both vary correctly and exhaustively with
  the chosen target, while the downloaded-image/CDN-cache path stays constant.

### Integration Tests

- Full iOS flow: grant notification permission → SET "App Notification Sound"
  → badge shows ON → background/resume → badge stays accurate.
- Full iOS flow: deny Photos permission → tap wallpaper → see
  Settings-guiding dialog → grant via Settings → resume → image saved to
  Photos → tailored instructions shown for the previously-chosen target.
- Full Android flow (regression): SET ringtone/notification and set wallpaper
  with each of the three new target choices → confirm existing success paths
  and `MainActivity.kt` flag mapping are unaffected.
