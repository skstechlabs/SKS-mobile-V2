# Daily Reminders timezone fix merged onto main

`fix/daily-reminders-invalid-token` is now on `main` as a real `--no-ff` merge (`56cc0e7`, parents `53d41f1` and `944eee8`), followed by one docs-only commit (`8cb48e6`) carrying the merge evidence. The merge brings the local-first reminder stack (storage, repository, timezone service, notification service, API error mapping) onto a main that had meanwhile gained the iOS ringtone/wallpaper channels, the panchang engine and the sacred-days restructure. Three of the four files that needed hand reconciliation came out as the exact union of both sides, and the one real conflict (`lib/main.dart`) was resolved keeping side A's deferred-startup ordering with side B's reminder pass spliced in. Nothing was pushed, reset or rewritten; both inventories are fully represented in the merged tree.

Watch for: the merge-run `flutter analyze` / `flutter test` output exists only as narrative in `verification.md`, with no committed log (**confirmed**, non-blocking — the two claims it makes are independently corroborated below); side A's 2 MB replacement of `Guruji_Thratakam-icon.png` is a Protected_Asset still pending approver classification in the icon mapping report, and the audit test that guards it only checks existence, not content (**confirmed**, flagged for the user per instruction, deliberately not reverted); the reminder reschedule pass now sits behind `await migrationReady`, so on an upgrade launch a travel/reboot zone correction starts a few hundred ms later than it did on the branch (**confirmed**, documented trade-off).

**Verdict**: APPROVED

## High-level view

`56cc0e7` carries both required parents, `53d41f1` and `944eee8` are both ancestors of `HEAD`, the reflog shows a `commit (merge)` with no reset or rebase afterwards, `origin/main` still points at the pre-merge merge-base (`a32fb00`, main is 25 ahead and unpushed), the safety tag `backup/pre-reminders-merge-2026-12-09` still resolves to `1e7941c`, and all three worktrees are intact with `fix/daily-reminders-invalid-token` still at `944eee8`. The working tree is clean.

No content entered through the merge that neither side authored: every file changed between `53d41f1` and the merge commit was also touched by the branch, and every file changed between `944eee8` and the merge commit was also touched by main, so no unrelated refactor rode in. The only dependency added relative to main is `flutter_timezone` (pubspec, lockfile, `ios/Podfile.lock` with checksum); `integration_test` is absent from both `pubspec.yaml` and `pubspec.lock`.

`AppDelegate.swift` is the literal union with the ordering the reminder fix needs: `+7 -0` against main, `+4 -0` against the branch, the `UNUserNotificationCenter` delegate assignment is the first statement in `didFinishLaunchingWithOptions` ahead of both `GeneratedPluginRegistrant.register` and `super.application(...)`, using the unconditional `self as UNUserNotificationCenterDelegate` cast, with side A's ringtone/wallpaper channel registration left after plugin registration.

`home_page.dart` keeps both intents, and the diff shape proves it without needing judgement: against main the file differs only by side B's `_loadPresetReminders` rewrite (`+17 -36`), which means every line of side A's sacred-days restructure survives byte-for-byte; against the branch it differs by that restructure (`+44 -328`). Side A never touched the member side B edited, so no reconciliation call was required.

`.agents/tasks/daily-reminders-timezone/verification.md` is byte-identical to main's copy, and against the branch it differs on line 27 only, where main's text is a strict superset: the retraction of the wrong 45/35 alarm counts and the re-measured 28 before / 28 after with byte-identical `origWhen`. Taking `--ours` lost nothing from the branch side.

Nothing was dropped. The merged tree's tracked set is the exact union of the two inventories (1097 paths; the extra 13 in the tree today are the evidence files added by `8cb48e6`), with zero paths from either inventory missing and zero unaccounted-for paths. All 115 test paths across both sides are present, both new translation keys are in `en.json` and `te.json`, and all five new reminder/API files under `lib/core/` are in place.

The screenshots show what the doc claims: the Reminders screen with the two preset cards and the stored reminders and no error banner of any kind, the `MergeTest` row at `06:00 AM • Sun, Mon` with the green "Reminder created successfully", the home page carrying the sacred-days card next to the ringtone, wallpaper and Daily Reminders entry points, and the iOS cold start sitting on "Choose Your Language" with no system notification dialog. The quoted run log is on disk and contains the lines attributed to it, including `🌍 Device timezone resolved: Asia/Kolkata`, the per-day `next fire` lines and the deferred-startup timings.

Unverifiable items sit under NOT VERIFIED rather than being claimed as passing: iOS Daily Reminders UI (behind phone-OTP login), actual notification delivery at fire time, timezone-change and reboot behaviour (carried by the branch's own evidence plus `reminder_timezone_reconcile_test.dart`), `ios/RunnerTests/`, and real-device coverage.

<details>
<summary>Issues (4)</summary>

1. **No committed analyze/test log for the merge run** (confirmed, non-blocking) — `verification.md` records `flutter analyze` (387 issues, 1 error) and `flutter test` (`+1368 ~1 -1`) as prose only; unlike the branch tasks, no raw output was committed. Both claims were corroborated statically here, but future merges should commit the captured output.
2. **`Guruji_Thratakam-icon.png` is a Protected_Asset and grew 49×** (confirmed) — 42,888 B / 256×170 at the tag, 2,097,730 B / 1254×1254 now, and the mapping report lists it as `flaggedForManualReview: true, assignedId: null`. The audit test only asserts existence and reference, not content, so nothing caught the swap. Left as committed per instruction; needs a user decision.
3. **`Sivoham_Mantra_15min_guided_Meditation.mp3` shrank by 131,238 B** (confirmed) — looks like an unintended re-encode from side A's `cf0c32c`. Recoverable from the tag; left as committed per instruction, needs the same user decision.
4. **Reminder reschedule pass now gated behind the migration** (confirmed, accepted trade-off) — on an upgrade launch the OS-alarm correction starts ~380-800 ms later than on the branch. Documented in `lib/main.dart` and covered on resume by `reconcileTimezone()`; no action unless the delay is later measured as user-visible.

</details>

<details>
<summary>Details</summary>

## Merge integrity and the absence of an evil merge

```
a32fb00 (origin/main, merge-base)
   |\
   | \__ cf0c32c .. 53d41f1   side A: ringtone/wallpaper channels, panchang,
   |                           sacred-days restructure, splash work
   \____ d2d020e .. 944eee8   side B: local-first reminders, timezone fix
                 \
   53d41f1 ------ 56cc0e7 ------ 8cb48e6 (main, unpushed)
   944eee8 ______/   merge         docs: merge evidence
```

Parent counts alone would not catch an evil merge, so the check was attribution of content: `git diff --name-only 53d41f1 56cc0e7` minus the branch's own change set (`merge-base..944eee8`) yields nothing, and the mirror-image subtraction against main's change set also yields nothing.

## AppDelegate ordering

```swift
if #available(iOS 10.0, *) {
  UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
}
GeneratedPluginRegistrant.register(with: self)
if let controller = window?.rootViewController as? FlutterViewController {
  RingtoneChannel.register(with: controller.binaryMessenger)
  WallpaperChannel.register(with: controller.binaryMessenger)
}
return super.application(application, didFinishLaunchingWithOptions: launchOptions)
```

The ordering requirement is directional: `flutter_local_notifications` installs its own `UNUserNotificationCenter` delegate during plugin registration, so assigning after registration would displace it and swallow foreground notification callbacks. The unconditional cast (rather than `as?`) means a type mismatch surfaces as a crash at launch instead of a silently nil delegate.

## home_page.dart reconciliation

Side B's rewrite replaces title-string matching against an `/api/reminders` response with a `presetKey` lookup in local storage:

```dart
for (final presetKey in ReminderStorageService.presetKeys) {
  final row = storage.byPresetKey(presetKey);
  _presetReminders[presetKey] = row?['isActive'] == true;
}
```

The replaced API call is the one that returns 401 `INVALID_TOKEN`, and the old title matching ("morning meditation" / "ఉదయం ధ్యానం") broke as soon as the user switched language.

One inherited oddity: `_presetReminders` is written by this method and read by nothing but its own `debugPrint`, so `initState` constructs and initializes a `ReminderStorageService` on every home-page mount for a value nobody renders. That holds in both parents, so the merge neither created nor worsened it; removing it here would be an out-of-scope refactor, and it belongs in a follow-up ticket.

## Evidence corroboration

The two test-suite claims were checked without re-running anything. The single analyze error is real and unrelated to the merge: `lib/test_audio_infrastructure.dart:103` calls `playerService.isAudioCached(...)` and the identifier appears nowhere else under `lib/`, so it is undefined on both parents. `test/widget_test.dart` is the unmodified Flutter counter template asserting `find.text('0')` against `SpiritualApp`, which cannot pass in this app. The doc's claim that the other known-baseline file, `test/audit/protected_asset_preservation_test.dart`, passes in this working tree also checks out for the stated reason: it reads `docs/modernization/phase-2-icons/icon-mapping-report.json` and `docs/modernization/phase-1-audit/icon-inventory.json`, both of which are gitignored yet present locally.

That same test is the reason the icon swap went unnoticed. It asserts that each protected asset path still appears as a literal under `lib/**/*.dart` and still exists on disk; it never hashes or size-checks the bytes. `Guruji_Thratakam-icon.png` is in its protected set (`flaggedForManualReview: true`, `assignedId: null`), and its content was replaced with a 1254×1254, 2 MB image in side A's `cf0c32c` while the test stayed green.

</details>

<details>
<summary>File map</summary>

Brought onto main by the merge (28 files, +4303 / -641):

- `lib/core/services/reminder_storage_service.dart`, `reminder_timezone_service.dart`, `reminder_notification_service.dart` — local-first reminder store, device-zone resolution, zoned scheduling.
- `lib/core/repositories/reminder_repository.dart` — reschedule-from-storage, timezone reconcile, pending server deletes.
- `lib/core/utils/api_error_message.dart`, `lib/core/services/api_service.dart` — API error to user-facing message mapping; auth-header handling.
- `lib/features/reminders/reminders_screen.dart`, `reminder_form_screen.dart` — screens reading local storage instead of the 401-returning endpoint.
- `lib/features/home/home_page.dart` — preset reminder state read from storage by `presetKey` (side A's sacred-days restructure untouched).
- `lib/main.dart` — side A's deferred startup chain with side B's reminder reschedule pass and resume-time zone reconcile spliced in.
- `ios/Runner/AppDelegate.swift` — notification-centre delegate assigned ahead of plugin registration; ringtone/wallpaper channels retained.
- `pubspec.yaml`, `pubspec.lock`, `ios/Podfile.lock` — `flutter_timezone ^5.1.1`, raised `sdk: '>=3.4.0 <4.0.0'`.
- `assets/translations/en.json`, `te.json` — `session_expired_login_again`, `reminders_saved_on_device`.
- `test/core/**`, `test/features/reminders/**` — 11 new reminder/API test files plus two updated.

Added afterwards by `8cb48e6` (docs only): `.agents/tasks/reminders-merge/verification.md`, both inventories, 8 Android and 2 iOS screenshots.

Full diffs: `git diff 53d41f1 56cc0e7`, `git diff 944eee8 56cc0e7`.

</details>
