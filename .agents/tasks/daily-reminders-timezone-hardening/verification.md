# Daily Reminders — timezone hardening (4 defects)

Branch `fix/daily-reminders-invalid-token`, worktree
`.worktrees/daily-reminders-token-fix`. Semantics throughout: "remind me daily
at 06:00" is 06:00 floating local wall clock in the device's current zone,
stored as `HH:mm` and never as an instant, surviving travel, reboot and DST.

Baselines, both re-confirmed on this branch:

| | baseline | after |
|---|---|---|
| `flutter analyze` | `381 issues found.`, exactly one error (`isAudioCached` undefined, `lib/test_audio_infrastructure.dart:103`) | `381 issues found.`, the same one error — no new issue of any severity |
| `flutter test` | `+1252 ~1 -2` | `+1259 ~1 -2` — 7 new tests, the same two pre-existing failures |

The two failures are `test/widget_test.dart` ("Counter increments smoke test")
and `test/audit/protected_asset_preservation_test.dart` (fails to load). Both
pre-existing, neither touched.

Runtime: Android emulator-5554 (`sdk_gphone16k_arm64`) with a logged-in
account, always through an attached `flutter run -d emulator-5554 --debug`
(plain `logcat` drops `debugPrint`). iOS: iPhone 17 Pro simulator, iOS 26.2.

## Criterion → verified how → result

| # | Criterion | Verified how | Result |
|---|---|---|---|
| 1 | `tz.local` is never observable as UTC during zone initialization on a non-UTC device | New test A in `test/core/services/reminder_zone_init_order_test.dart` records `toWallClock('2026-06-15T00:30:00.000Z')` and `tz.local.name` from inside the device-zone read — the only await in `applySchedulingZone()` | PASS. Reads `06:00`, zone is `Asia/Kolkata`, never `UTC` |
| 2 | The v1→v2 migration cannot persist a UTC reading | New test B, same file: prefs seeded with one ISO-instant row and no `stored_reminders_schema_version`; the zone read parked on a `Completer`; `ReminderStorageService.reloadFromStorage()` driven inside that window; the raw `flutter.stored_reminders` string asserted afterwards | PASS. Persisted value is `06:00`, not `00:30` |
| 3 | Tests 1 and 2 **fail against the pre-fix ordering** | `applySchedulingZone()` body temporarily replaced with `tz.initializeTimeZones(); locationFromName(await readDeviceZoneName());` and the file re-run | **Proven.** Both fail: `Expected: not 'UTC' / Actual: 'UTC'` and `Expected: '06:00' / Actual: '00:30'`. Captured in `defect1-fails-against-old-order.txt`, then restored and re-run green |
| 4 | A failed device-zone read does not cancel alarms | New group `a non-authoritative zone read changes nothing` (4 tests) in `test/core/repositories/reminder_timezone_reconcile_test.dart`, driving the real `ReminderRepository.reconcileTimezone()` with a throwing provider | PASS. `cancelAllCalls == 0`, `scheduled` empty, `reconcileTimezone()` returns false |
| 5 | A failed read does not rewrite `reminder_scheduled_zone` | Same group, assertion on `lastScheduledZone()` | PASS. Stays `Asia/Kolkata` |
| 6 | A failed read does not touch stored `HH:mm` | Same group | PASS. Stays `07:00` |
| 7 | A read slower than the lookup timeout behaves identically | Same group, `lookupTimeout` seam set to 10 ms with a 5 s provider | PASS |
| 8 | A fresh install still gets alarms when the zone can only be guessed, but records nothing | Same group, `reminder_scheduled_zone` removed | PASS. One schedule under the existing `tz.local`, `lastScheduledZone()` stays null, so the next real read re-creates them |
| 9 | The defect-2 tests **fail against the pre-fix fallback** | `changed` reverted to the name-only compare, both repository guards and the `recordCurrentZone` guard removed, file re-run | **Proven.** All 4 fail; the log shows `🌍 Timezone changed Asia/Kolkata → Asia/Calcutta — rescheduling reminders`, `cancelAllCalls` 1 instead of 0, and alarms re-created as `1@07:00/Asia/Calcutta`. Captured in `defect2-fails-against-old-fallback.txt`, then restored and re-run green |
| 10 | Startup never throws on a zone failure | `applySchedulingZone()` catches a `TimeZoneInitException` from `initializeTimeZones()`; `readDeviceZoneName()` and `locationFromName()` are both non-throwing; `reconcileTimezone()` keeps its outer catch. Exercised by the throwing/timing-out providers in tests 4–8 and by the existing `a platform failure is swallowed` test | PASS |
| 11 | Defect 3: can `didChangeAppLifecycleState` deliver `resumed` during cold start? | Measured, not reasoned — see the section below | **No, on neither platform.** No guard added |
| 12 | A resume landing inside the startup reschedule is not destructive | New test `a resume that lands inside the startup reschedule` pins the interleaving: the startup pass is frozen after its first `scheduleReminder`, the resume's `cancelAllReminders()` is asserted to land at event index 1, then both are released | PASS. Both reminders end scheduled as `07:00/Australia/Sydney` and `19:30/Australia/Sydney`, stored times untouched, one recorded zone |
| 13 | Defect 4: the reminder pass no longer waits on the audio warm-up | Four attached Android cold starts with temporary `TMPLC` timestamps around `runApp` and the deferred block | PASS. `runApp`→block start was **5.476 s** and **2.194 s** before, **0.009 s** and **0.014 s** after. Audio's `Fetched 20 audios` now lands *after* the block ends. `android-hardening-coldstart-and-zone-change.log` |
| 14 | Same on iOS | Two further cold starts via `simctl terminate` + `launch` | PASS. 22 ms and 36 ms; reschedule complete ~1.5 s and ~1.4 s after `runApp`. `ios-hardening-coldstart-no-prompt.log` |
| 15 | The reminder block stays after `runApp` and inside `_safe` | `lib/main.dart:100-131`: still inside the post-`runApp` `Future.microtask`, still `await _safe('ReminderSchedules (deferred)', …)`. Audio is started, not awaited, and awaited again before the OneSignal re-link, so nothing else reorders | PASS |
| 16 | No iOS notification permission prompt at cold start | Two cold starts under `simctl spawn booted log stream` filtered on `Runner`, `requestAuthorization` and `UNUserNotificationCenter`, plus a screenshot of each | PASS. Only `Creating a user notification center` and `Getting notification settings` (a read). The sole `requestAuthorization` match in 3004 lines is `log stream`'s own echo of the predicate. Screenshots show the Home page, no dialog |
| 17 | A real zone change still cancels and re-creates every alarm at the user's own wall clock | `adb shell service call alarm 3 s16 Australia/Sydney`, HOME, relaunch, on a live attached session | PASS. `Timezone changed Asia/Kolkata → Australia/Sydney`, `Cancelled all reminders`, all 28 alarms re-created at their own `HH:mm` `+1100`; `dumpsys alarm` shows the Sydney instants and `u0a234:28` |
| 18 | Reverting the zone restores identical wall clocks | `service call alarm 3 s16 Asia/Kolkata`, then a fresh cold start | PASS. Same `10:30` / `22:30` / `23:30`, now `+0530` |
| 19 | Reboot survival | Re-measured from scratch — see the section below | **PASS, and now proven rather than indicative.** 28 pending alarms before, the same 28 instants after, restored with the app's Dart side never executing |
| 20 | The new tests cannot pass trivially on a UTC host | Every assertion names an explicit `tz.Location`; the defect-1 expectations (`06:00`) are neither the UTC reading (`00:30`) nor a host reading. All 8 reminder test files re-run under four zones | PASS. `TZ=UTC`, `TZ=America/New_York`, `TZ=Australia/Sydney`, `TZ=Asia/Kolkata` — `+96: All tests passed!` in each |

## Defect 3 — the lifecycle finding

The question was whether `didChangeAppLifecycleState` can deliver `resumed`
during cold start, because `_reconcilingZone` (`lib/main.dart:305`) guards
`reconcileTimezone()` only against itself. Measured with a temporary
`debugPrint` on the first line of the observer plus start/end markers around
the deferred block, then removed.

**Neither platform delivers any lifecycle state during cold start.**

- Android, two cold starts (pids 9345 and 11167): zero lifecycle lines
  between `runApp` and the end of the reminder block, and none afterwards
  until a real HOME + relaunch 54 s later produced
  `inactive → hidden → paused`, then `hidden → inactive → resumed`.
  `defect3-lifecycle-android.log`.
- iOS, three cold starts (one attached, two via `simctl`): zero lifecycle
  lines. A Cmd+Shift+H plus relaunch produced the same six-state sequence,
  proving the instrumentation was live. `defect3-lifecycle-ios.log`.

The mechanism matches: the observer is registered in
`_SpiritualAppState.initState`, which runs after the engine has already
reported its initial `resumed`, and Flutter does not replay it.

So the startup reschedule and the resume reconcile cannot interleave *at cold
start*, and per the plan no shared-future guard was added. They can still
interleave if the user backgrounds and returns inside the startup pass, which
is a 2.8 s window on the emulator (`runApp` 13:38:27.045 → reschedule
complete 13:38:29.835). Criterion 12 drives exactly that and shows it
converges: `reconcileTimezone()` always completes a full reschedule after its
own `cancelAllReminders()`, and the startup loop only ever adds, so every
interleaving ends with every active reminder scheduled under the new zone and
one recorded zone. That is pinned by a test now, so a future change cannot
quietly make it destructive.

## The reboot row, re-measured

The previous record claimed 45 alarms before a reboot and 35 after, with 10
unexplained and a live app process (pid 3348) at the post-boot count. Both
problems are resolved; `defect-reboot-isolation.log` has the full capture.

**The 10-alarm delta was a counting artifact.** The old capture was
`dumpsys alarm | grep -c ScheduledNotificationReceiver`, over the whole dump.
`dumpsys alarm` names the receiver in two places: the live pending alarms and
a `Removal history` section listing already-cancelled ones. Counted by
section on the same device state: 28 pending, 10 in `Removal history`, naive
whole-dump total 38. `dumpsys` also reports the live figure directly as
`Pending alarms per uid: […, u0a234:28]` (u0a234 = `com.spiritual.app`,
28 = 4 reminders × 7 days). Nothing was ever lost.

**"App confirmed dead before counting" is not achievable, for two reasons
that were themselves measured.** `am force-stop` cancels every alarm the app
owns — after it, `u0a234` disappears from `Pending alarms per uid` entirely,
so the process cannot be dead *and* the alarms present by that route. And the
restoring mechanism is itself an app process: Android starts one to deliver
`BOOT_COMPLETED`, so `pidof` is non-empty by design.

What *can* be isolated is whether the app's own `rescheduleAllFromStorage()`
ran, and it demonstrably did not:

- Pre-reboot (app relaunched, then HOME, **not** force-stopped): 28 pending.
- `adb reboot`. At `sys.boot_completed=1` +35 s: `pidof` empty, 0 pending —
  the boot receiver had not fired yet.
- +55 s and every 20 s to +155 s: 28 pending, pid 3546, stable.
- `logcat`: `Start proc 3546:com.spiritual.app/u0a234 for broadcast
  {com.spiritual.app/com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver}`
  — the process exists only for that broadcast.
- `dumpsys activity activities | grep -c 'com.spiritual.app/.MainActivity'`
  → 0, and `logcat | grep -c 'I/flutter'` → 0. Dart `main()` never ran.
- `diff` of the sorted `origWhen` of all 28 pending alarms, before vs after:
  **byte-identical.**

So the restoration is the plugin's native boot receiver alone, and the row is
proven rather than indicative.

## What changed

- `lib/core/services/reminder_timezone_service.dart` — `readDeviceZoneName()`
  (the await), synchronous non-throwing `locationFromName()`, `resolveZone()`,
  the new `ResolvedZone` value with its `authoritative` flag, `lookupTimeout`
  as a `@visibleForTesting` field, `ZoneReconciliation.changed` now
  `authoritative && recorded != location.name`, and `recordCurrentZone()` a
  logged no-op after a non-authoritative read. `resolveLocation()` kept as a
  wrapper; `recordScheduledZone()` unconditional.
- `lib/core/services/reminder_notification_service.dart` — new
  `applySchedulingZone()` holding the whole ordering fix, and `appliedZone`
  so the repository judges the zone `tz.local` actually points at instead of
  re-reading.
- `lib/core/repositories/reminder_repository.dart` —
  `rescheduleAllFromStorage({resolvedZone})` skips alarms that already match
  the record when the zone is a guess; `reconcileTimezone()` returns early
  before any cancel on a non-authoritative read, and passes its resolved zone
  down so a second failing lookup cannot abandon the pass after `cancelAll`.
- `lib/main.dart` — the audio warm-up is started rather than awaited, and
  awaited before the OneSignal re-link.
- `test/core/services/reminder_zone_init_order_test.dart` — new, 2 tests.
- `test/core/repositories/reminder_timezone_reconcile_test.dart` — 5 new
  tests; `RecordingNotifications` now models live OS state and ordered
  events.

Out of scope and untouched, as instructed: the backend,
`lib/core/services/api_service.dart`, `ios/Runner/AppDelegate.swift`,
`home_page.dart`'s unused `_presetReminders` and per-visit device-only
notice, and the other six review findings. No package was added.

## NOT VERIFIED

- **An iOS zone change, and any iOS notification firing.** Only cold start,
  zone resolution and the absence of a permission prompt were observed on
  iOS. There is no `simctl` equivalent of `service call alarm 3 s16`, and the
  simulator's zone follows the host. Carried over unresolved from the
  previous iteration.
- **The Reminders UI on iOS.** Not exercised; no tap input was driven on the
  simulator this pass.
- **A real DST transition on a device.** DST is covered by unit tests against
  the tz database only. The plugin's *native* recomputation of the repeat
  after the first fire has still never been observed across a transition, on
  either platform.
- **Defect 4 on a physical device or under a slow network.** The audio
  warm-up that used to block the reminder pass took 2.2 s and 5.5 s on the
  emulator; the "minutes" figure in the earlier record came from a retrying
  download that was not reproduced here. The fix removes the dependency
  regardless of its duration, but the worst case was not re-measured.
- **The Android window in which `resumed` can interleave with startup on a
  real phone.** 2.8 s was measured on the emulator with a debug build; a
  release build on real hardware will differ.
- **A row the server created that this device has never seen** still arrives
  as a UTC instant with no local `HH:mm` to defend it. Unchanged by this
  pass; it needs the additive `iana_timezone` field proposed in
  `../daily-reminders-timezone/server-contract.md`.
- **Residual emulator test data.** The account's own two rows still read
  `10:30` / `22:30` from the pre-fix instant-overwrite bug and were not
  retro-corrected, and `is_profile_complete` remains hand-flipped. No
  reminder was created or deleted by this pass, so there was nothing of mine
  to clean up; the emulator was left on `Asia/Kolkata` with its 28 alarms
  restored.

## Evidence files

All in `.agents/tasks/daily-reminders-timezone-hardening/`. The `.txt` files
and the screenshots are committed; the `.log` files are not, because
`.gitignore:3` ignores `*.log` project-wide — the same situation as the
previous iteration's logs, which are likewise on disk only. The two files
proving the pre-fix failures are deliberately `.txt`, so the load-bearing
evidence for criteria 3 and 9 is in git.

| File | What it holds |
|---|---|
| `defect1-fails-against-old-order.txt` | Both defect-1 tests failing against the restored pre-fix ordering |
| `defect2-fails-against-old-fallback.txt` | All four defect-2 tests failing against the restored pre-fix fallback |
| `defect3-lifecycle-android.log` | Android cold starts with no lifecycle delivery, plus the proven-live HOME/relaunch sequence |
| `defect3-lifecycle-ios.log` | The same on iOS |
| `android-hardening-coldstart-and-zone-change.log` | Defect-4 timings before/after, the Kolkata→Sydney change and the revert |
| `ios-hardening-coldstart-no-prompt.log` | Two iOS cold starts: resolved zone, timings, no authorization request |
| `ios-hardening-logstream-raw.log` | The unfiltered 3004-line `log stream` capture behind it |
| `ios-hardening-01-coldstart-no-prompt.png`, `ios-hardening-02-coldstart-relaunch-no-prompt.png` | Both iOS cold starts, Home page, no system dialog |
| `defect-reboot-isolation.log` | The whole reboot re-measurement, including the counting-artifact explanation |
