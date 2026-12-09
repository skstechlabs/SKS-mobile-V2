# Local-first Daily Reminders — iteration 2 review

All four blocking findings from the previous pass are fixed. Startup notification work moved into the post-`runApp` microtask (`main.dart:105-119`), still wrapped in `_safe`, so it can neither block launch nor crash it; `DarwinInitializationSettings` now requests nothing (`reminder_notification_service.dart:51-58`), which the iOS cold-start screenshot confirms. A successful merge now reconciles the OS alarms (`reminder_repository.dart:166-179`: cancel the ids `replaceServerRows` dropped, re-apply the rest). Deletes leave tombstones (`reminder_storage_service.dart:276-286`, `300-324`) that are retried before the merge and block resurrection of a locally deleted row, and `pendingSync` rows are re-pushed as updates when they already carry a `serverId` (`reminder_repository.dart:410-438`). Seven new unit tests cover exactly those paths.

**Watch for:** nothing blocking. The residual items are a product decision and one piece of dead string/helper plumbing.

**Verdict**: APPROVED

## High-level view

Error mapping (b) now works as a sentinel rather than as display text: `apiErrorMessageKey` classifies `error_code` into `SyncStatus` (`reminder_repository.dart:451`), and the screen renders a neutral dismissible notice — "reminders are saved on this device, cloud sync unavailable" — with a `/login` button (`reminders_screen.dart:316-355`; the route exists, `router.dart:126`). No backend string can reach the UI; failure paths fall back to `tr('error_unknown')`. The consequence is that `session_expired_login_again` is shipped in both locales but never rendered, and `apiErrorMessage(BuildContext, …)` has zero production callers. A genuinely expired session therefore shows a mild cloud-sync notice rather than "log in again"; the Login shortcut is the actionable part.

The `AppDelegate.swift` edit (d) is three lines plus a comment, before `GeneratedPluginRegistrant`, and no other native file is touched. The unconditional `self as UNUserNotificationCenterDelegate` cast is safe here: `FlutterAppDelegate` adopts `FlutterAppLifeCycleProvider`, which inherits that protocol, and `FlutterPluginAppLifeCycleDelegate` forwards the callbacks on to registered plugins, so the delegate assignment does not starve the plugin.

Screen, form and home rewiring (e) read local storage, keyed on `presetKey` instead of localized titles. The refresh-token change is inert for phone logins: `expiresIn: 0` keeps `isTokenExpired()` false, and an empty refresh token makes `_getStoredJwt` return the stored token instead of clearing it (`api_service.dart:317-330`), so there is no new logout path — that closes the smoke-test doubt from the last pass.

The verification record states plainly that the iOS Daily Reminders list, create/delete, and notification delivery were never observed, and shows both failing tests are byte-identical to `main`. No overclaiming.

<details>
<summary>Issues (5)</summary>

1. **Local-first is a PRODUCT DECISION, not a defect** (non-blocking) — reminders become device-scoped until the backend accepts the session JWT; nothing existing is lost (the merge keeps server rows), but confirm with the user. Note the iteration-2 Android account *did* sync (`✅ Merged 5 server reminders`), so cloud sync is not dead for every account.
2. **Dead session string and helper** (confirmed, non-blocking) — `session_expired_login_again` ships in `en.json:612`/`te.json` but is only string-compared at `reminder_repository.dart:452`, and `apiErrorMessage` has no production caller. Render it or drop both.
3. **iOS UI still unverified** (confirmed, non-blocking) — blocked on an OTP login the agent must not perform; needs one manual pass on a logged-in device for list, toggle, create, delete and notification delivery.
4. **Tombstone retries repeat indefinitely** (likely, non-blocking) — while the server keeps rejecting `DELETE`, every sync re-issues one request per tombstone with no cap or ageing (`reminder_repository.dart:418-421`).
5. **Carried-over minor items, declined with rationale** (non-blocking) — `home_page.dart` `_presetReminders` still has no UI consumer; the device-only notice dismissal is per-visit; `tz.local` stays hardcoded to `Asia/Kolkata` with no DST/timezone reschedule; throwaway production account `SKS01A000013` still needs deleting.

</details>

<details>
<summary>Details</summary>

### Sync rescheduling cost

Every successful sync re-applies `zonedSchedule` for all rows (`reminder_repository.dart:177-179`), so each screen open and pull-to-refresh rewrites up to seven alarms per reminder. Same-id replacement keeps it correct, but it is redundant work on every visit.

### File map

Modified this iteration: `main.dart` (reschedule deferred post-`runApp`), `reminder_notification_service.dart` (Darwin requests nothing), `reminder_repository.dart` (schedule reconcile after merge, pending-change retry, tombstone push), `reminder_storage_service.dart` (tombstones, `keepLocalIds`), `reminders_screen.dart` / `reminder_form_screen.dart` (`tr('error_unknown')` instead of empty-map mapping), `en.json`/`te.json` (dead key removed), plus 7 tests.

Full diff: `git -C .worktrees/daily-reminders-token-fix diff main...HEAD`

</details>
