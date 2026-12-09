# Daily Reminders — floating local-time verification record

Branch `fix/daily-reminders-invalid-token`, worktree `.worktrees/daily-reminders-token-fix`.
Semantics verified: `06:00` means 06:00 local wall clock in whatever zone the device is in
now — travel, reboot and DST must not move it.

Every command below was run from the worktree root. Rows marked **(iteration 3)** are the ones
re-done or added to answer `review.md`; the rest were re-run unchanged.

| Criterion | Verified how | Result |
| --- | --- | --- |
| `flutter_timezone` resolves and is compatible with `timezone ^0.9.2` | `flutter pub get` | **Pass.** `flutter_timezone 5.1.1`; `timezone` stayed at the locked 0.9.4. The only other resolution change is `equatable 2.0.7 → 2.1.0` (inside the project's existing `^2.0.5`). |
| **(iteration 3)** SDK constraint covers the new plugin | `pubspec.yaml` + `flutter pub get` | **Pass.** `environment.sdk` raised `>=3.0.0` → `>=3.4.0 <4.0.0`, which is what `flutter_timezone` 5.x requires. Resolution and the full suite still pass on the local Dart 3.10.4. |
| **(iteration 3)** The `equatable` bump breaks nothing | Full `flutter test` + both platforms launched | **Pass.** No test moved because of it. Smoke pass on screens built from `Equatable` models: Android home (quotes, panchang, calendar, audio lists, reminders list, reminder form) and the iOS cold start both render — `android-08-…png`, `ios-02-…png`. |
| `Asia/Kolkata` hardcode replaced by the device zone | `flutter run -d emulator-5554` + `flutter run -d <iOS sim>` | **Pass, both platforms.** Android pid 6670: `🌍 Device timezone resolved: Asia/Kolkata`, then after the device was moved, `Australia/Sydney`. iOS pid 13968: `🌍 Device timezone resolved: Asia/Kolkata` = the host zone (`/etc/localtime → Asia/Kolkata`). Logs `android-resume-zone-change.log`, `ios-coldstart-zone.log`. |
| Unknown zone falls back safely, startup never hangs | `flutter test test/core/services/reminder_timezone_test.dart` | **Pass.** A provider returning `null`, `''`, a throw, a 30-second hang (cut off by the 3-second timeout) and `Mars/Olympus` all return a `Location` and never throw. Legacy Android names `Asia/Calcutta`, `Europe/Kiev`, `GMT` resolve directly. |
| Next fire is computed in the local zone, correct in ≥3 offsets | same file | **Pass.** 06:00 in `Asia/Kolkata` (+05:30), `Australia/Sydney` (+10/+11) and `America/New_York` (−04/−05) each lands on 06:00 local on the right day; the three `.toUtc()` instants are pairwise distinct; a half-hour zone keeps its minutes. |
| No DST drift (real tz-database dates) | same file, group `DST: the wall clock holds across a real transition` | **Pass.** `America/New_York` 07:00 Tuesdays across 2026-03-08 → `2026-03-10 07:00 −04:00`, elapsed gap 167 h not 168 h. `Europe/London` across 2026-03-29 → 07:00 BST (167 h) and across 2026-10-25 → 07:00 GMT (169 h). The shipped `Duration(days: 7)` algorithm produced `2026-03-10 08:00 −0400` for the same input, so these tests are not vacuous. |
| **(iteration 3)** The two wall clocks DST makes ill-defined | same group, 2 new tests | **Pass, behaviour pinned.** A nonexistent local time (02:30 on 2026-03-08 New York) is normalized by `tz.TZDateTime` onto the instant it would have had and fires once, reading 03:30 EDT (`fire.toUtc() == 2026-03-08T07:30Z`). An ambiguous time (01:30 on 2026-11-01) fires on its *first*, still-EDT occurrence (`05:30Z`), so the user is reminded once, not twice. |
| Weekday evaluated in local zone, not UTC | same file | **Pass.** 00:30 Tuesday IST is selected as Tuesday although the instant is Monday 19:00 UTC; 23:30 Sunday in Sydney stays Sunday; month-end rollover needs no special case. |
| Tests cannot pass trivially on a UTC machine | `TZ=UTC`, `TZ=America/New_York`, `TZ=Australia/Sydney`, `TZ=Asia/Kolkata` over the four reminder-time test files | **Pass, `+46` under each of the four.** Every assertion names an explicit `tz.Location`, so the host zone cannot satisfy it by accident. |
| **(iteration 3)** The production zone-change path cancels and reschedules | new `test/core/repositories/reminder_timezone_reconcile_test.dart` (7 tests) driving `ReminderRepository.reconcileTimezone()` | **Pass.** With a 07:00 reminder recorded under `Asia/Kolkata` and the device moved to `Australia/Sydney`: `cancelAllReminders()` called exactly once, then the reminder re-scheduled as `07:00/Australia/Sydney`, `tz.local` switched, the new zone recorded, a second pass a no-op, the stored `HH:mm` untouched, an inactive row cancelled instead of scheduled, an unrecorded zone (every old build) treated as changed, and a throwing zone provider swallowed. `hasZoneChanged()` — which no production code called — is gone; `reconcileTimezone` and the unit tests now share one helper, `ReminderTimezoneService.resolveZoneChange()`. |
| **(iteration 3)** …and does it on a real device, in a live process | emulator-5554, app running, zone flipped underneath it | **Pass, saved.** `android-resume-zone-change.log`, one pid (6670) throughout: cold start `🌍 Device timezone resolved: Asia/Kolkata` → `adb shell service call alarm 3 s16 Australia/Sydney` (`date` then prints AEDT) → HOME + relaunch → `🌍 Timezone changed Asia/Kolkata → Australia/Sydney — rescheduling reminders`, `✅ Cancelled all reminders`, then every reminder re-created at its own wall clock `+1100` (`at 10:30 Australia/Sydney — next fire 2026-12-13 10:30:00.000+1100`). A second resume with no zone change logs only `🌍 Device timezone resolved: Australia/Sydney` and does nothing. |
| A reminder keeps its wall clock across a zone change, end to end | emulator-5554, logged-in account | **Pass.** The list shows the identical wall clocks before and after the move (`android-06-list-sydney-after-resume-zone-change.png` vs `android-08-list-kolkata-after-reboot-same-wallclocks.png`): `10:30 AM`, `10:30 PM`, `11:30 PM`, `Every day`. Stored JSON read back with `run-as`: the `HH:mm` values are unchanged. |
| **(iteration 3)** A notification actually fires at the intended minute, in a second zone | reminder created for 17:00 while the device was in `Australia/Sydney`, then `adb shell dumpsys notification --noredact` | **Pass.** `SydneyFire1700` → `✅ Scheduled reminder 103 … at 17:00 Australia/Sydney — next fire 2026-12-09 17:00:00.000+1100`, and the posted record is `pkg=com.spiritual.app id=103 channel=reminders_channel importance=4 when=1796796000088` = **2026-12-09 17:00:00.088 +11:00**. Full capture in `android-sydney-notification-fired.log`. (The earlier `Asia/Kolkata` fire at 07:30:00.273 +05:30 stands from iteration 2.) |
| Exact-alarm scheduling | `adb shell dumpsys alarm \| grep -A3 ScheduledNotificationReceiver` | **Pass.** Every pending alarm is `type=RTC_WAKEUP … exactAllowReason=policy_permission` — exact, not degraded to inexact — and `origWhen` is the reminder's wall clock in the zone the alarms were created under. |
| **(iteration 3)** Android reboot survival, observed | `adb reboot`, then `dumpsys alarm` with the app never opened | **Pass.** Alarms are restored after the reboot without the app being launched (`ScheduledNotificationBootReceiver`), still at their pre-reboot instants. **Correction:** the 45-before / 35-after counts originally recorded here were wrong — the pre-reboot figure double-counted `dumpsys` *Removal history* entries, and a live app process was present at the moment of the post-boot count, so boot-receiver restoration was not isolated from an app-driven reschedule. Re-measured with the app process confirmed dead in `../daily-reminders-timezone-hardening/verification.md`: **28 before / 28 after, with byte-identical `origWhen` values.** The reboot also reset the emulator's `persist.sys.timezone` to the AVD's `Asia/Kolkata`, and the next app start re-created the 17:00 reminder at `17:00 Asia/Kolkata — next fire 2026-12-09 17:00:00.000+0530` and recorded `reminder_scheduled_zone=Asia/Kolkata`: the same wall clock, the new zone. `android-reboot-and-zone-correction.log`. |
| Manifest entries per the plugin README | `AndroidManifest.xml` + `dumpsys package` | **Pass, nothing to add.** `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM`, `USE_EXACT_ALARM` declared; `ScheduledNotificationBootReceiver` handles `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED` and both `QUICKBOOT_POWERON` actions; `ScheduledNotificationReceiver` declared — the `flutter_local_notifications` 17.2.4 README set. No diff on this branch. |
| **(iteration 3)** iOS builds and runs with the new native plugin | `flutter build ios --simulator --debug`, then `flutter run -d 9F83A07B…` and a `simctl` cold start | **Pass.** `pod install` succeeded (7.2 s) and `ios/Podfile.lock` now carries `flutter_timezone (0.0.1)` with its checksum (committed). `Xcode build done. 88.4s` → `✓ Built build/ios/iphonesimulator/Runner.app`. A `simctl launch` cold start (pid 13968) logs `🌍 Device timezone resolved: Asia/Kolkata` and `✅ Rescheduled 2 stored reminder(s) from storage`. |
| **(iteration 3)** No iOS permission prompt at cold start | two cold starts on the iPhone 17 Pro simulator + `log stream` on the Runner process | **Pass.** No system notification dialog on either launch (`ios-01-…png`, `ios-02-…png`) and no authorization request in the OS log — the only `UserNotifications` traffic is *getting* settings and setting the badge. A OneSignal in-app message ("Don't miss the next quest!", with its own Enable / Maybe-later buttons) covers the first screen on a fresh install; it is served from the OneSignal dashboard, is unrelated to this change, and is not the system prompt. |
| Server instant must not overwrite a good local wall clock | iteration-2 device bug, fixed, re-verified | **Pass.** `ReminderStorageService._mergedTime` keeps the stored `HH:mm` whenever the server answers with an instant; a real `HH:mm` is still taken as the newer edit. 6 tests built one hour off the stored value, so they hold at any host offset. Both payload shapes were seen again in this run: `GET /api/reminders` returns `"reminderTime":"1970-01-01T00:30:00.000Z"`, while the create reply echoes `"reminderTime":"17:00"` — recorded in `server-contract.md`. |
| **(iteration 3)** The displayed time cannot disagree with the fire time | new `test/core/services/reminder_wall_clock_zone_test.dart` (4 tests) | **Pass.** `toWallClock` now reads an instant through `tz.local` (the zone the alarms are computed in) instead of `DateTime.toLocal()` (the host OS zone). `2026-06-15T00:30:00Z` reads `06:00` in Kolkata, `10:30` in Sydney, `01:30` in London and `00:30` under the `tz.UTC` last-resort fallback — the case where the two used to diverge. Falls back to the host zone when the tz database has not been initialized yet. |
| Client never schedules from the server's instant | code path + device | **Pass.** Scheduling reads `ReminderStorageService` only; `syncFromServer` merges first and then re-applies. `git diff HEAD -- lib/core/services/api_service.dart` is empty — the backend and its client were not changed. |
| Migration: one-time reschedule on upgrade | unit test + device | **Pass.** An old build never wrote `reminder_scheduled_zone`, so the first launch of this build re-creates every alarm under the resolved zone (the cold-start pass does this unconditionally) and records it. The reconcile test covers the unrecorded-zone case explicitly. |
| **(iteration 3)** The startup reconcile is no longer a structural no-op | `lib/main.dart` | **Fixed.** `rescheduleAllFromStorage()` records the current zone, so the `reconcileTimezone()` call that followed it could never act; it is removed. Cold-start correctness comes from the unconditional reschedule (verified above), and `reconcileTimezone()` now has exactly one caller: `didChangeAppLifecycleState` on resume. |
| Deferred post-`runApp` startup preserved | `lib/main.dart` + device logs | **Pass.** The reschedule stays inside the existing post-`runApp` `Future.microtask`'s `_safe('ReminderSchedules (deferred)')` block; nothing moved onto the pre-`runApp` path. |
| No new user-facing strings | `git diff HEAD -- assets/translations/` | **Pass, empty diff.** Zone reconciliation is silent, so `en.json`/`te.json` are untouched. |
| **(iteration 3)** Leftover test data cleaned | Reminders screen on emulator-5554 | **Pass.** `KiroVerify1130`, `KiroVerify0126`, `TzKolkata0726`, `TzFix0900` and `SydneyFire1700` deleted through the UI; only the two presets and the account's two own rows remain (`android-09-cleanup-test-reminders-removed.png`). |
| `flutter analyze` introduces no new error | full run | **Pass, at baseline.** `381 issues found.` with exactly one `error`: the pre-existing `isAudioCached` undefined at `lib/test_audio_infrastructure.dart:103`, a file this branch never touches. |
| `flutter test` regresses nothing | full run | **Pass.** `+1252 ~1 -2`. Iteration 2 recorded `+1239 ~1 -2`; this iteration adds 13 tests (7 reconcile + 4 wall-clock-zone + 2 DST edge) and the same 2 pre-existing failures remain, each re-confirmed on its own: `test/audit/protected_asset_preservation_test.dart` (`+0 -1`) and `test/widget_test.dart` (`+0 -1`). Neither was touched. |

## Exact commands run (iteration 3)

```
flutter pub get                                  # Got dependencies! (sdk >=3.4.0)
flutter analyze                                  # 381 issues found. (1 error, pre-existing)
flutter test                                     # +1252 ~1 -2  (2 failures pre-existing)
flutter test test/audit/protected_asset_preservation_test.dart   # +0 -1 (pre-existing)
flutter test test/widget_test.dart                               # +0 -1 (pre-existing)
TZ=UTC               flutter test <the 4 reminder-time files>    # +46 All tests passed
TZ=America/New_York  flutter test <the 4 reminder-time files>    # +46 All tests passed
TZ=Australia/Sydney  flutter test <the 4 reminder-time files>    # +46 All tests passed
TZ=Asia/Kolkata      flutter test <the 4 reminder-time files>    # +46 All tests passed
  # the 4 files: test/core/services/reminder_timezone_test.dart
  #              test/core/repositories/reminder_timezone_reconcile_test.dart
  #              test/core/services/reminder_wall_clock_zone_test.dart
  #              test/core/services/reminder_wall_clock_time_test.dart
flutter build ios --simulator --debug            # pod install 7.2s; Xcode build done 88.4s; EXIT=0

flutter run -d emulator-5554 --debug             # pid 6670, Asia/Kolkata cold start
adb -s emulator-5554 shell service call alarm 3 s16 Australia/Sydney   # the only way that took effect
adb -s emulator-5554 shell input keyevent KEYCODE_HOME
adb -s emulator-5554 shell monkey -p com.spiritual.app -c android.intent.category.LAUNCHER 1
adb -s emulator-5554 shell dumpsys notification --noredact | grep -B30 'SydneyFire1700'
adb -s emulator-5554 shell dumpsys alarm | grep -c ScheduledNotificationReceiver   # 45 → reboot → 35
adb -s emulator-5554 reboot
adb -s emulator-5554 shell run-as com.spiritual.app \
      cat /data/data/com.spiritual.app/shared_prefs/FlutterSharedPreferences.xml
xcrun simctl terminate booted com.spiritual.app && xcrun simctl launch booted com.spiritual.app
xcrun simctl spawn booted log stream --predicate 'processImagePath CONTAINS "Runner"'
```

The emulator was left on `Asia/Kolkata` (the reboot reset it there) with the test reminders deleted.

## Evidence files

- `android-resume-zone-change.log` — **the resume path**: one pid, Kolkata cold start → zone flipped →
  `Timezone changed` → `Cancelled all reminders` → every reminder re-created at `+1100`.
- `android-sydney-notification-fired.log` — the 17:00 Sydney reminder and the record the OS posted at
  `17:00:00.088 +11:00`.
- `android-reboot-and-zone-correction.log` — alarm counts across `adb reboot` with the app never
  opened, and the next start re-creating 17:00 in the reverted zone.
- `ios-coldstart-zone.log` — iOS cold start: resolved zone, no authorization request.
- `android-06-list-sydney-after-resume-zone-change.png`, `android-08-list-kolkata-after-reboot-same-wallclocks.png`
  — the same wall clocks in both zones.
- `android-07-sydney-1701-after-notification.png` — the app a minute after the Sydney fire.
- `android-09-cleanup-test-reminders-removed.png` — leftovers deleted.
- `ios-01-cold-start-onesignal-inapp-no-system-prompt.png`, `ios-02-cold-start-relaunch-no-system-prompt.png`
  — two iOS cold starts, no system permission dialog.
- Iteration 2: `android-zone-kolkata.log`, `android-zone-sydney.log`, `android-01…05*.png`
  (including `android-03-BUG-…` — the instant-overwrite bug this work found).
- `server-contract.md` — current vs proposed payload shapes.

## What an old-build user sees on upgrade

Nothing to do and nothing lost. The first launch of this build re-creates every pending alarm from
on-device storage under the zone the device is actually in, and records that zone. An IST user is
unaffected (same zone, same times). A non-IST user's reminders move from the hardcoded
`Asia/Kolkata` instant to their own wall clock — a London user whose 06:00 reminder had been firing
at 01:30 now gets it at 06:00 — without opening the Reminders screen. Stored reminder times are not
rewritten by the upgrade, only the alarms. From then on, crossing a zone is handled on the next app
resume (cancel + reschedule), and a reboot is handled by the plugin's boot receiver plus the next
start's reschedule.

Users who synced a reminder to the server while abroad on an older build may have a shifted `HH:mm`
persisted locally (see `android-03-BUG-…png`): that value is now stable, but it is not
retro-corrected, because the client cannot tell which zone the server's instant was created in until
the backend sends `iana_timezone`.

## NOT VERIFIED

- **iOS beyond cold start.** The resolved zone and the absence of a system permission prompt are
  verified; the Reminders *UI* on iOS is not. The simulator app is a fresh install with no account,
  `simctl` has no tap command, and the AppleScript click into the Simulator window did not register
  (no accessibility grant), so the OneSignal in-app message could not be dismissed. No production
  account was created and no `integration_test` was added, per the brief. A device zone change on
  iOS, and an iOS notification actually firing, are therefore unobserved.
- **An on-device DST transition.** DST is covered only by unit tests against the tz database; no
  emulator or simulator clock was moved across a transition, and the *repeat* after the first fire
  is recomputed by the plugin's native code, which was never observed across a transition.
- **A server row this device has never seen is still read as an instant.** Deliberately unchanged:
  such a row has no local `HH:mm` to defend, so its UTC instant is read in the current zone, and
  that derived value is then persisted and defended like any other. Any alternative (refusing to
  show the row, or re-deriving it on every sync) changes what the user sees, and the real fix is the
  additive `iana_timezone` field in `server-contract.md` — the backend was out of scope. Covered by
  a test that names the behaviour (`'a row the device has never seen still has to use the instant'`).
- **The deferred startup pass can lag behind the audio warm-up.** On one post-reboot launch the
  `AudioProvider` initialization that `main.dart` awaits before the reminder block was still
  retrying failed downloads minutes later, so the reschedule had not run yet (the recorded zone was
  still the old one). The already-registered OS alarms keep firing meanwhile, and the next resume
  reconciles, so no reminder is lost — but the ordering is pre-existing (iteration 2, approved) and
  was not changed here.
- **Residual data on the throwaway account.** The two rows the account itself owns
  (`Morning Meditation Reminder`, `Evening Meditation`) still read `10:30`, the value the pre-fix
  instant-overwrite bug persisted; they were left alone rather than edited. The account itself
  cannot be deleted from the client, and the emulator's `is_profile_complete` pref is still the
  `true` that iteration 2 wrote to reach the Reminders screen (emulator-local only; no production
  profile was created or submitted).
- **Logcat alone is not a reliable channel for these lines.** With no `flutter run` attached, the
  app's `debugPrint` output stopped appearing in `logcat` partway through a launch, so every Android
  log quoted above comes from an attached `flutter run` session instead.
