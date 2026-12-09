# Bugfix Requirements Document

## Introduction

Two settings features that work correctly on Android do not work on iOS,
and one related UI element needs a necessity check.

**Root cause investigation (confirmed in native code):**
`ios/Runner/AppDelegate.swift` is a stock `FlutterAppDelegate` with no custom
`FlutterMethodChannel` registered at all. `android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt`,
by contrast, fully implements `com.spiritual.app/ringtone` (`setRingtone`,
`setAppNotification`, `checkRingtone`, `checkAppNotification`, `resetRingtone`,
`resetAppNotification`, `checkPermission`, `openSettings`) and
`com.spiritual.app/wallpaper` (`setWallpaper`, `scheduleWallpaperAlarm`,
`cancelWallpaperAlarm`). Neither channel has any iOS-side handler, so every
`invokeMethod` call against them on iOS either hits a Dart-side
`Platform.isAndroid` guard (ringtone page) or throws `MissingPluginException`
(wallpaper page, which has no such guard).

A bundled `ios/Runner/sivoham_ringtone.caf` is already registered as an Xcode
resource (`project.pbxproj`), and `NSPhotoLibraryUsageDescription` is already
declared in `ios/Runner/Info.plist` — both are unused leftovers from
incomplete iOS work, not currently wired to anything.

Two platform facts constrain what "fixed" can mean on iOS, confirmed during
investigation and agreed with the user:
- iOS has no public API for a regular app to set the system **phone
  ringtone** — there is no permission to request that unlocks this, unlike
  Android's "Modify system settings" flow. This is a hard OS restriction,
  not a missing plugin.
- iOS has no public API to directly set the **home/lock screen wallpaper**
  either. The realistic iOS behavior is: save the image to Photos (using the
  already-declared `NSPhotoLibraryUsageDescription` permission) and guide the
  user to set it manually from the Photos app.

This bugfix does not change any Android business logic. It adds the missing
iOS-side native handling (or honest iOS-specific fallback messaging where no
API exists), and removes a redundant AppBar control, without touching the
working Android code paths.

## Bug Analysis

### Current Behavior (Defect)

1.1 WHEN a user on iOS taps SET for "Phone Ringtone" on the Sivoham Ringtone
page THEN the system shows the generic message "Only supported on Android"
(`ringtone_settings_page.dart` `_set()`), which doesn't explain that iOS has
no API for this at all, and reads as if the feature is simply disabled
rather than platform-impossible.

1.2 WHEN a user on iOS taps SET for "App Notification Sound" THEN the system
shows the same generic "Only supported on Android" message and never
attempts to request iOS notification permission or apply the bundled
`sivoham_ringtone.caf` as the app's notification sound, even though iOS
supports custom notification sounds.

1.3 WHEN the Sivoham Ringtone page loads or resumes on iOS THEN
`_checkAllStates()` returns immediately (`if (!Platform.isAndroid) return;`),
so the "ON"/"SET" badges for both sound types never reflect any real
iOS state — "Phone Ringtone" and "App Notification Sound" always render as
unset ("SET") regardless of what's actually configured.

1.4 WHEN a user is on the Sivoham Ringtone page on either platform THEN the
system renders a manual refresh icon in the AppBar whose only handler
(`_checkAllStates`) duplicates the automatic refresh that already runs via
`didChangeAppLifecycleState(resumed)` on return from system Settings,
making the icon an unnecessary extra control.

1.5 WHEN a user on iOS taps a wallpaper image to set it THEN
`_wallpaperService.setWallpaperByIndex()` invokes the
`com.spiritual.app/wallpaper` `setWallpaper` method, which has no iOS
handler, so the call throws a `MissingPluginException` that surfaces to the
user as a raw error in a red snackbar ("Error: MissingPluginException(...)")
instead of a meaningful message.

1.6 WHEN a user on either platform taps a wallpaper image to set it THEN the
confirmation dialog only offers "Cancel"/"Set Wallpaper" — it never asks
whether to apply the image to the Lock Screen, Home Screen, or Both, and
`setWallpaperByIndex()` always applies to the home screen only
(`setLockScreen` defaults to `false` and the page never overrides it).

### Expected Behavior (Correct)

2.1 WHEN a user on iOS taps SET for "Phone Ringtone" THEN the system SHALL
show iOS-specific explanatory guidance stating that iOS does not allow apps
to set the system ringtone directly and describing the manual steps to do
so, instead of the generic "Only supported on Android" message, and SHALL
NOT attempt a native call that cannot succeed.

2.2 WHEN a user on iOS taps SET for "App Notification Sound" THEN the system
SHALL request the iOS notification permission (guiding the user to Settings
if previously denied, mirroring the existing Android permission-dialog
pattern) and SHALL apply the bundled Sivoham sound as the app's notification
sound, giving the same success/error snackbar feedback pattern used on
Android, so this sound type works on iOS.

2.3 WHEN the Sivoham Ringtone page loads or resumes on iOS THEN the system
SHALL check the real iOS state for "App Notification Sound" (so its ON/SET
badge is accurate) and SHALL present "Phone Ringtone" as not available on
this platform rather than as an untouched/incorrect "SET" state.

2.4 The AppBar refresh icon on the Sivoham Ringtone page SHALL be removed,
since the existing resume-based lifecycle refresh already keeps the ON/SET
state in sync after any Settings round trip, on both Android and iOS.

2.5 WHEN a user on iOS taps a wallpaper image to set it THEN the system
SHALL NOT throw or surface a `MissingPluginException`; the system SHALL save
the image to the device's Photos library (using the existing
`NSPhotoLibraryUsageDescription` permission, requesting it if not yet
granted and guiding the user to Settings if denied) and SHALL show clear
in-app instructions for manually setting it as wallpaper from Photos.

2.6 WHEN a user on either platform taps a wallpaper image to set it THEN the
confirmation dialog SHALL ask the user to choose Lock Screen, Home Screen, or
Both before proceeding, and the choice SHALL be honored: on Android by
passing the corresponding flag(s) to the existing native `setWallpaper`
implementation, and on iOS by saving to Photos and tailoring the manual
instructions to the chosen target(s).

### Unchanged Behavior (Regression Prevention)

3.1 WHEN a user on Android sets, checks, resets, or is prompted for
permission to set "Phone Ringtone" or "App Notification Sound" THEN the
system SHALL CONTINUE TO behave exactly as it does today, with no changes to
`MainActivity.kt`'s `setupRingtoneChannel` logic.

3.2 WHEN a user on Android returns to the app after visiting system Settings
to grant "Modify system settings" permission THEN the system SHALL CONTINUE
TO automatically retry the pending ringtone/notification action via
`didChangeAppLifecycleState(resumed)`.

3.3 WHEN a user on either platform taps "Play Preview"/"Stop Preview" for the
Sivoham sound sample on the Ringtone page THEN the system SHALL CONTINUE TO
play/stop the bundled asset exactly as it does today.

3.4 WHEN a user on Android sets a wallpaper THEN the system SHALL CONTINUE
TO use the existing native `WallpaperManager`-based implementation
(image decode, fit-center scaling, centered compositing) with no changes to
that image-processing logic.

3.5 WHEN wallpaper auto-rotation is enabled on Android THEN the system SHALL
CONTINUE TO rotate wallpapers every 15 minutes via the existing native
`AlarmManager`/`WallpaperRotationReceiver` plus the Dart-side foreground
timer, unchanged.

3.6 WHEN a wallpaper image fails to decode (corrupt/undecodable URL) on
either platform THEN the system SHALL CONTINUE TO hide it from the grid via
the existing broken-URL tracking, unchanged.

3.7 WHEN the wallpaper list is loaded or refreshed on either platform THEN
the system SHALL CONTINUE TO use the existing CDN fetch, cache, and
1-hour TTL refresh logic in `wallpaper_service.dart`, unchanged.
