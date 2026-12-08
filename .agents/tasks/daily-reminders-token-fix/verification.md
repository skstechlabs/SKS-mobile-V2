# Daily Reminders "Invalid token format" — verification record

Branch `fix/daily-reminders-invalid-token` @ `10ec818` (3 commits on top of `main` @ `a32fb00`).
Worktree: `.worktrees/daily-reminders-token-fix`. No code changes were needed during this verification pass.

| # | Criterion | Verified how | Result |
|---|---|---|---|
| 1 | `flutter analyze` reports no errors | Ran in worktree; counted by severity | **Pass (with pre-existing error)** — 1 error, 25 warnings, 356 infos. The single error is `lib/test_audio_infrastructure.dart:103` (`isAudioCached` undefined). Pre-existing: that file and `EnhancedAudioPlayerService` are untouched by this work and the method is absent on `main` too. Zero errors in any reminders file. |
| 2 | `flutter test` full suite passes | Full run, then the 2 failures re-run in isolation | **Pass for this change** — 1209 passed, 1 skipped, 2 failed (was 1202 before the wall-clock work; +9 new tests, −2 obsolete ISO parse cases). Both failures are pre-existing/environmental, not regressions (see below). |
| 3 | en/te key parity for new keys | Node script: strip BOM, parse both files, flatten to dotted keys, diff both directions | **Pass** — all 3 new keys (`session_expired_login_again`, `failed_to_load_reminders`, `reminders_saved_on_device`) present in `en.json` and `te.json`. en 803 keys / te 802; the single gap is `onb_slide1_subtitle`, already missing from te on `main` (pre-existing, untouched). `verify_translations.js` was not used — it fails at baseline on a BOM issue, as noted in the task. |
| 4 | Runtime: no red banner, list renders, new reminder persists | Android emulator `emulator-5554` (API 37), real UI interaction | **Pass on Android** (details below) |
| 4b | Same on iOS | iOS simulator (iPhone 17 Pro, iOS 26.2) | **PARTIAL — UI NOT VERIFIED** — builds, launches and initializes reminders cleanly; the Daily Reminders screen itself was never reached. See "Unverified" below. |
| 5 | Commit fixes on the branch | `git -C <worktree>` | No code fixes were required; only this record is added |
| 6 | Verification record | This file | Done |

## Criterion 2 — the two test failures

Both fail independently of this change:

- `test/audit/protected_asset_preservation_test.dart` — fails to *load*: it reads `docs/modernization/phase-2-icons/icon-mapping-report.json`, and `docs/` is gitignored (`.gitignore:93`). The file exists in the main working tree but not in this worktree, so the test fails in any fresh clone/worktree. Environmental.
- `test/widget_test.dart` "Counter increments smoke test" — the unmodified Flutter template test, asserting a counter UI (text "0", `Icons.add`) that `SpiritualApp` has never had. Byte-identical to `main`, last touched in the initial commits. It calls `pumpWidget(const SpiritualApp())`, which never runs `_runInitialization()`, so the `main.dart` change in `10ec818` cannot affect it.

## Criterion 4 — what was verified on Android

Navigated Home → Daily Reminders → "Manage" by real taps (app was in Telugu, so the te strings were exercised):

- **No red error banner.** Screen renders cleanly: `android-reminders-list-verified.png`.
- **List renders**: both presets (ఉదయం/సాయంత్రం ధ్యానం) plus the user's custom reminders.
- **The underlying API error still occurs and is now contained.** Logs show the server returning
  `{"success":false,"message":"Invalid token format","error_code":"INVALID_TOKEN"}` while the app logs
  `⚠️ Reminder sync skipped (SyncStatus.unauthenticated) — local reminders are unaffected` and keeps showing local data. This is the fix working as designed.
- **Created a reminder in-app** ("KiroVerify1130", Mon/Wed/Fri): appears immediately, no error: `android-reminder-created-verified.png`.
- **Persists across an app restart**: after `am force-stop` + relaunch, startup logs `✅ Rescheduled 5 stored reminder(s) from storage` and re-scheduled `KiroVerify1130` on days 1, 3, 5. Verified independently by reading `flutter.stored_reminders` out of the app's SharedPreferences (5 rows: 2 presets + 3 custom).
- Startup rescheduling from `lib/main.dart` runs once and does not conflict with the screen: `ReminderStorageService` is a singleton (`reminder_storage_service.dart:18-21`), so the repository instances created in `reminders_screen.dart:72`, `reminder_form_screen.dart:28` and `main.dart:162` share one in-memory source of truth.
- `home_page.dart:240` now reads preset state from that same storage; its refresh pattern (`initState` only, line 129) is unchanged from `main`, so no regression there.

## Unverified / out of scope

- **iOS Daily Reminders UI: NOT VERIFIED.** The app builds and runs on the iPhone 17 Pro simulator with no build errors, and the reminders stack comes up cleanly — logs show `✅ ReminderNotificationService initialized successfully`, `✅ Loaded 2 reminders from storage`, `✅ Rescheduled 2 stored reminder(s) from storage`, no crash, no red banner path hit. But **the Daily Reminders screen was never opened on iOS**: the simulator stops at the login screen ("Skip for now"), and this machine has no way to drive simulator taps (`cliclick` and `idb` are not installed, and the AppleScript/System Events route needs an accessibility permission that was not granted). So on iOS, "no red banner / list renders / new reminder persists" are **unconfirmed**.
  - Static checks that did pass on iOS: `ios/Runner/sivoham_ringtone.caf` is present and **is bundled** into `build/ios/Debug-iphonesimulator/Runner.app`; `reminder_notification_service.dart:273` requests exactly that filename; `AppDelegate.swift` compiles.
  - **`AppDelegate.swift` delegate assignment — fixed, but NOT verified at runtime.** It now sets the `UNUserNotificationCenter` delegate as the first statement of `didFinishLaunchingWithOptions`, before `GeneratedPluginRegistrant.register(with: self)`, and uses the unconditional cast `self as UNUserNotificationCenterDelegate` (the `as?` form could fail silently to `nil`, and assigning after registration displaces the delegate `flutter_local_notifications` installs). `flutter build ios --simulator --debug` succeeds. Notification presentation and taps were **not exercised** — a simulator does not deliver local notifications reliably — so this change stays **unverified** regardless.
- **Logged-in path on the server-backed flow: NOT VERIFIED as a clean pass.** No test credentials were available, so the app could not be deliberately logged in. The reported symptom ("getting the error even when logged in") was reproduced only in the sense that the API keeps rejecting the token; the local-first path correctly hides it.
- **Actual notification delivery at the scheduled minute was not observed** on either platform (only the scheduling calls were confirmed in logs).
- **`integration_test` / `flutter drive` for iOS was NOT attempted.** `integration_test` is not declared in `pubspec.yaml` (only `flutter_local_notifications: ^17.0.0` and `timezone: ^0.9.2` are relevant there), and using it requires adding it to `dev_dependencies` — which the instruction "do not add any new package to `pubspec.yaml`" forbids. So iOS display and persistence remain **unverified**; this is a constraint conflict, not a dead end, and the follow-up can lift it.

## Timezone handoff

For the follow-up workflow. Findings only — none of this was acted on.

- **`tz.local` is set to a hardcoded zone, not the device zone.** `reminder_notification_service.dart:37` calls `tz.initializeTimeZones()`, then `:41` calls `tz.setLocalLocation(tz.getLocation('Asia/Kolkata'))` with the comment "India timezone"; `:44` falls back to `tz.setLocalLocation(tz.UTC)` only if that lookup throws. So the hypothesis is **confirmed in its stronger form**: every user outside IST has reminders scheduled against Asia/Kolkata wall clock, so they fire at the wrong moment by the difference between their zone and +05:30. `pubspec.yaml` has no device-timezone plugin (`flutter_timezone` / `flutter_native_timezone` both absent), so nothing supplies the real zone.
- **Scheduling uses `zonedSchedule` with a daily/weekly repeat.** Two calls, differing only in exactness: `reminder_notification_service.dart:284` (`androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle`, `:290`) and `:300` (`androidScheduleMode: AndroidScheduleMode.inexact`, `:306`) — the exact-alarm gating from `10ec818`. Both pass `matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime` (`:293`, `:309`), i.e. weekly repeat per selected day, not `DateTimeComponents.time`. Alarm time is computed from `tz.TZDateTime.now(tz.local)` / `tz.local` at `:229`–`:231`, so it inherits the hardcoded zone above.
- **Nothing reschedules on timezone or DST change.** No listener for `android.intent.action.TIMEZONE_CHANGED` or `TIME_SET` exists in `android/app/src/main/AndroidManifest.xml`, and no Dart code watches for a zone change. The only re-application is at app startup (`lib/main.dart` → `ReminderRepository.rescheduleAllFromStorage`), which now also covers the migration case.
- **Reboot is covered.** `AndroidManifest.xml:34` declares `RECEIVE_BOOT_COMPLETED`, and `:122` registers `com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver` for `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED` and the two `QUICKBOOT_POWERON` actions; `ScheduledNotificationReceiver` is also declared.
- **Server time contract.** Request (`api_service.dart:795`–`810`, `createReminder`) sends **snake_case**: `reminder_time` as a wall-clock `"HH:MM"` string, plus `days_of_week` (list of ints, 0=Sunday) and `is_active`. The response returns **camelCase** `reminderTime` as a full UTC ISO instant — observed `1970-01-01T00:30:00.000Z` for a submitted `06:00` on a +05:30 device, i.e. the server resolves the submitted wall clock against a zone and hands back an absolute instant. That asymmetry (send wall clock, receive instant) is what the client-side `toWallClock` boundary now absorbs, and is the thing worth renegotiating with the backend for a global audience.

## Wall-clock time fix (applied on decision)

A reminder entered as `06:00` was displayed and scheduled as `12:30 AM`. The client sent wall-clock `"HH:mm"`, the server returned the equivalent true UTC instant (`1970-01-01T00:30:00.000Z`), and all three readers took the **UTC** fields of that instant as the wall clock — a shift of exactly the device's UTC offset. The two presets had likewise been rewritten from `06:00`/`19:00` to `00:30Z`/`13:30Z`. All three `.toUtc()` sites were identical on `main`, so the display bug predates these commits; what the commits added was persisting the wrong value and scheduling OS alarms from it.

A reminder time is a **floating local wall clock** — "06:00" means 06:00 in whatever zone the device is in, so it must survive travel and DST. An absolute instant cannot express that, so the fix removes the instant round-trip rather than re-pointing it:

- `reminder_storage_service.dart` — `toWallClock()` is the single boundary that accepts a server ISO instant and converts it (via `toLocal()`) to `HH:mm`; it also pads/validates plain values and falls back to `06:00`. Applied in `_normalize` and in both branches of `replaceServerRows`.
- The three `.toUtc()` readers are **deleted**, not converted: `reminders_screen._formatTime`, the form's time parse, and the ISO branch of `reminder_notification_service._parseTimeString` (which now rejects an ISO string as a `FormatException` — wrong data type at that layer).

### What a device that already ran the buggy build will experience

The local store is versioned (`stored_reminders_schema_version`, now `2`). On first launch of this build:

1. Every stored row is re-read through `toWallClock`, so a row still holding the server ISO instant is **recovered to the correct wall clock** (`00:30Z` → `06:00`), and the corrected rows are written back once.
2. `migratedLegacyTimes` is set, and `ReminderRepository.rescheduleAllFromStorage` then **cancels every pending OS alarm before re-applying** it, because the alarms still queued were scheduled from the wrong hour. This runs from `lib/main.dart` at startup.
3. Visible effect: preset and synced reminders that read `12:30 AM` / `01:30 PM` go back to `06:00 AM` / `07:00 PM` and fire then. That restores the time the user originally set; it is not a new change of intent.
4. **Not recoverable:** if a user opened the edit form on a corrupted row and saved it, the wrong time was baked in as a plain `HH:mm` and is indistinguishable from a deliberate choice. Those rows keep the time they were last saved with.

### The migration was verified against the real corrupted device data

The emulator still held the rows corrupted by the earlier build, so this was an end-to-end check rather than a synthetic one. On first launch of the fixed build the logs read `✅ Loaded 5 reminders from storage` → `🔄 Migrated 5 reminder(s) to wall-clock times (schema v2)` → `🔄 Cancelled alarms scheduled from legacy reminder times` → `✅ Scheduled reminder 10..16: Morning Meditation ... at 06:00` → `✅ Rescheduled 5 stored reminder(s)`. Re-reading `flutter.stored_reminders` from the device afterwards shows every row recovered and `stored_reminders_schema_version: 2`:

| row | before | after |
|---|---|---|
| Morning Meditation (preset) | `1970-01-01T00:30:00.000Z` | `06:00` |
| Evening Meditation (preset) | `1970-01-01T13:30:00.000Z` | `19:00` |
| Morning Meditation Reminder | `1970-01-01T00:30:00.000Z` | `06:00` |
| Evening Meditation (custom) | `1970-01-01T12:30:00.000Z` | `18:00` |
| KiroVerify1130 | `1970-01-01T00:30:00.000Z` | `06:00` |

`KiroVerify1130` is the reminder created by hand during the previous pass with the form showing `6:00`; it is back to the time that was actually typed, which is the round-trip identity holding on real data.

No *post*-migration screenshot of the Reminders list was captured: once the app was logged in, the emulator session landed on a mandatory 3-step profile-setup gate, and driving blind taps around a form that writes to the user's account was not worth the risk. The log and stored-data evidence above is stronger than a screenshot for this particular claim.

Regression coverage: `test/core/services/reminder_wall_clock_time_test.dart` (9 tests) asserts write-then-read is the identity with no instant in the path, that the scheduler receives the local wall clock, that the server-instant boundary round-trips `06:00` → `06:00`, and the migration/flag behaviour. Run and passing under both `TZ=Asia/Kolkata` (offset +05:30) and `TZ=UTC`, so it cannot pass trivially at offset 0; one test explicitly asserts the conversion does real work whenever the host offset is non-zero.
