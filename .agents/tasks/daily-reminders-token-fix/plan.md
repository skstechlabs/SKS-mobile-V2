# Daily Reminders — "Invalid token format" — Root Cause & Implementation Plan

Worktree: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/daily-reminders-token-fix`
Branch: `fix/daily-reminders-invalid-token` (base `main` @ a32fb00)
Investigated: 2026-12-07

---

## 1. Root cause — established with evidence

### 1.1 The string comes from the backend, not the app

The prior finding (zero in-repo matches for "invalid token format") is confirmed and explained. The string is the backend's 401 body:

```
$ curl -s https://app.sivakundalini.org/api/reminders
{"success":false,"message":"No authorization token provided","error_code":"NO_TOKEN"}            [401]

$ curl -s -H "Authorization: Bearer <any-unverifiable-token>" https://app.sivakundalini.org/api/reminders
{"success":false,"message":"Invalid token format","error_code":"INVALID_TOKEN"}                  [401]
```

The app then prints that message verbatim:

- `ApiService._handleError` (`lib/core/services/api_service.dart:1288-1296`) returns `{'success': false, 'message': data['message'], 'error_code': data['error_code']}` — the raw server string.
- `RemindersScreen._loadReminders` (`lib/features/reminders/reminders_screen.dart:112-126`) renders it in the red `SnackBar`: `Text(response['message'] ?? 'Failed to load reminders')`.

**The red banner the user sees is that `SnackBar`.** The same raw-passthrough exists in `_toggleReminder` (line ~242), `_deleteReminder` (line ~320), `ReminderFormScreen._loadReminder` (line ~95) and `_saveReminder` (line ~190).

### 1.2 The token is NOT malformed — the reminders service wants a different credential type

This is the decisive experiment. `POST /api/auth/login/phone` was called to mint a **real, fresh** session token, then the *same* token was sent to two endpoints:

| Endpoint | Header sent | Result |
|---|---|---|
| `GET /api/user/profile` | `Authorization: Bearer eyJhbGciOiJIUzI1NiIs…<3 segments, 236 chars>` | **200** `{"success":true,"user":{…}}` |
| `GET /api/reminders` | `Authorization: Bearer eyJhbGciOiJIUzI1NiIs…<same token, byte-identical>` | **401** `{"success":false,"message":"Invalid token format","error_code":"INVALID_TOKEN"}` |

The session token decodes to a well-formed HS256 JWT:
`header {"alg":"HS256","typ":"JWT"}` · `payload {uid, mobile, email, auth_provider:"phone", role, access_level, device_id, iat}` · signature present. Three segments, no `exp`, no whitespace, no quotes, no double `Bearer`.

**Conclusions this rules out (all of the malformed-token hypotheses):**
- Not a double `Bearer` prefix, not quotes/newlines, not a wrong storage key, not an un-awaited read. The app builds *one* header shape for every authenticated call — `Options(headers: {'Authorization': 'Bearer $idToken'})` from the single `_getIdToken()` source (api_service.dart lines 401, 593, 748, 782, 822, 852, 875, …). `/api/reminders` (line 745) is constructed identically to `/api/user/profile` (line 650). There is no separate interceptor, no hardcoded header, no second code path.
- Not "user is logged out". The token was valid enough for `/api/user/profile` to return the full user record in the same second.

**What it is:** `/api/reminders` is served by a *different* microservice (per `REMINDER_ERROR_HANDLING_FIX.md`: `sks-notification-service`, MSSQL) whose auth middleware does not accept the app's own session JWT. `docs/REMINDERS_FEATURE.md` states the contract: *"All endpoints require authentication (Firebase token in Authorization header)"*. Phone/OTP users — the app's primary login route — never have a Firebase user at all (`FirebaseAuth.instance.currentUser == null`), so `_getIdToken()` correctly falls through to `_getStoredJwt()` and returns the session JWT, which this service rejects with `INVALID_TOKEN` → *"Invalid token format"*. That message is the service's generic catch-all: it is returned identically for an opaque token, `aaa.bbb.ccc`, a syntactically perfect expired RS256 JWT, and a valid app session JWT.

No client-side credential shuffling can satisfy it. Probed and all rejected: raw token without `Bearer` (`NO_TOKEN`), `?uid=` query param, `x-user-uid` header, `x-auth-token`, `x-session-token` (all `NO_TOKEN`/`INVALID_TOKEN`).

### 1.3 Aggravating server state (makes recovery impossible, not the cause)

| Endpoint | Status |
|---|---|
| `POST /api/auth/login/google` | **503** `{"service":"google-login-service","message":"Google Login Service is currently unavailable"}` |
| `POST /api/auth/refresh` | **503** same service |
| `GET /api/auth/verify` | **503** same service |
| `GET /api/profiles`, `GET /api/user/profile` (non-session token) | **503** `{"message":"Firebase authentication not configured","error_code":"SERVICE_UNAVAILABLE"}` |
| `GET /api/notifications/push-status` | **401** `INVALID_TOKEN` (same middleware as reminders) |
| `POST /api/auth/login/phone`, `POST /api/otp/send` | **200** (phone login works) |

So: Google sign-in is down server-side; `ApiService._refreshJwtToken` can never succeed (its endpoint is 503); and Firebase ID tokens cannot be verified by the main backend either. There is no reachable server configuration in which the current app code can load reminders for a phone-login user.

### 1.4 Client-side defects found alongside it

| # | Defect | Evidence |
|---|---|---|
| A | Raw backend strings rendered to users | §1.1 above; 5 call sites |
| B | Auth failure renders as a *silent empty list* + "No custom reminders yet" + the misleading note "Morning & Evening Meditation reminders are managed on the Home page" — no retry, no re-login path | `reminders_screen.dart:420-470`; the failure branch sets `_isLoading = false` and leaves `_reminders` empty |
| C | **Android: tapping Daily Reminders can eject the user into system Settings.** `initState → _initializeNotifications → requestPermissions()` calls `requestExactAlarmsPermission()` unconditionally on every screen entry. In plugin 17.2.4 (`FlutterLocalNotificationsPlugin.java:1833-1855`) that calls `startActivityForResult(ACTION_REQUEST_SCHEDULE_EXACT_ALARM)` whenever `canScheduleExactAlarms()` is false — leaving the app for a system page, every time | `reminder_notification_service.dart:93-99` |
| D | **iOS notification sound filename is wrong.** Dart asks for `sound: 'sivoham_ringtone.mp3'`; the bundle ships `ios/Runner/sivoham_ringtone.caf` (the only such resource in `ios/Runner.xcodeproj/project.pbxproj`, lines 14/51/155/270). No `.mp3` exists in the iOS bundle | `reminder_notification_service.dart:239` |
| E | **iOS `UNUserNotificationCenter` delegate is never set.** `ios/Runner/AppDelegate.swift` has only `GeneratedPluginRegistrant.register`. flutter_local_notifications 17.2.4 implements the delegate methods (`FlutterLocalNotificationsPlugin.m:1203`) but never installs itself; its README ("🔧 iOS setup → General setup") requires the AppDelegate line. Without it, foreground presentation and tap callbacks do not reach the plugin | `AppDelegate.swift` (12 lines total) |
| F | Preset reminders are unreachable. Morning/Evening Meditation are filtered out of the list (`reminders_screen.dart:95-101`), the empty state says they live on the Home page — but `home_page.dart` has no preset control: `_presetReminders` is written by `_loadPresetReminders()` and **never read** (grep: lines 100, 244-271 only), and `lib/features/reminders/widgets/preset_reminder_card.dart` has **zero usages** anywhere in `lib/` or `test/` | grep |
| G | Preset matching is by hardcoded localized title strings (`'morning meditation'`, `'ఉదయం ధ్యానం'`) — breaks for any other language or a user-renamed reminder | `reminders_screen.dart:95-101`, `home_page.dart:249-266` |
| H | Phone login stores `refreshToken: sessionToken` (the access token reused as its own refresh token) and `expiresIn: 0` → expiry set 100 years out → `isTokenExpired()` always false | `api_service.dart:451-458`, `496-510`, `secure_storage_service.dart:196-212` |

### 1.5 Disclosure from the investigation

Minting the real token required calling `POST /api/auth/login/phone` with `mobile: "0000000000"`, which **created a backend user** `uid=SKS01A000013` / `+0000000000` (`is_new_user: true`). This is a throwaway probe account on production. Flag it to the user for deletion. No other write calls were made (all other probes were GETs).

---

## 2. Design decisions

**D1 — Make Daily Reminders local-first; treat the server as best-effort sync.**
The server contract cannot be satisfied from this repository (§1.2–1.3) and the backend is not in this repo. Daily Reminders is intrinsically a local feature: the alerts are OS-local (`flutter_local_notifications`, scheduled on-device); the server was only remote storage. So on-device storage becomes the source of truth for the list and for scheduling, and every server call becomes fire-and-forget. *Rejected alternative:* send a Firebase ID token instead — phone/OTP users have no Firebase user, and `/api/auth/login/google` is 503, so this fixes nobody and still depends on an unreachable service.

**D2 — Persist with `SharedPreferences`, modeled on `NotificationStorageService`.**
Reminders are not secrets; `shared_preferences` is already a dependency and is already how all app-local state persists (`notification_storage_service.dart`, `localization_service.dart`, `auth_state.dart`). No sqlite dependency exists in `pubspec.yaml` and adding one is out of scope.

**D3 — Keep the exact map shape the widgets already consume** (`{id, title, message, reminderTime, daysOfWeek, isActive}`), adding only `serverId`, `pendingSync`, `presetKey`. This keeps the change to data plumbing instead of a UI rewrite, which is what "no unrelated refactors" requires.

**D4 — Local ids come from a small persisted counter, not epoch millis.**
`ReminderNotificationService` derives Android notification ids as `id * 10 + dayOfWeek`, which must fit a Java `int` (≤ 2 147 483 647). Epoch-millis ids would overflow and scheduling would throw.

**D5 — A `ReminderRepository` owns the local-first logic.**
Follows the existing `lib/core/repositories/audio_repository.dart` convention (repository = data access over client + cache). `ApiService` keeps its current method signatures; `ReminderStorageService` stays pure persistence.

**D6 — Never render `response['message']`. Map `error_code` → an existing translation key.**
A new `lib/core/utils/api_error_message.dart` maps `NO_TOKEN`/`INVALID_TOKEN`/`TOKEN_INVALID`/`SERVICE_UNAVAILABLE` → `session_expired_login_again` (new key), network/timeout codes → `network_error_check_connection` (exists), `SERVER_ERROR`/`SSL_ERROR` → `error_server` (exists), everything else → `error_unknown` (exists). Lives in `lib/core/utils/` next to `permission_checker.dart`/`network_diagnostic.dart`.

**D7 — Identify presets by a stored `presetKey`, not by localized title text** (fixes defect G) and surface them through the already-written, currently-unused `PresetReminderCard` at the top of the Reminders screen. This makes presets reachable without touching `home_page.dart`'s layout and without writing a new widget. The misleading "managed on the Home page" note is removed because it will no longer be true.

**D8 — Harden the auth header anyway.** It is not the root cause, but the brief requires it and it is cheap: trim, reject empty/whitespace-only, strip a stray leading `Bearer `, strip wrapping quotes and newlines. Extracted as a pure, `@visibleForTesting` function so the header shape is provable in a unit test with no network — this is the in-code evidence requested for "the header is now built correctly".

**D9 — Gate the Android exact-alarm request behind `canScheduleExactNotifications()` and a one-shot flag** (fixes C). Plugin 17.2.4 exposes `canScheduleExactNotifications()` (`platform_flutter_local_notifications.dart:558`). Never navigate the user to Settings from a screen's `initState`.

**D10 — iOS native edits are two lines total and must be reported.** `ios/Runner/AppDelegate.swift` and `ios/Runner/Info.plist` have unrelated uncommitted edits on `main` (ringtone/wallpaper work) that are **not** in this worktree. Only `AppDelegate.swift` is touched (3 added lines), placed in `didFinishLaunchingWithOptions` *before* `super`; `Info.plist` and `project.pbxproj` need no change (the `.caf` is already a bundled resource and `UIBackgroundModes` already includes `remote-notification`). Because OneSignal initializes later from Dart and installs its own `UNUserNotificationCenter` delegate, this addition cannot regress OneSignal push — it can only be overridden by it. Note that risk in the commit message.

---

## 3. Implementation plan

- [ ] 1. Add the API-error-to-message mapping utility.
      Create `apiErrorMessageKey(Map<String, dynamic> response) -> String` returning a translation key per D6, plus `apiErrorMessage(BuildContext, Map)` that resolves it via `context.tr(...)`. Pure function, no Flutter dependency in the key-mapping half so it is unit-testable.
      Files: `lib/core/utils/api_error_message.dart`
      Verify: `cd <worktree> && flutter test test/core/utils/api_error_message_test.dart` — new tests pass (added in item 3).

- [ ] 2. Add the three new translation keys to BOTH locales.
      Add `session_expired_login_again`, `failed_to_load_reminders`, `reminders_saved_on_device` to `en.json` and `te.json`. Both files are UTF-8 **with BOM** — preserve the BOM and the existing key order/indentation. All other strings the reminder screens need already exist in both files (`reminders`, `add_reminder`, `edit_reminder`, `no_reminders_yet`, `tap_to_create_reminder`, `create_reminder`, `update_reminder`, `reminder_created`, `reminder_updated`, `reminder_deleted`, `reminder_enabled`, `reminder_disabled`, `delete_reminder`, `delete_reminder_confirmation`, `failed_to_save_reminder`, `failed_to_load_reminder`, `network_error_check_connection`, `error_server`, `error_unknown`, `retry`, `login`).
      Files: `assets/translations/en.json`, `assets/translations/te.json`
      Verify: `cd <worktree> && node verify_translations.js` — reports no keys missing from Telugu beyond the single pre-existing `onb_slide1_subtitle`.

- [ ] 3. Harden auth-header construction in `ApiService` and add its tests.
      Add `@visibleForTesting static String? sanitizeBearerToken(String? raw)` (trim; return null for null/empty/whitespace-only; strip one leading case-insensitive `Bearer ` prefix; strip wrapping `"`; strip CR/LF) and `@visibleForTesting static Map<String,String>? authHeaders(String? raw)` returning `{'Authorization': 'Bearer <clean>'}` or null. Route every `Options(headers: {'Authorization': 'Bearer $idToken'})` site through `authHeaders(...)`. Also fix defect H: in `loginWithPhone`/`loginWithPhoneMobile`, only persist a refresh token when the response actually carries a distinct `refreshToken`; otherwise persist an empty refresh token so `_getStoredJwt()` does not try to refresh with the access token.
      Files: `lib/core/services/api_service.dart`, new `test/core/services/api_auth_header_test.dart`, new `test/core/utils/api_error_message_test.dart`
      Verify: `cd <worktree> && flutter test test/core/services/api_auth_header_test.dart test/core/utils/api_error_message_test.dart` — tests pass, including cases `'Bearer abc'`→`Bearer abc` (no double prefix), `'  abc\n'`→`Bearer abc`, `'"abc"'`→`Bearer abc`, `''`/`'   '`/`null`→`null`, and `INVALID_TOKEN`→`session_expired_login_again`.

- [ ] 4. Create `ReminderStorageService` (SharedPreferences persistence).
      One class with: `initialize()`, `reminders` (unmodifiable list), `add(...)`, `update(id, ...)`, `remove(id)`, `setActive(id, bool)`, `replaceServerRows(List)`, `seedPresetsIfAbsent()`, and a persisted monotonic id counter per D4. Storage key `stored_reminders`, counter key `reminder_id_counter`. Row shape per D3 with `presetKey` ∈ {`morning_meditation`, `evening_meditation`, null}. `seedPresetsIfAbsent()` creates the two presets inactive at `06:00`/`19:00` if no row carries that `presetKey`. Follow `lib/core/services/notification_storage_service.dart` exactly for singleton/`_storageKey`/`_load`/`_save`/`debugPrint` style.
      Files: `lib/core/services/reminder_storage_service.dart`, new `test/core/services/reminder_storage_service_test.dart`
      Verify: `cd <worktree> && flutter test test/core/services/reminder_storage_service_test.dart` — tests (using `SharedPreferences.setMockInitialValues({})`, as in `test/core/services/asset_sync_service_test.dart`) pass: add assigns increasing small ids; ids stay ≤ 7 digits so `id*10+6` fits int32; round-trip survives a re-`initialize()`; `seedPresetsIfAbsent()` is idempotent; `remove` then `add` does not reuse an id.

- [ ] 5. Create `ReminderRepository` (local-first reads/writes + best-effort server sync).
      Depends on items 1 and 4. Methods `load()`, `create(...)`, `edit(...)`, `delete(id)`, `toggle(id)`, each: mutate `ReminderStorageService` first, schedule/cancel via `ReminderNotificationService`, then fire-and-forget the matching `ApiService` call. Expose `SyncStatus { ok, unauthenticated, offline, serverError }` derived from `apiErrorMessageKey`/`error_code` so the UI can show a localized notice, never a server string. `load()` returns local rows immediately, then on a successful `getReminders()` calls `replaceServerRows` (match on `serverId`; keep rows whose `serverId` is null; push those up and record returned ids). Any failure logs via `debugPrint` and leaves local data untouched.
      Files: `lib/core/repositories/reminder_repository.dart`, new `test/core/repositories/reminder_repository_test.dart`
      Verify: `cd <worktree> && flutter test test/core/repositories/reminder_repository_test.dart` — tests pass: a reminder created while the server returns `{'success': false, 'error_code': 'INVALID_TOKEN'}` is still present in local storage and is reported as `SyncStatus.unauthenticated` with key `session_expired_login_again` (never the literal `Invalid token format`).

- [ ] 6. Rewire `RemindersScreen` onto the repository, with real empty/error states and preset cards.
      Depends on item 5. Replace `_apiService` with `ReminderRepository`; render the local list immediately (no indefinite spinner). Replace all three raw-message `SnackBar`s with `apiErrorMessage(context, response)`. Add a top "preset reminders" section built from the existing `PresetReminderCard` for the two `presetKey` rows (fixes F), filter the list by `presetKey != null` instead of by localized title text (fixes G), and delete the now-false "managed on the Home page" note. When sync status is `unauthenticated`, show a dismissible localized notice (`reminders_saved_on_device`) with a `login` action routing to the existing login gate — not a red error, because the feature still works. Localize the screen's hardcoded strings using the keys from item 2.
      Files: `lib/features/reminders/reminders_screen.dart`
      Verify: `cd <worktree> && flutter test test/features/reminders` — the 11 existing tests still pass (`reminderStatusIcon`, `reminderRowTextColor` and the SnackBar-live-region tests must keep their current public behavior) plus the new tests from item 8.

- [ ] 7. Rewire `ReminderFormScreen` and the Home-page preset state onto the repository.
      Depends on item 5. In the form: load the reminder for editing from local storage (instant, cannot 401), save through the repository, and replace both raw-message `SnackBar`s with `apiErrorMessage`. Localize via the existing keys. In `home_page.dart`: `_loadPresetReminders()` reads `ReminderStorageService` instead of `getReminders()`, keyed on `presetKey` instead of title strings — a ~15-line change inside one method, no layout change.
      Files: `lib/features/reminders/reminder_form_screen.dart`, `lib/features/home/home_page.dart`
      Verify: `cd <worktree> && flutter test test/features/reminders test/features/home` — all pass, including the existing `ReminderFormScreen` responsive-overflow and keyboard-inset tests.

- [ ] 8. Add the regression tests that would have caught this bug.
      New widget test: pump `RemindersScreen` with a repository whose server call returns `{'success': false, 'message': 'Invalid token format', 'error_code': 'INVALID_TOKEN'}` and assert (a) the text `Invalid token format` is **absent** from the tree, (b) the localized session message is present, (c) a locally-stored reminder is still listed. Plus the header/mapping unit tests from item 3.
      Files: `test/features/reminders/reminders_screen_auth_failure_test.dart`
      Verify: `cd <worktree> && flutter test test/features/reminders` — new test fails against the pre-item-6 screen and passes after.

- [ ] 9. Fix the three platform notification defects.
      (a) `reminder_notification_service.dart:239`: `sound: 'sivoham_ringtone.mp3'` → `'sivoham_ringtone.caf'` (defect D). (b) Gate the exact-alarm request: in `requestPermissions()`, call `canScheduleExactNotifications()` first and only call `requestExactAlarmsPermission()` if it returns false **and** a `reminder_exact_alarm_prompted` SharedPreferences flag is unset; set the flag after prompting (defect C, per D9). (c) Add `ReminderNotificationService().initialize()` plus a reschedule-from-local-store pass to `main.dart`'s parallel `_safe(...)` block (line ~153, alongside `NotificationStorage`) so reminders survive app upgrades without visiting the screen.
      Files: `lib/core/services/reminder_notification_service.dart`, `lib/main.dart`
      Verify: `cd <worktree> && flutter test test/core/services && flutter analyze lib/core/services lib/main.dart` — tests pass; no new analyzer errors or warnings.

- [ ] 10. Set the iOS `UNUserNotificationCenter` delegate (defect E, per D10).
      Add `import UserNotifications` and, inside `didFinishLaunchingWithOptions` before `return super...`:
      `if #available(iOS 10.0, *) { UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate }`
      Exactly as flutter_local_notifications 17.2.4's README "🔧 iOS setup → General setup" specifies. Three added lines, nothing else in the file. Call this file out explicitly in the commit body because `main` has unrelated uncommitted edits to it.
      Files: `ios/Runner/AppDelegate.swift`
      Verify: `cd <worktree> && flutter build ios --simulator --no-codesign` — build succeeds.

- [ ] 11. Full-suite and analyzer gate.
      Files: none (verification only)
      Verify: `cd <worktree> && flutter analyze` then `flutter test`. Expected: analyzer reports exactly **one** error — the pre-existing `lib/test_audio_infrastructure.dart:103 undefined_method 'isAudioCached'` — and no new warnings in touched files (baseline measured 2026-12-07: 382 issues, 1 error). `flutter test` expected `+1141 ~1 -2` or better, where the only failures are the two pre-existing ones in `test/widget_test.dart` (the stale default Flutter counter smoke test). Any additional failure is a regression.

- [ ] 12. Runtime verification on both platforms.
      Both targets are live right now: Android emulator `emulator-5554` (API 37) and iOS simulator `iPhone 17 Pro` (`9F83A07B-6E8A-4E74-8A99-7F398C3C531F`, booted). Run `flutter run -d emulator-5554` and `flutter run -d 9F83A07B-…`; on each: open Home → Daily Reminders, confirm **no red banner and no "Invalid token format"**; create a reminder for ~2 minutes ahead with today selected; confirm it appears in the list, toggle it off and on, edit it, delete another; toggle a preset card; confirm the OS notification fires with the Sivoham sound. Capture screenshots to `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.agents/tasks/daily-reminders-token-fix/` as `android-reminders-list.png`, `android-reminder-created.png`, `android-notification.png` and the `ios-*` equivalents. On Android also confirm the screen **no longer** jumps to the system "Alarms & reminders" Settings page on entry.
      Files: screenshots only
      Verify: screenshots exist and show a populated list plus a delivered notification.
      **BLOCKED WITHOUT USER INPUT:** `RemindersScreen` is wrapped in `AuthGuard`, so reaching it needs a logged-in session, and login needs a real OTP (`/api/otp/send` works; `/api/otp/verify-code` needs the SMS code) — or a Google sign-in, which is **server-side 503 right now**. Do **not** create another throwaway backend account. Ask the user for a test mobile number they can receive an OTP on, or for them to log the emulator/simulator in once. If they do not provide it, state plainly in the final report that items 12's on-device criteria were **not** verified, and keep item 12 open as "needs runtime verification" rather than claiming success.

---

## 4. What cannot be fixed from this repository

Server-side cloud sync of reminders will keep failing until the backend either accepts the app session JWT on `sks-notification-service` or the Google-login service and Firebase Admin credentials are restored (§1.3). After this plan, that failure is invisible to the user — reminders work fully on-device and sync resumes automatically once the server accepts the token — but the sync itself is **not** fixed here. Report this to the user as a backend action item, together with the throwaway account `SKS01A000013` created during investigation (§1.5).
