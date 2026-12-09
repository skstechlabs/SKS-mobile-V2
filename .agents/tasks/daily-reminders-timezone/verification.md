# Daily Reminders — floating local-time verification record

Branch `fix/daily-reminders-invalid-token`, worktree `.worktrees/daily-reminders-token-fix`.
Semantics verified: `06:00` means 06:00 local wall clock in whatever zone the device is in
now — travel and DST must not move it.

Every command below was run from the worktree root.

| Criterion | Verified how | Result |
| --- | --- | --- |
| `flutter_timezone` resolves and is compatible with `timezone ^0.9.2` | `flutter pub add --dry-run flutter_timezone`, then `flutter pub get` | **Pass.** `flutter_timezone 5.1.1` added; the only other change is `equatable 2.0.7 → 2.1.0` (inside the project's existing `^2.0.5`). `timezone` stayed at the locked 0.9.4. `Changed 2 dependencies!` |
| The `equatable` bump breaks nothing | Full `flutter test` before/after | **Pass.** No test moved because of it; the only count change is the 24 tests this branch adds. |
| `Asia/Kolkata` hardcode replaced by the device zone | `flutter run`-equivalent install + `adb logcat -s flutter:V` on emulator-5554 | **Pass.** Under the emulator set to `Asia/Kolkata`: `🌍 Device timezone resolved: Asia/Kolkata`. After switching the emulator to `Australia/Sydney`: `🌍 Device timezone resolved: Australia/Sydney`. Logs in `android-zone-kolkata.log` / `android-zone-sydney.log`. |
| Unknown zone falls back safely, startup never hangs | `flutter test test/core/services/reminder_timezone_test.dart` (group `resolveLocation never throws`) | **Pass.** Provider returning `null`, `''`, a throw, a 30-second hang (cut off by the 3-second timeout) and `Mars/Olympus` all return a `Location` and never throw. `Mars/Olympus` fell back to a zone matching the host's UTC offset (`Asia/Calcutta` on this machine). Legacy Android names `Asia/Calcutta`, `Europe/Kiev`, `GMT` resolve directly. |
| Next fire is computed in the local zone, correct in ≥3 offsets | `flutter test test/core/services/reminder_timezone_test.dart` | **Pass, 18 tests.** 06:00 in `Asia/Kolkata` (+05:30), `Australia/Sydney` (+10/+11) and `America/New_York` (−04/−05) each lands on 06:00 local on the right day, and the three `.toUtc()` instants are pairwise distinct. A half-hour zone keeps its minutes (06:30 at +05:30). |
| No DST drift (real tz-database dates) | same file, group `DST: the wall clock holds across a real transition` | **Pass.** `America/New_York` 07:00 Tuesdays across 2026-03-08 → `2026-03-10 07:00 −04:00`, elapsed gap 167 h not 168 h. `Europe/London` 07:00 Sundays across 2026-03-29 → 07:00 BST (167 h) and across 2026-10-25 → 07:00 GMT (169 h). |
| The old `Duration(days: 7)` math really did drift | throwaway `dart run` of the shipped algorithm verbatim | **Confirmed.** It produced `2026-03-10 08:00 −0400` for the same input — one hour late. The DST test above fails against it, so these tests are not vacuous. |
| Weekday evaluated in local zone, not UTC | same file, group `the weekday is evaluated locally, not in UTC` | **Pass.** 00:30 Tuesday IST is selected as Tuesday although the instant is Monday 19:00 UTC; 23:30 Sunday in Sydney stays Sunday. Month-end rollover (`2026-06-29` → `2026-07-06`) needs no special case. |
| Tests cannot pass trivially on a UTC machine | `TZ=UTC`, `TZ=America/New_York`, `TZ=Australia/Sydney`, `TZ=Asia/Kolkata flutter test test/core/services/reminder_timezone_test.dart` | **Pass, 18/18 under each.** Every assertion is made against an explicit `tz.Location`, so the host zone cannot satisfy them by accident. |
| Zone change cancels and reschedules | unit test (group `zone change detection`) **and** emulator | **Pass.** Unit: a changed provider reports `hasZoneChanged() == true` and records the new name; an unchanged one rewrites nothing; an unrecorded zone (every old build) reports changed. Emulator, same process (pid 26341, no restart): `🌍 Timezone changed Asia/Kolkata → Australia/Sydney — rescheduling reminders` → `✅ Cancelled all reminders` → `✅ Rescheduled 8 stored reminder(s) from storage`. |
| A reminder keeps its wall clock across a zone change, end to end | emulator-5554, logged-in account | **Pass.** `TzFix0900` created at 09:00 under `Asia/Kolkata` (`android-04-created-0900-kolkata.png`, log `at 09:00 Asia/Kolkata — next fire 2026-12-09 09:00:00.000+0530`). After switching the device to `Australia/Sydney` and resuming: `at 09:00 Australia/Sydney — next fire 2026-12-16 09:00:00.000+1100`, and the list still reads `09:00 AM • Wed` (`android-05-list-sydney-after-sync.png`). Stored JSON read back with `run-as`: `reminderTime` is still `09:00`. |
| Exact-alarm scheduling, OS-level fire time | `adb shell dumpsys alarm \| grep -A3 ScheduledNotificationReceiver` | **Pass.** Each pending alarm is `type=RTC_WAKEUP … exactAllowReason=policy_permission`, i.e. exact, not degraded to inexact. `origWhen` matches the reminder's wall clock in the *current* zone — `origWhen=2026-12-09 07:30:00.000` under IST, and `origWhen=… 06:00` for the 06:00 rows under AEDT. |
| A notification actually fires, at the intended wall-clock minute | reminder set two minutes ahead, app backgrounded, then `adb shell dumpsys notification --noredact` | **Pass (Asia/Kolkata).** `TzKolkata0726` was scheduled for 07:30 and the `reminders_channel` record shows `mLastNotificationUpdateTimeMs=1796781600273` = **2026-12-09 07:30:00.273 +05:30** — the exact requested minute. The alarm disappeared from `dumpsys alarm` at the same time and `AggregatedStats{key='com.spiritual.app', numPostedByApp=12}`. |
| Server instant must not overwrite a good local wall clock | **found broken on the emulator**, fixed, re-verified | **Pass after a fix.** Under `Australia/Sydney` the Reminders screen's sync rewrote every stored 06:00 to 10:30 — the server's `1970-01-01T00:30:00Z` read in the new zone (`android-03-BUG-sydney-instant-overwrote-wallclock.png`). `ReminderStorageService._mergedTime` now keeps the stored `HH:mm` whenever the server answers with an instant; a real `HH:mm` from the server is still taken as the newer edit. Covered by 6 new tests in `reminder_wall_clock_time_test.dart` built one hour off the stored value, so they hold at any host offset. Re-verified on device: `TzFix0900` stayed `09:00` through the zone change plus a successful sync. |
| Client never schedules from the server's instant | code path + device | **Pass.** Scheduling reads `ReminderStorageService` only; `syncFromServer` merges first and then re-applies. See `server-contract.md` for the current and proposed payload shapes — the backend was not changed (`git diff HEAD -- lib/core/services/api_service.dart` is empty). |
| Android reboot/upgrade survival | `AndroidManifest.xml` inspection + `adb shell dumpsys package com.spiritual.app` | **Pass, nothing to add.** `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM` and `USE_EXACT_ALARM` are declared; `ScheduledNotificationBootReceiver` handles `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED` and both `QUICKBOOT_POWERON` actions, and `ScheduledNotificationReceiver` is declared — exactly the `flutter_local_notifications` 17.2.4 README set. `dumpsys` reports `RECEIVE_BOOT_COMPLETED: granted=true` and `USE_EXACT_ALARM: granted=true`. The manifest has no diff on this branch. |
| Migration: one-time reschedule on upgrade | unit test + reasoning confirmed against the device | **Pass.** An old build never wrote `reminder_scheduled_zone`, so the first launch of this build finds it absent and reschedules every alarm under the resolved zone. On the emulator the cold-start `rescheduleAllFromStorage()` already re-creates all alarms in the correct zone and records it, so `reconcileTimezone()` right after is a no-op — the migration happens on the very first launch either way. |
| Deferred post-`runApp` startup preserved | `lib/main.dart` + device logs | **Pass.** The reschedule and the new `reconcileTimezone()` are both inside the existing post-`runApp` `Future.microtask`'s `_safe('ReminderSchedules (deferred)')` block; nothing moved onto the pre-`runApp` path. Device log order is unchanged: init, then `✅ Rescheduled N stored reminder(s) from storage`. |
| No new user-facing strings | `git diff HEAD -- assets/translations/` | **Pass, empty diff.** Zone reconciliation is silent, so `en.json`/`te.json` are untouched. |
| `flutter analyze` introduces no new error | full run | **Pass, at baseline.** `381 issues found.` with exactly one `error`: the pre-existing `isAudioCached` undefined at `lib/test_audio_infrastructure.dart:103`, a file this branch never touches. |
| `flutter test` regresses nothing | full run | **Pass.** `+1239 ~1 -2`. Baseline was 1215 pass / 1 skip / 2 fail; this branch adds 24 tests (18 timezone + 6 instant-overwrite) and the same 2 pre-existing failures remain: `test/audit/protected_asset_preservation_test.dart` (cannot load a gitignored `docs/modernization/...` file) and `test/widget_test.dart` (stock counter template). Neither was touched. |
| Debug build still compiles | `flutter build apk --debug` | **Pass.** `✓ Built build/app/outputs/flutter-apk/app-debug.apk`. |

## Exact commands run

```
flutter pub add --dry-run flutter_timezone      # > equatable 2.1.0 (was 2.0.7); + flutter_timezone 5.1.1
flutter pub get                                 # Changed 2 dependencies!
flutter analyze                                 # 381 issues found. (1 error, pre-existing)
flutter test                                    # +1239 ~1 -2  (2 failures pre-existing)
flutter test test/core/services/reminder_timezone_test.dart            # +18
TZ=UTC            flutter test test/core/services/reminder_timezone_test.dart   # +18
TZ=America/New_York flutter test test/core/services/reminder_timezone_test.dart # +18
TZ=Australia/Sydney flutter test test/core/services/reminder_timezone_test.dart # +18
TZ=Asia/Kolkata   flutter test test/core/services/reminder_timezone_test.dart   # +18
TZ=UTC            flutter test test/core/services/ test/core/repositories/ test/features/reminders/  # +115
TZ=Australia/Sydney flutter test test/core/services/ test/core/repositories/ test/features/reminders/ # +115
TZ=Asia/Kolkata   flutter test test/core/services/ test/core/repositories/ test/features/reminders/  # +115
flutter build apk --debug                       # ✓ Built app-debug.apk

adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s emulator-5554 shell dumpsys package com.spiritual.app | grep -i receive_boot   # granted=true
adb -s emulator-5554 shell cmd time_zone_detector set_auto_detection_enabled false
adb -s emulator-5554 shell cmd time_zone_detector set_time_zone_state_for_tests \
      --zone_id Australia/Sydney --user_should_confirm_id false        # `date` then prints AEDT
adb -s emulator-5554 shell dumpsys alarm | grep -A3 ScheduledNotificationReceiver
adb -s emulator-5554 shell dumpsys notification --noredact
adb -s emulator-5554 shell "run-as com.spiritual.app cat shared_prefs/FlutterSharedPreferences.xml"
```

The emulator was left on `Asia/Kolkata` with auto-detection off, as it was found.

## Evidence files

- `android-zone-kolkata.log`, `android-zone-sydney.log` — resolved zone and computed next fire per reminder.
- `android-01-list-asia-kolkata.png` — list under IST, no error banner, 06:00 AM / 07:00 PM.
- `android-02-created-0730-kolkata.png` — reminder created for 07:30 IST (the one that fired).
- `android-03-BUG-sydney-instant-overwrote-wallclock.png` — the bug this run found: 06:00 shown as 10:30 after the server sync under Sydney.
- `android-04-created-0900-kolkata.png` — `TzFix0900` created at 09:00 under IST, after the fix.
- `android-05-list-sydney-after-sync.png` — same reminder still 09:00 AM under Sydney, after a sync.
- `server-contract.md` — current vs proposed payload shapes.

## What an old-build user sees on upgrade

Nothing to do and nothing lost. The first launch of this build finds no `reminder_scheduled_zone`,
so it cancels every pending alarm and re-creates it from stored storage under the zone the device is
actually in. An IST user is unaffected (same zone, same times). A non-IST user's reminders move from
the hardcoded `Asia/Kolkata` instant to their own wall clock — a London user whose 06:00 reminder had
been firing at 01:30 now gets it at 06:00 — without opening the app's Reminders screen. Stored
reminder times are not rewritten by the upgrade, only the alarms. Users who already synced a reminder
to the server while abroad on an older build may have a shifted `HH:mm` persisted locally
(see the BUG screenshot); that value is now stable but is not retro-corrected, because the client
cannot tell which zone the server instant was created in until the backend sends `iana_timezone`.

## NOT VERIFIED

- **A notification firing under `Australia/Sydney`.** The fire under `Asia/Kolkata` was observed at
  the exact minute (row above); the second one was not. Two attempts were lost to the emulator being
  reinstalled under me (below) and to a mis-aimed `adb input` tap that landed in Google Calendar
  (draft discarded, `com.google.android.calendar` force-stopped, nothing saved).
- **The emulator is contended.** Another session repeatedly reinstalled `com.spiritual.app` during
  this run (`PackageManager: Update package com.spiritual.app code path …` at 13:24:03, with a build
  that still shows reminder times in UTC). Every Android result above was re-confirmed against a log
  line only this branch emits (`🌍 Device timezone resolved:`) so none of it came from the other
  build, but the device state is not exclusively mine.
- **An actual device reboot.** The manifest entries and the granted `RECEIVE_BOOT_COMPLETED` were
  checked; `adb reboot` was not run, so boot-time restoration is unobserved.
- **iOS was not verified at all in this run — not the resolved zone, not the cold start.**
  `flutter run -d 9F83A07B-6E8A-4E74-8A99-7F398C3C531F` was attempted twice and both times died in
  `pod install` while copying from the shared `~/Library/Caches/CocoaPods` (`[!] Cancelled`, then a
  crash inside `FileUtils.rm_rf` under `Pod::Downloader::Cache.lock`) — another session on this
  machine is running CocoaPods against the same cache, and forcing it would disrupt that build. So
  the iOS resolved zone and the no-permission-prompt-at-cold-start property are unverified **on this
  branch**. What is known: `DarwinInitializationSettings` still passes
  `requestAlertPermission/Badge/Sound: false` (unchanged, `git diff` on
  `reminder_notification_service.dart` shows only the timezone and next-fire edits), and
  `ios/Runner/AppDelegate.swift` was not touched. `flutter_timezone`'s iOS side returns
  `NSTimeZone.local` / `TimeZone.current.identifier`, a canonical IANA name, and the fallback chain
  prefers `Region/City` names and ends at `UTC` for exactly this reason — but none of that was
  observed running.
- **A real DST transition on a device.** DST is covered by unit tests against the tz database only;
  no emulator clock was moved across a transition.
- **The leftover test reminders** (`KiroVerify1130`, `KiroVerify0126`, `TzKolkata0726`, `TzFix0900`)
  and the throwaway production account from the earlier iteration still exist and still need
  deleting.
- **`is_profile_complete` was flipped to `true` in the emulator's own
  `shared_prefs/FlutterSharedPreferences.xml`** to get past the profile-setup gate and reach the
  Reminders screen. That is emulator-local data only — no production profile was created or
  submitted, and no app code depends on it.
