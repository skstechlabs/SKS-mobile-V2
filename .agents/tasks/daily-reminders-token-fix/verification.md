# Daily Reminders — verification record (iteration 2)

Branch `fix/daily-reminders-invalid-token`, worktree `.worktrees/daily-reminders-token-fix`.
Iteration 1's record is in git history; this file covers the state after the
review fixes (`review.json` / `review.md`).

| Criterion | Verified how | Result |
| --- | --- | --- |
| `flutter analyze` reports no new errors | Full run in the worktree | **Pass with one pre-existing error.** 381 issues; the only `error` is `isAudioCached` undefined in `lib/test_audio_infrastructure.dart:103`, a file this branch never touches (`git diff main...HEAD -- lib/test_audio_infrastructure.dart` is empty). Remaining items are pre-existing warnings/infos; no reminder file reports any. |
| `flutter test` full suite | Full run | **1215 pass, 1 skip, 2 fail — both pre-existing.** `test/audit/protected_asset_preservation_test.dart` cannot load a gitignored `docs/modernization/...` file; `test/widget_test.dart` is the stock counter template test. Both files are byte-identical to `main` (empty `git diff main...HEAD`). Iteration 1 had 1209 passing; the 6 new tests cover the tombstone/retry and merge-reconcile fixes. |
| Translation key parity | `python3` + `json` with `utf-8-sig` (the repo's `verify_translations.js` fails at baseline on a BOM and was left alone) comparing `en.json`/`te.json` at HEAD and at `main` | **Pass.** Branch adds exactly `session_expired_login_again` and `reminders_saved_on_device` to both files. `failed_to_load_reminders` was removed from both (never reachable: no code path returned it). The one key missing from `te.json` (`onb_slide1_subtitle`) is identical on `main`, so it is pre-existing. |
| Android runtime: list renders, no red banner | `flutter run -d emulator-5554` (Pixel API 37), logged-in account | **Verified.** `android-iter2-reminders-list.png`: 2 presets + 3 custom reminders, no error banner, no "Invalid token format". Server sync succeeded this run (`✅ Merged 5 server reminders (5 stored)`), so the merge path the review flagged ran for real. |
| Android runtime: new reminder created | Taps via `adb shell input` | **Verified.** `android-iter2-reminder-created.png`: "KiroVerify0126 · 06:00 AM · Tue" added with the green success SnackBar. |
| Android runtime: persists across app restart | `adb shell am force-stop` then relaunch via launcher intent | **Verified.** `android-iter2-after-restart.png` still lists KiroVerify0126 (and KiroVerify1130 from iteration 1, which also survived a reinstall). |
| Startup reschedule no longer blocks launch (review finding 1) | Device logs from both platforms | **Verified.** The reschedule now runs in the post-`runApp` microtask: Android `✅ Rescheduled 5 stored reminder(s) from storage`, iOS `✅ Rescheduled 2 stored reminder(s) from storage`. |
| iOS cold start raises no notification prompt (review finding 1) | Fresh install (`xcrun simctl uninstall`) + `flutter run` on iPhone 17 Pro, iOS 26.2, authorization undetermined | **Verified.** `ios-iter2-cold-start-no-permission-prompt.png`: language onboarding with no system alert, while the log shows `✅ ReminderNotificationService initialized successfully` and the reschedule completing. |
| iOS: Daily Reminders screen loads local rows, failure is not an error | iOS run with the router temporarily pointed at `/reminders` (scaffolding reverted before commit) | **Partly verified.** Log: `🔄 Loading reminders...`, `✅ Loaded 2 reminders from storage`, `⚠️ Reminder sync skipped (SyncStatus.unauthenticated) — local reminders are unaffected`. No red banner, no backend text. |

## NOT VERIFIED

- **The iOS Daily Reminders list UI was never rendered on screen.** The simulator has no cached session, and `AuthGuard` replaces the screen with the login gate; logging in needs a phone OTP against production, which was not done. The screen's data path ran (see the row above), but the iOS list, toggle, create and delete UI remain visually unverified.
- **iOS reminder creation, deletion and persistence across restart** — same blocker, plus the simulator has no tap driver (no `integration_test` dependency in this project).
- **Notification delivery** on either platform, and the `UNUserNotificationCenter` delegate assignment in `AppDelegate.swift`, were not observed firing.
- **Server-side sync behaviour of the retry/tombstone code** is covered by unit tests only. The Android run exercised a successful merge, but not a server-side delete or a retried `DELETE`/`PUT`.
- **Non-IST behaviour**: `tz.local` is still hardcoded to `Asia/Kolkata` (`reminder_notification_service.dart:41`) and nothing reschedules on a timezone/DST change. Pre-existing, untouched.
- The throwaway production account `SKS01A000013` from iteration 1 still needs deleting.

## Review findings not acted on

- `home_page.dart` `_presetReminders` has no UI consumer. It had none on `main` either (the branch only swapped the API read for a storage read), so removing it would be an unrelated refactor.
- The device-only notice dismissal is still per-visit (`reminders_screen.dart`). Persisting it changes what the user sees and was not requested.
- Local-first reminders remain a product decision for the user. Note that on the Android test account `/api/reminders` answered successfully this run, so cloud sync is not necessarily dead for every account.
