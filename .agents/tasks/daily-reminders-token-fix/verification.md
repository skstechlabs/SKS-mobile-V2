# Daily Reminders "Invalid token format" — verification record

Branch `fix/daily-reminders-invalid-token` @ `10ec818` (3 commits on top of `main` @ `a32fb00`).
Worktree: `.worktrees/daily-reminders-token-fix`. No code changes were needed during this verification pass.

| # | Criterion | Verified how | Result |
|---|---|---|---|
| 1 | `flutter analyze` reports no errors | Ran in worktree; counted by severity | **Pass (with pre-existing error)** — 382 issues: 1 error, 25 warnings, 356 infos. The single error is `lib/test_audio_infrastructure.dart:103` (`isAudioCached` undefined). Pre-existing: that file and `EnhancedAudioPlayerService` are untouched by the 3 commits and the method is absent on `main` too. Zero errors in any reminders file. |
| 2 | `flutter test` full suite passes | Full run, then the 2 failures re-run in isolation | **Pass for this change** — 1202 passed, 1 skipped, 2 failed. Both failures are pre-existing/environmental, not regressions (see below). All 72 reminders-related tests pass. |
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
  - **Risk not verified, worth a look:** `ios/Runner/AppDelegate.swift:13` runs `UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate` *after* `GeneratedPluginRegistrant.register(with: self)`. Two concerns: the `as?` cast fails silently to `nil` if the class does not conform, and assigning after plugin registration replaces whatever delegate `flutter_local_notifications` installed. Neither foreground presentation nor notification taps were exercised on iOS, so the net effect is unknown.
- **Logged-in path on the server-backed flow: NOT VERIFIED as a clean pass.** No test credentials were available, so the app could not be deliberately logged in. The reported symptom ("getting the error even when logged in") was reproduced only in the sense that the API keeps rejecting the token; the local-first path correctly hides it.
- **Actual notification delivery at the scheduled minute was not observed** on either platform (only the scheduling calls were confirmed in logs).

## Separate pre-existing defect found (NOT fixed, NOT caused by these commits)

Reminder times shift by the device's UTC offset after a server round-trip. The client stores/sends wall-clock `"HH:mm"`, the server returns a full ISO instant, and all three readers take the **UTC** fields of that instant as the wall-clock time:
`reminders_screen.dart:257`, `reminder_form_screen.dart:91`, `reminder_notification_service.dart:169` (all `DateTime.parse(...).toUtc()`).

Observed: a reminder created from the form at `06:00` came back from the server as `1970-01-01T00:30:00.000Z` and is now displayed and scheduled as `12:30 AM` (-5:30, the IST offset). The two presets were likewise rewritten from `06:00`/`19:00` to `00:30Z`/`13:30Z`.

All three `.toUtc()` call sites are **identical on `main`**, so this is pre-existing and not a regression from these commits. What the commits change is that the server-derived value is now also persisted locally and used to schedule OS alarms. Fixing it (`.toLocal()` instead of `.toUtc()`) would move every displayed and fired reminder time, and the right convention depends on the backend's time contract — a product decision, so it was escalated rather than changed here.
