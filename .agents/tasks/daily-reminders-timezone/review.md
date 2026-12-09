# Floating local wall-clock Daily Reminders — iteration 3

This pass judges the two commits added since the last review (`abca01e`, `3436ef8`) and re-checks the whole timezone range (`0ec5ba4..HEAD`) for regressions. Both blocking findings from the previous pass are closed: a 7-test suite now drives the real `ReminderRepository.reconcileTimezone()` and asserts `cancelAll` exactly once plus a re-schedule carrying the new zone name, and iOS was built and cold-started with the new native plugin (`ios/Podfile.lock` carries `flutter_timezone (0.0.1)` with its checksum, committed). The dead startup `reconcileTimezone()` call is gone, `hasZoneChanged()` is replaced by the `resolveZoneChange()` helper production and tests now share, instants are read through `tz.local` instead of `DateTime.toLocal()`, the SDK constraint is `>=3.4.0`, and two DST-edge tests pin the nonexistent and the ambiguous wall clock. Runtime evidence is much stronger: one live process moved Kolkata → Sydney with `Timezone changed` / `Cancelled all reminders` / 34 alarms re-created at `+1100`, a 17:00 Sydney reminder was posted by the OS at `17:00:00.088 +11:00`, and a reboot session shows alarms restored and then re-created under the reverted zone.

**Watch for:** `ReminderNotificationService.initialize()` calls `tz.initializeTimeZones()` — which resets `tz.local` to UTC — and only then awaits the device-zone read (up to 3 s), so an instant→wall-clock conversion inside that window resolves as UTC and the v1→v2 migration persists what it computes (confirmed mechanism, possible reach: `home_page._loadPresetReminders()` initializes storage independently of the deferred reminder pass). A failed device-zone read does not fail closed: the offset scan substitutes a same-offset zone, and `reconcileTimezone` then cancels and re-creates every alarm under it and records it — observed in my spot-check run, where a thrown channel resolved `Africa/Abidjan` and drove a full reschedule (confirmed). iOS is verified only to cold start and zone resolution; no iOS zone change and no iOS firing were observed, and the record says so.

**Verdict**: APPROVED

## High-level view

The zone-change path is now real rather than asserted. `resolveZoneChange()` returns the resolved location together with the recorded one and is the single comparison `reconcileTimezone()` acts on, so tests and production share one code path, and the repository test pins cancel-once, re-schedule-under-the-new-zone, second-pass-no-op, stored `HH:mm`-untouched, inactive-row-cancelled and never-recorded-treated-as-changed.

Cold start no longer reconciles. `rescheduleAllFromStorage()` records the zone at its end, which made the startup `reconcileTimezone()` call unreachable, so it was deleted and the unconditional cold-start reschedule carries the migration off the `Asia/Kolkata` hardcode. The cost is that a cold start in a new zone depends entirely on that deferred pass, which the record documents as able to lag minutes behind the audio warm-up; until it or a later resume runs, boot-restored alarms keep firing at the old zone's instants.

Zone resolution is deliberately non-throwing, and its fallback is a substitution rather than a degradation: the first tz-database zone with a matching current offset wins, `changed` is computed from that substitute's name, so a transient read failure drives a full cancel-and-reschedule and persists a zone whose DST rules may differ from the user's.

Reading a server instant through `tz.local` closes the display-versus-fire divergence on the UTC fallback and opens a narrower one: `tz.local` is UTC for the duration of the awaited zone lookup, and the schema migration persists whatever it reads there.

The backend is untouched and the client defends itself — `_mergedTime` keeps a stored `HH:mm` whenever the server answers with an instant — with the known hole of a row this device has never seen, documented with the additive `iana_timezone` proposal in `server-contract.md` (15 content lines plus one blank separator, both payload shapes).

Against the earlier approved fixes, nothing regressed: startup work stays inside the post-`runApp` `_safe` block, `DarwinInitializationSettings` requests nothing and the iOS log contains no authorization request, `AppDelegate.swift` and `AndroidManifest.xml` carry no timezone-range diff, the manifest already has `RECEIVE_BOOT_COMPLETED` and both plugin receivers, `api_service.dart` is unchanged, no hardcoded `Asia/Kolkata` survives outside comments, and the two strings this branch added are in both `en.json` and `te.json`. `flutter analyze` is at baseline (381 issues, the one pre-existing error) and `flutter test` is `+1252 ~1 -2` with the same two pre-existing failures.

<details>
<summary>Issues (10)</summary>

1. **UTC window during zone initialization** (confirmed mechanism, possible reach, non-blocking) — `initialize()` runs `tz.initializeTimeZones()` (which sets `tz.local = UTC`) and only then awaits the device-zone read, so `toWallClock` on an ISO value in that window returns the UTC reading, and `_load()`'s v1→v2 migration persists it where `_mergedTime` defends it afterwards. Resolve the location first, then initialize the database and set the local zone with no await in between.
2. **Zone-read failure substitutes a zone and rewrites every alarm** (confirmed) — on a thrown or timed-out platform read the offset scan returns a same-offset zone (`Africa/Abidjan` in my run), `changed` compares names, so `reconcileTimezone` cancels all alarms, re-creates them under the substitute and records it; the substitute's DST rules can differ, leaving a user an hour off after a transition until a later resume resolves correctly. Compare current offsets, or do not record a fallback-resolved zone.
3. **No guard between the deferred startup pass and the resume reconcile** (possible) — `_reconcilingZone` guards reconcile only against itself; if `resumed` is delivered while the deferred block is still initializing, a fresh install can run `cancelAllReminders()` interleaved with the startup reschedule. Check whether `didChangeAppLifecycleState` fires at cold start on both platforms; if it can, gate both on one future.
4. **Reboot evidence is not isolated** (confirmed gap) — `android-reboot-and-zone-correction.log` shows 45 alarms before the reboot and 35 after, with the 10 missing unexplained, and `pidof` returned a live app process (3348) at the moment of the post-boot count, so boot-receiver restoration is not separated from an app-driven reschedule; 35 is also exactly what the next cold start creates. Re-count with the process confirmed dead, or state the count as indicative.
5. **Cold-start zone correction rests on a pass that can lag** (confirmed, disclosed) — with the startup reconcile removed, nothing else at startup detects a zone change, and the record documents the deferred block waiting minutes on the audio warm-up. Move the reminder block ahead of the audio initialization it awaits, or accept that correction waits for the next resume.
6. **Unseen server rows still read as instants** (confirmed, deliberate) — a row created on another device has no local `HH:mm` to defend, so its UTC instant is read in the current zone, persisted, and then defended like a real local value. Needs the proposed `iana_timezone` field; documented and covered by a named test.
7. **iOS verified only to cold start** (confirmed, honestly reported) — resolved zone and the absence of a system permission prompt are observed; an iOS zone change, an iOS notification firing and the Reminders UI on iOS are not. Needs a signed-in simulator or device run with tap input.
8. **No on-device DST transition** (confirmed, honestly reported) — DST is covered by unit tests against the tz database only; the plugin's native recomputation of the *repeat* after the first fire was never observed across a transition.
9. **One verification row rests on code reading** (confirmed, non-blocking) — "the startup reconcile is no longer a structural no-op" is evidenced by `lib/main.dart` alone. It is the deletion of an unreachable call, and the behaviour it affected (cold-start reschedule under the resolved zone) has three runtime logs, so it does not need a device run of its own.
10. **Residual test data on the throwaway account** (confirmed, disclosed) — the account's two own rows still read `10:30` from the pre-fix instant-overwrite bug and were not retro-corrected; the emulator's `is_profile_complete` pref remains hand-flipped. Emulator-local, no production profile submitted.

</details>

<details>
<summary>Details</summary>

### The UTC window, and why the migration makes it stick

`timezone` 0.9.4 declares `late Location _local` and `initializeDatabase()` assigns `_local = _UTC`, so `tz.local` has three states: unassigned (throws `LateInitializationError`, which `_inSchedulingZone`'s bare `catch` turns into the correct host-zone reading), UTC, and the resolved device zone. `initialize()` passes through the middle one:

```dart
tz.initializeTimeZones();                                              // tz.local := UTC
tz.setLocalLocation(await ReminderTimezoneService().resolveLocation()); // ... up to 3 s later
```

A conversion in that gap gets the UTC wall clock, and the documented fallback ("the two are the same anyway") does not apply, because nothing throws. `_normalize()` runs `toWallClock` over every stored row on `_load()`, and the v1→v2 branch writes the normalized rows back to `SharedPreferences`, so a value computed in the window is persisted once and permanently; from then on `_mergedTime` treats it as the user's own and defends it against the server. `home_page._loadPresetReminders()` calls `ReminderStorageService().initialize()` on its own, independent of the deferred reminder block, which is what makes the race reachable rather than theoretical. Ordering the resolve before `initializeTimeZones()` removes the state entirely.

### The offset fallback is a substitution, not a degradation

My spot-check run of the new reconcile suite shows the production behaviour on the throwing-provider test:

```
⚠️ Could not read the device timezone: Bad state: channel down
🌍 Timezone matched by UTC offset: Africa/Abidjan
🌍 Timezone changed Asia/Kolkata → Africa/Abidjan — rescheduling reminders
✅ Rescheduled 3 stored reminder(s) from storage
```

A momentary channel failure on resume is not a no-op: every alarm is cancelled and re-created, and `Africa/Abidjan` is recorded as the scheduled zone. Today's wall clock survives, since the offsets match. DST does not: a London device matched to Abidjan keeps GMT through the summer, so a 06:00 reminder fires at 07:00 BST from late March until a resume resolves `Europe/London` and triggers yet another cancel-and-reschedule. The test asserts only that the call returns a bool and leaves the data alone, so this behaviour is unpinned.

### What the zone-change and firing evidence shows

`android-resume-zone-change.log` is one pid (6670) throughout: Kolkata resolved, 35 alarms at `+0530`, the zone flipped underneath the live process, then `🌍 Timezone changed Asia/Kolkata → Australia/Sydney`, `✅ Cancelled all reminders`, and 34 lines re-created at `+1100` with each reminder's own wall clock intact; a second resume with no change does nothing. That is the evidence the previous pass could not find, and it matches the code path.

The firing record is the strongest artifact: `SydneyFire1700` scheduled as `17:00 Australia/Sydney — next fire 2026-12-09 17:00:00.000+1100`, and the OS record `pkg=com.spiritual.app id=103 channel=reminders_channel when=1796796000088` = `2026-12-09 17:00:00.088 +11:00`. The id is `notificationIdFor(10, 3)` on the reminders channel, so it is the scheduled alarm and not a push. With the 07:30 IST fire from iteration 2, firing is observed in two zones.

### What the user gets on the two awkward days

`02:30` on 2026-03-08 in New York does not exist; `tz.TZDateTime` normalizes it onto `07:30Z`, so that reminder reads `03:30 EDT` and fires an hour late by the wall clock, on that one day. `01:30` on 2026-11-01 happens twice and the first, still-EDT occurrence (`05:30Z`) is taken, so the user is reminded once rather than twice. Both tests assert the UTC instant and the offset, not just the hour, so a later change to `nextFireTime` cannot move them quietly.

### Tests that cannot pass by accident

Every assertion in the four reminder-time files names an explicit `tz.Location`, which is what makes the `TZ=UTC` / `America/New_York` / `Australia/Sydney` / `Asia/Kolkata` runs meaningful rather than coincidental. The reconcile suite asserts `'$id@07:00/Australia/Sydney'`, a string built from `tz.local.name` at schedule time, so a UTC host cannot satisfy it. The DST group asserts elapsed gaps (167 h, 169 h) — exactly what the old `add(Duration(days: 7))` got wrong, and the author ran the shipped algorithm against the same input to show it fails. My single spot-check, `TZ=UTC flutter test test/core/repositories/reminder_timezone_reconcile_test.dart`, passes 7 tests driving the real `reconcileTimezone()`.

Not tested: `scheduleReminder`'s own call into `nextFireTime` (device logs stand in); the plugin's native repeat recomputation across a DST transition; the offset-fallback substitution above; anything on iOS past the cold start.

</details>

<details>
<summary>File map</summary>

Changed since the previous review (`60d1f61..HEAD`):

- `lib/core/services/reminder_timezone_service.dart` — `hasZoneChanged()` replaced by `resolveZoneChange()` and the `ZoneReconciliation` value the repository acts on.
- `lib/core/repositories/reminder_repository.dart` — `reconcileTimezone()` uses the shared helper; resume is documented as its only caller.
- `lib/core/services/reminder_storage_service.dart` — instants read through `tz.local` (`_inSchedulingZone`) instead of `DateTime.toLocal()`.
- `lib/main.dart` — the unreachable startup `reconcileTimezone()` call removed.
- `pubspec.yaml` — SDK constraint raised to `>=3.4.0 <4.0.0`.
- `ios/Podfile.lock` — `flutter_timezone (0.0.1)` recorded with its checksum.
- `test/core/repositories/reminder_timezone_reconcile_test.dart` — new, 7 tests on the production zone-change path.
- `test/core/services/reminder_wall_clock_zone_test.dart` — new, 4 tests that instants are read in the scheduling zone.
- `test/core/services/reminder_timezone_test.dart` — 2 DST-edge tests, zone-change group moved onto `resolveZoneChange()`.
- `.agents/tasks/daily-reminders-timezone/` — verification rewritten for iteration 3, `server-contract.md` trimmed to 15 lines, 6 new screenshots, 3 new logs.

Full timezone diff: `git -C .worktrees/daily-reminders-token-fix diff 0ec5ba4..HEAD`
</details>
