# Verification — merging `fix/daily-reminders-invalid-token` into `main`

Merge commit: `56cc0e7` (`git merge --no-ff`), parents `53d41f1` (main / side A) and
`944eee8` (branch / side B). Both histories preserved; no reset, no history rewrite, no
force push, nothing pushed. Safety tag `backup/pre-reminders-merge-2026-12-09` (`1e7941c`)
untouched. Worktrees under `.worktrees/` left alone.

## Criteria

| Criterion | Verified how | Result |
| --- | --- | --- |
| No file lost from either side | `comm -23` of each inventory against `git ls-files` on the merged tree | **Pass.** 0 missing from `inventory-main.txt` (1082 paths) and 0 from `inventory-branch.txt` (1019). Merged tree = 1097 files = exactly the union (`sort -u` of both inventories = 1097), with 0 files in the tree absent from both inventories. |
| Union of both sides' tests present | test paths from both inventories (104 + 103, union 115) vs merged tree | **Pass.** 0 missing. |
| `flutter analyze` | `flutter analyze` | **Pass.** 387 issues, exactly **1 error** — the known baseline `isAudioCached` undefined at `lib/test_audio_infrastructure.dart:103`. No new errors. |
| `flutter test` (full suite) | `flutter test` | **Pass.** `+1368 ~1 -1`. The single failure is the known stock template `test/widget_test.dart` ("Counter increments smoke test"). No other failures. Note: the other known-baseline file, `test/audit/protected_asset_preservation_test.dart`, **passes here** (25/25 run alone) because the gitignored fixture it needs is present in this working tree. |
| Side B tests pass | `flutter test` on the 11 reminder/api-error paths | **Pass.** 129 tests, all passed. |
| Side A tests pass | `flutter test` on sacred-days, settings, panchang, splash, wallpaper, startup paths | **Pass.** 105 tests, all passed. |
| `flutter pub get` | run before analyze/test/builds | **Pass.** "Got dependencies!". No packages added beyond the branch's `flutter_timezone`; `integration_test` NOT added. |
| `pubspec.yaml` carries both sides | `git diff --numstat` vs each parent | **Pass.** `+6 -1` vs main (branch's `flutter_timezone: ^5.1.1` at line 85 and the raised `sdk: '>=3.4.0 <4.0.0'` at line 8), `+9 -0` vs branch (side A's additions). Union, nothing dropped. |
| `ios/Podfile.lock` | grep | **Pass.** `flutter_timezone` present at lines 74, 218, 283-284 and checksum at 340. |
| Translations valid + union of keys | `json.load` (utf-8-sig) + key diff vs both parents | **Pass.** `en.json` valid, 803 keys (main 801, branch 802), 0 parent keys missing. `te.json` valid, 802 keys (main 800, branch 801), 0 missing. The UTF-8 BOM is pre-existing on both parents. |
| New branch files present | existence check | **Pass.** `reminder_storage_service.dart`, `reminder_timezone_service.dart`, `reminder_notification_service.dart`, `reminder_repository.dart`, `api_error_message.dart` all present, plus side A's `wallpaper_service.dart`, `RingtoneChannel.swift`, `WallpaperChannel.swift`, `tool/panchang/**`, `sacred_days_source_test.dart`. |
| Android build | `flutter build apk --debug` | **Pass.** `✓ Built build/app/outputs/flutter-apk/app-debug.apk`. |
| iOS build (conflict-1 fallout check) | `flutter build ios --simulator --debug` | **Pass.** `✓ Built build/ios/iphonesimulator/Runner.app`. `AppDelegate.swift` compiles. One warning at `ios/Runner/AppDelegate.swift:18` (Flutter's `rootViewController` deprecation) — that is side A's pre-existing line, unchanged by the merge, not a regression. |
| Daily Reminders opens with NO red error banner | `flutter run -d emulator-5554`, tapped Home → Daily Reminders "Manage" | **Pass.** Screen titled "Reminders" renders the two preset toggles and the stored reminders. No error banner of any kind. `android-03-daily-reminders-no-error-banner.png`. This is the original "invalid token format" defect. |
| Reminder can be created | tapped "+", title `MergeTest`, 6:00 AM, Sun+Mon, Create | **Pass.** Green "Reminder created successfully"; row shows `06:00 AM • Sun, Mon`. `android-04-test-reminder-created.png`. |
| Scheduled in the device's real zone at the right wall clock | `adb shell dumpsys alarm`, parsed app alarms | **Pass.** 30 `ScheduledNotificationReceiver` alarms for `com.spiritual.app`; the new reminder produced exactly 2, at **06:00 local on 2026-12-13 (Sun) and 2026-12-14 (Mon)** — the chosen wall clock on the chosen days. Others at 10:30 (14), 22:30 (7), 23:30 (7). |
| Log shows resolved timezone + next-fire times | debugPrint captured via `flutter run` (`/tmp/frun.log`) | **Pass.** `🌍 Device timezone resolved: Asia/Kolkata`, then per-day lines of the form `✅ Scheduled reminder 41: Morning Meditation Reminder on day 1 at 10:30 Asia/Kolkata — next fire 2026-12-14 10:30:00.000+0530`, ending `✅ Rescheduled 4 stored reminder(s) from storage`. |
| Test reminder removed afterwards | ⋮ → Delete → confirm; re-checked prefs and alarms | **Pass.** 0 `MergeTest` occurrences in `FlutterSharedPreferences.xml`, 0 alarms at 06:00. `android-05-test-reminder-deleted.png`. |
| Side A: home sacred-days section renders | same run, scrolled home | **Pass.** "Upcoming Sacred Days / 30 days" card with "Dhanurmasa Begin 2026 — 15 Dec 2026 — 5 days". `android-02-home-sacred-days-ringtone-wallpaper-reminders.png` (shows the sacred-days card and the Ringtone / Wallpaper / Daily Reminders entry points together). |
| Side A: ringtone settings page opens and functions | tapped "Sivoham Ringtone → Set Now" | **Pass.** Page renders live native state: "Sivoham active for: Ringtone, App Notification", Phone Ringtone ON, App Notification Sound ON. `android-06-ringtone-settings.png`. |
| Side A: wallpaper settings page opens and functions | tapped "Gurudev Wallpapers → Set Now", then an image | **Pass.** Grid of wallpapers renders; tapping one opens the "Set Wallpaper?" target dialog (Lock / Home / Both). Cancelled — the emulator's wallpaper was deliberately not changed. `android-07-wallpaper-settings.png`, `android-08-wallpaper-target-dialog.png`. |
| iOS cold start: launches, zone resolves, NO system permission dialog | fresh install on simulator `9F83A07B` (iPhone 17 Pro), `simctl launch` + `log stream`, twice | **Pass.** Both launches reach the "Choose Your Language" screen with **no system notification permission dialog**; log shows `🌍 Device timezone resolved: Asia/Kolkata`; 0 fatal/crash lines. `ios-01-cold-start-no-permission-dialog.png`, `ios-02-relaunch-no-permission-dialog.png`. |

Commands run, in order: `git merge --no-ff ... --no-commit` → conflict resolution → `flutter pub get`
→ `flutter analyze` → `flutter test` (full, then per-side) → merge commit → `flutter build apk --debug`
→ `flutter build ios --simulator --debug` → `flutter run -d emulator-5554` (UI checks, `adb shell input`,
`adb exec-out screencap`, `adb shell dumpsys alarm`) → `simctl install/launch` ×2.

## Conflict resolution

Git reported **two** conflicts, not the three anticipated. `ios/Runner/AppDelegate.swift` and
`lib/features/home/home_page.dart` auto-merged; `lib/main.dart` conflicted instead. All four files
were checked against both parents regardless, because a clean auto-merge is not evidence of a
correct one.

**1. `ios/Runner/AppDelegate.swift` — auto-merged, verified as the required union.**
Git produced exactly the union with the required ordering, so no hand-editing was needed. The
notification-delegate assignment (side B) is the first statement in
`didFinishLaunchingWithOptions`, ahead of `GeneratedPluginRegistrant.register(with: self)` and
ahead of `super.application(...)`, using the unconditional cast
`self as UNUserNotificationCenterDelegate` inside the `if #available(iOS 10.0, *)` guard — matching
the flutter_local_notifications example app. Registering first and assigning afterwards would
displace the plugin's own delegate. Side A's ringtone/wallpaper channel registration follows
registration, unchanged. Proof: `git diff 53d41f1 HEAD` = `+7 -0`, `git diff 944eee8 HEAD` = `+4 -0`
— each parent's lines added, nothing removed from either. See `ios/Runner/AppDelegate.swift:12-22`.

**2. `lib/features/home/home_page.dart` — auto-merged, both intents verified present.**
`git diff 53d41f1 HEAD` = `+17 -36` (exactly side B's swap of the preset-reminders API read for a
local-storage read) and `git diff 944eee8 HEAD` = `+44 -328` (exactly side A's sacred-days
restructure). Both land in full. Reconciliation note, as required: side A did **not** move or
remove the member side B edited — `_presetReminders` (`home_page.dart:101`) and
`_loadPresetReminders` (`home_page.dart:240`, called from `initState` at `:129`) both survive, and
side B's body now reads `ReminderStorageService.presetKeys` / `byPresetKey` instead of
`_apiService.getReminders()`. Nothing was dropped, so no judgement call was needed. Consistent
with the prior review, `_presetReminders` still has no UI consumer; it was deliberately left in
place — removing it would be an unrelated refactor and is out of scope here. `_apiService` remains
used by the events/gatherings/calendar readers (`:266`, `:309`, `:338`), so side B's edit leaves no
dead field.

**3. `lib/main.dart` — real conflict (unanticipated), resolved as a union.**
Both sides rewrote the post-`runApp` deferred block: side A moved most startup work into the
post-first-frame callback (migration, notification storage, connectivity, OneSignal, CometChat,
audio); side B added the reminder reschedule pass and changed `AudioProvider.initialize()` from
awaited to started-not-awaited so the alarm pass would not queue behind an audio warm-up that can
take minutes. Resolution keeps side A's entire ordering and splices side B's block in after it:
`await migrationReady` (side A's gate, unchanged) → start `audioWarmup` without awaiting (side B)
→ `await` the `ReminderSchedules (deferred)` pass (side B) → `await audioWarmup` (side B) →
OneSignal post-`runApp` re-link (both). See `lib/main.dart:206-247`.
Why this ordering is safe for both: side A needs the migration purge ordered in front of
AudioProvider's first cache read, and that is untouched. Side B needs the reminder pass off the
audio critical path, and it is — the two now run concurrently. The reminder pass is unaffected by
the migration purge: it reads `stored_reminders`, `reminder_id_counter`,
`reminder_pending_server_deletes`, `stored_reminders_schema_version` and `reminder_scheduled_zone`,
none of which match the purge's `cache_*` / `api_*` / `*_timestamp` patterns
(`version_migration_service.dart:177-179`). This is recorded in a comment at `lib/main.dart:215-219`.
`git diff 53d41f1 HEAD -- lib/main.dart` = `+54 -1`, and the single deleted line is precisely
`await _safe('AudioProvider (deferred)', ...)`, replaced by the started-plus-awaited pair — so side
A's guarantee (AudioProvider initialized after the migration and completed before the OneSignal
re-link) still holds. Measured on the emulator run, the deferred chain behaved exactly as intended:
`VersionMigration 381ms (t+1638ms)` → `OneSignal 8ms (t+3669ms)` → `AudioProvider 1013ms (t+4694ms)`
and `ReminderSchedules 1618ms (t+5301ms)` overlapping it → `OneSignal post-runApp re-link (t+5301ms)`
last.
Trade-off recorded for the reviewer: because the reminder pass now sits behind `await
migrationReady`, on an upgrade launch it starts up to ~380-800ms later than on the branch. The
alternative (reminders ahead of the migration gate) was rejected as a needless reordering of side
A's chain; the pass is a background correction and `reconcileTimezone()` on resume covers the same
ground. No behaviour visible to the user changes either way.

**4. `.agents/tasks/daily-reminders-timezone/verification.md` — conflicted (add/add), kept main's copy.**
`diff` of the two sides shows they differ on **line 27 only**, and main's line is a strict superset:
it carries the correction that the earlier "45 alarms before reboot / 35 after" claim was wrong
(pre-reboot figure double-counted `dumpsys` *Removal history* entries, and a live app process was
present at the post-boot count), re-measured as **28 before / 28 after with byte-identical
`origWhen`**. The branch side has no content main's copy lacks, so `--ours` loses nothing here;
that was confirmed by the diff before resolving, not assumed. Incidental corroboration of the
double-counting: a naive grep of today's `dumpsys` counted 38 receiver lines where the parsed,
de-duplicated count was 30.

## File-loss proof

- `git ls-files` on the merged tree = **1097** paths. `sort -u inventory-main.txt inventory-branch.txt`
  = **1097**. `comm -23` in both directions = empty: nothing from either inventory is missing, and
  nothing in the tree is unaccounted for by the two inventories.
- **No file is intentionally absent.** There is nothing to justify.
- Per-file intent survival, diffed against **both** parents (`git diff <parent> HEAD -- <file>`):
  `AppDelegate.swift` `+7 -0` / `+4 -0`; `home_page.dart` `+17 -36` / `+44 -328`; `main.dart`
  `+54 -1` / `+206 -102`; `pubspec.yaml` `+6 -1` / `+9 -0`. Each parent's own change set is present
  in the merged file.
- Test-file union: 115 distinct paths across both inventories, all 115 in the merged tree.

## NOT VERIFIED

- **iOS Daily Reminders UI.** Unreachable: it sits behind phone-OTP login and the simulator has no
  logged-in account. No production account was created. Only the iOS cold start, timezone
  resolution and absence of the system permission dialog were verified on iOS; reminder
  creation/listing/scheduling on iOS remains unverified, as it was before this merge.
- **Actual notification delivery at fire time** (Android or iOS). Alarms were verified as registered
  with the OS at the correct wall-clock instants via `dumpsys alarm`, but no reminder was waited out
  to observe the banner appear.
- **Timezone-change and reboot behaviour** were not re-exercised in this merge. They are covered by
  the branch's own evidence (`.agents/tasks/daily-reminders-timezone/`,
  `.agents/tasks/daily-reminders-timezone-hardening/`) and by
  `test/core/repositories/reminder_timezone_reconcile_test.dart`, which passes here.
- **`ios/RunnerTests/`** (`RingtoneChannelTests.swift`, `WallpaperChannelTests.swift`) were not
  executed; no Swift test run was performed, only the simulator build.
- **Real device.** All runtime checks were on emulator-5554 (Android 17 / API 37) and the iPhone 17
  Pro simulator.

## Flagged for user (not fixed, not reverted)

Side A's commit `cf0c32c` included two binary asset changes that look unintentional. Both are
committed and recoverable from `backup/pre-reminders-merge-2026-12-09` (`1e7941c`). Sizes confirmed
via `git cat-file -s`:

| Asset | Before (`1e7941c`) | Now (merged `HEAD`) | Note |
| --- | --- | --- | --- |
| `assets/images/icons/Guruji_Thratakam-icon.png` | 42,888 B | 2,097,730 B | ~49× growth, unusual for an icon |
| `assets/audio/Sivoham_Mantra_15min_guided_Meditation.mp3` | 14,410,534 B | 14,279,296 B | shrank by 131,238 B — possibly a re-encode |

Left exactly as committed, per instruction. Worth a decision from the user: the icon in particular
ships a 2 MB PNG in the app bundle.
