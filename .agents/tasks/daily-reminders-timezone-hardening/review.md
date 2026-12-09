# Timezone hardening: zone-init ordering, fail-safe fallback, startup concurrency

Zone resolution splits into an awaited device-name read followed by a synchronous
`initializeTimeZones()` + `setLocalLocation()`, so `tz.local` is never observably UTC
while `toWallClock` can run. The offset-scan and UTC fallbacks are marked
non-authoritative through a new `ResolvedZone` flag gating `recordCurrentZone()` and
`ZoneReconciliation.changed`, so a transient channel failure neither persists
`reminder_scheduled_zone` nor cancels a correct schedule. Defect 3 was measured rather
than guarded; `main.dart` starts the audio warm-up without awaiting it, keeping the
reminder block after `runApp` and inside `_safe`.

Watch for: `appliedZone` is a process-lifetime cache (confirmed), and
`_lastResolutionAuthoritative` is singleton-wide state read in place of the pass's own
resolution (confirmed) — both latent under today's single caller. The prior task's 45→35
reboot row is still uncorrected in place (confirmed).

**Verdict**: APPROVED

## High-level view

Defects 1 and 2 are pinned. The two committed `.txt` captures show the new tests failing
against the restored pre-fix code with the right readings: `'UTC'`, `'00:30'`,
`cancelAllCalls` 1, alarms re-created as `1@07:00/Asia/Calcutta`. Assertions name explicit
locations (`tz.getLocation('Asia/Kolkata')` in `setUp`, `06:00` for a `00:30Z` instant,
`Australia/Sydney` in the concurrency test), so none can pass on a UTC host; green under
four `TZ` values.

Defect 3's no-guard decision is backed on both platforms: zero lifecycle lines between
`runApp` and the block end across two Android and three iOS cold starts, with HOME +
relaunch proving the instrumentation live. The residual background-and-return window is
pinned by a test asserting `cancelAll` lands at event index 1 and both reminders end live
under the new zone.

Defect 4 is timed on device: `runApp`→block start drops from 5.476 s / 2.194 s to
0.009 s / 0.014 s (Android) and 22 ms / 36 ms (iOS). The iOS re-check shows only
`Getting notification settings` reads; the lone `requestAuthorization` match is the
predicate echo.

Baselines hold — 381 issues with the one pre-existing error, `+1259 ~1 -2` (1252 plus 7
new tests). No scope creep, no new package, and a NOT VERIFIED section naming the iOS
zone change, DST and the server-instant gap.

<details>
<summary>Issues (3)</summary>

1. **Stale `appliedZone` cache** (confirmed, non-blocking) — `applySchedulingZone()` runs
   once per process behind `_initialized`, so `appliedZone` pins the cold-start zone. A
   future `rescheduleAllFromStorage()` with no `resolvedZone` after a zone change would
   `setLocalLocation` back to it. Re-resolve, or document the single-caller assumption.
2. **Authoritative flag is singleton-wide** (confirmed, non-blocking) —
   `recordCurrentZone()` reads `_lastResolutionAuthoritative` rather than the
   `ResolvedZone` its caller used, so a concurrent failing resolve can suppress a
   legitimate record. Converges next resume; pass the flag in instead.
3. **Prior reboot row left wrong** (confirmed, non-blocking) —
   `daily-reminders-timezone/verification.md:27` still claims 45 before / 35 after. The
   re-measurement (28/28, byte-identical `origWhen`) lives only in the new doc.

</details>

<details>
<summary>Details</summary>

### What the migration test actually pins

Prefs are seeded with one ISO-instant row and no `stored_reminders_schema_version`, the
zone provider is parked on a `Completer`, and `reloadFromStorage()` runs inside that
window, so the assertion is on the raw persisted string the v1→v2 migration wrote.
Against the old order it persists `00:30` permanently and `_mergedTime` then defends that
value against the server as if the user had chosen it.

### Fail-safe asymmetry

`reconcileTimezone()` returns before any `setLocalLocation` or `cancelAllReminders`.
`rescheduleAllFromStorage()` skips alarms only when a zone was already recorded; with
nothing recorded it schedules under the guess and leaves the record empty, so alarms beat
a correct record on first install and a correct record beats a guess afterwards. Passing
the resolved zone down closes the hole where a second, independently failing lookup could
abandon the pass after `cancelAllReminders()` had already run.

</details>

<details>
<summary>Files</summary>

`reminder_timezone_service.dart` — `readDeviceZoneName()`, `locationFromName()`,
`ResolvedZone`, `lookupTimeout` seam, authoritative-gated `changed`/`recordCurrentZone()`.
`reminder_notification_service.dart` — `applySchedulingZone()`, `appliedZone`.
`reminder_repository.dart` — `rescheduleAllFromStorage({resolvedZone})`, non-authoritative
early return. `main.dart` — audio started, not awaited.
`reminder_zone_init_order_test.dart` (new, 2 tests),
`reminder_timezone_reconcile_test.dart` (5 new tests, ordered-event double).

Full diff: `git -C .worktrees/daily-reminders-token-fix diff 3436ef8 HEAD`

</details>
