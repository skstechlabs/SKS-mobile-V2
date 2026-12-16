# Verification notes — meditation audio cues, interruption handling, lock-screen continuity

Worktree: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/meditation-fixes`
Branch `meditation-fixes`, base `main` (`f2cf2f4`). Iteration 1 — no `review.json` existed when this
step started, so the whole plan was implemented plus a cross-part integration check.
Toolchain: Flutter 3.38.5 (stable), Dart 3.10.4, Xcode build via CocoaPods 1.16.2.

## Baseline captured before any edit

```
$ flutter analyze lib/features/meditation lib/core/services
31 issues found. (ran in 3.1s)   # zero errors
```

Warnings in that baseline: `_presets`, `_buildGlassButton`, `_buildControlButton`, `_buildInfoCard`
(timer page), `_totalPages` (sessions page), `_weekly` (journey page), unused imports in
`api_service.dart` / `asset_cache_service.dart`; everything else is an `info` lint.

## 1. Assets — the four MP3s plus the silent keep-alive

```
$ python3 -c "import wave; ... silence_10s.wav"        # 10 s, 8 kHz, mono, 16-bit, 160 044 B
$ flutter pub get                                       # Got dependencies!  (exit 0)
$ flutter build bundle --debug                          # exit 0
$ ls build/flutter_assets/assets/audio/ | grep -E "Meditation_|silence"
Meditation_end.mp3
Meditation_end_english.mp3
Meditation_end_telugu.mp3
Meditation_start.mp3
Meditation_start_english.mp3
Meditation_start_telugu.mp3
silence_10s.wav
```

PASS. Both legacy entries are still bundled, so the last fallback tier is intact.

Asset-manifest resolution (this build of Flutter emits only `AssetManifest.bin`, which is exactly
what `AssetManifest.loadFromAssetBundle(rootBundle)` reads at runtime — the API the cue player uses
for tier resolution):

```
$ for f in Meditation_start_english.mp3 Meditation_end_english.mp3 \
           Meditation_start_telugu.mp3 Meditation_end_telugu.mp3 silence_10s.wav; do
      grep -c "assets/audio/$f" build/flutter_assets/AssetManifest.bin; done
1
1
1
1
1
```

PASS — all five cue/keep-alive paths are present in the manifest the resolver queries.

The four MP3s were force-added (`.gitignore:103` ignores `assets/audio/`):

```
$ git add -f assets/audio/Meditation_start_english.mp3 assets/audio/Meditation_end_english.mp3 \
             assets/audio/Meditation_start_telugu.mp3 assets/audio/Meditation_end_telugu.mp3 \
             assets/audio/silence_10s.wav
```

## 2. Translation-key parity

```
$ python3 -c "import json;a=json.load(open('assets/translations/en.json'));
              b=json.load(open('assets/translations/te.json'));print(sorted(set(a)^set(b)))"
[]
```

PASS (812 → 815 keys each: `meditation_save_failed`, `meditation_save_retry`,
`meditation_paused_interruption`). Both files still parse as JSON, which is what the command proves.

## 3. Static analysis of the touched code

```
$ flutter analyze lib/features/meditation lib/core/services
31 issues found. (ran in 5.3s)
```

PASS — identical count to the baseline and the **same** set of issues. The four new/changed files
(`meditation_cue_assets.dart`, `meditation_cue_player.dart`,
`meditation_session_controller.dart`, `meditation_decision_dialog.dart`) contribute **zero** issues;
all 31 come from pre-existing sites, 8 of them in `meditation_timer_page.dart` (`_presets` and the
three legacy `_build*` helpers), which the plan expressly leaves in place.

Project-wide:

```
$ flutter analyze
298 issues found.
$ flutter analyze | grep "error •"
error • The method 'isAudioCached' isn't defined for the type 'EnhancedAudioPlayerService'
      • lib/test_audio_infrastructure.dart:103:46 • undefined_method
```

That single error is **pre-existing and untouched** — `git diff --name-only HEAD --
lib/test_audio_infrastructure.dart` is empty, i.e. this step never edited that file. No new error
was introduced anywhere.

## 4. Test suite

```
$ flutter test --reporter expanded      # exit 1
+1852 ~1 -2
```

Failures, both pre-existing and unrelated to meditation:

| Test | Why it fails |
|---|---|
| `test/audit/protected_asset_preservation_test.dart` | Cannot load `docs/modernization/phase-2-icons/icon-mapping-report.json` — the file is not in the repo (`git ls-files docs/modernization/phase-2-icons/` returns nothing) |
| `test/widget_test.dart: Counter increments smoke test` | The untouched Flutter template test, asserting a counter and an `Icons.add` the real app has never had |

One failure **was** caused by this work and is fixed:

```
test/tool/audit/theme_token_scan_test.dart: live scan of lib/ …
  Actual: ['lib/features/meditation/meditation_timer_page.dart:590  fixedColor  Colors.black']
```

The new "Paused — resumes when the call ends" line used a raw `Colors.black54` text shadow. Fixed by
reading `DesignTokens.of(context).colors.scrim` instead of adding a new exemption, so
`kExpectedSuppressionCount` stays at 82:

```
$ flutter test test/tool/audit/theme_token_scan_test.dart
00:04 +49: All tests passed!
```

PASS (49/49), including both live gates: zero non-allowlisted colour hits in `lib/`, and the
suppression count unchanged.

## 5. Platform builds

```
$ flutter build apk --debug
✓ Built build/app/outputs/flutter-apk/app-debug.apk              (exit 0, 218.9 s)

$ unzip -l build/app/outputs/flutter-apk/app-debug.apk | grep -E "Meditation_|silence_10s"
assets/flutter_assets/assets/audio/Meditation_end.mp3             355 726
assets/flutter_assets/assets/audio/Meditation_end_english.mp3      51 264
assets/flutter_assets/assets/audio/Meditation_end_telugu.mp3      212 544
assets/flutter_assets/assets/audio/Meditation_start.mp3           848 066
assets/flutter_assets/assets/audio/Meditation_start_english.mp3   987 264
assets/flutter_assets/assets/audio/Meditation_start_telugu.mp3  1 027 008
assets/flutter_assets/assets/audio/silence_10s.wav                160 044

$ flutter build ios --simulator --debug
✓ Built build/ios/iphonesimulator/Runner.app                      (exit 0, 234.3 s)
```

PASS on both platforms. The iOS build is the only check that the asset additions and the new imports
survive the CocoaPods path; its sole warning is the pre-existing `AppDelegate.swift`
`rootViewController` deprecation notice.

## 6. Platform configuration — read-only, confirmed, unchanged

```
$ grep -n -A6 UIBackgroundModes ios/Runner/Info.plist
60: <key>UIBackgroundModes</key>
61: <array>
62:   <string>remote-notification</string>
63:   <string>audio</string>     ← already present
64: </array>

$ grep -n "WAKE_LOCK\|FOREGROUND_SERVICE\|audioservice.AudioService" \
       android/app/src/main/AndroidManifest.xml
35: android.permission.WAKE_LOCK
36: android.permission.FOREGROUND_SERVICE
37: android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK
103: com.ryanheise.audioservice.AudioService
```

Neither file needed an edit, and `git diff --stat` shows neither was touched. `workmanager` stays
commented out; no new dependency was added.

## 7. Cross-part integration check (iteration 1 requirement)

Reading the finished parts against each other found three real defects in this step's own code. All
three are fixed in the committed work:

1. **The end cue would settle instantly from the second session onward.** `_finish` originally
   listened to a `processingStateStream`-derived `cueCompleted`. That stream is fed by a
   `BehaviorSubject`, so a new listener is replayed the stale `completed` value from the previous
   session, which would have released audio focus and stopped the keep-alive while the cue was still
   playing — the exact lock-screen failure requirement 6 is about. Worse, just_audio's `play()`
   returns immediately when `playing` is already `true`, which it stays after a cue completes.
   Fixed in `MeditationCuePlayer._play`: pause before seeking, `await play()` (its future resolves
   when playback actually finishes), then leave the player paused at position zero and reusable. The
   controller now settles off that future plus the 40 s watchdog, and the stream is gone.
2. **A start cue that arrived late was dropped.** `start()` sets `phase = running`, and
   `_ensureCuesForCurrentLanguage()` refused to load while running, so `_pendingStartCue` could
   never be flushed after a slow first load. The guard now blocks only a *language swap* on a live
   session (`if (_cues.ready && phase != idle) return;`), so the "no usable cue yet" retry path is
   still allowed, while an asset is never swapped under a playing cue.
3. **A sub-5-second session left the audio running.** `end()`'s silent-discard branch reset the
   state machine without stopping the keep-alive or dropping focus. It now calls `stopAll()` and
   `_releaseFocus()` before resetting.

Two smaller ordering fixes came out of the same pass: `start()` now sequences
focus → keep-alive → start cue inside one async helper (iOS wants an active session before
playback, and two `unawaited` calls gave no ordering guarantee), and the page re-takes its
page-scoped wakelock on re-entry to a running session via `_syncWakelock()` (previously the
listener's phase-change dedup meant re-entering the page never re-enabled it after `dispose()`
had disabled it).

## What is NOT verified here

The 24-row device checklist in `plan.md` (answered/declined calls, a locked screen, headphone
unplug, the bhajan hand-off) cannot be exercised from this environment; it needs one Android phone
and one iPhone in release or profile mode, since debug-mode engines behave differently when
backgrounded. Everything above is static analysis, the asset pipeline, the existing test suite and
both platform builds.

---

# Iteration 2 — review findings

`review.json` (verdict `CHANGES_REQUESTED`, 8 findings) was present at the start of this iteration.
Commit: `fix(meditation): re-resolve cue language at start, renew audio focus after a call`.

## Disposition of every finding

| # | Severity | Disposition |
|---|---|---|
| 1 | blocking | **Fixed** — `_ensureCuesForCurrentLanguage({bool atSessionStart})`; `_beginAudioForStart()` re-resolves the language before anything plays |
| 2 | blocking | **Fixed** — `_onInterruptionBegan` clears `_focusHeld` without `setActive(false)`; `resume()`/`reconcile()` go through the new `_resumeAudio()` (focus → keep-alive) |
| 3 | blocking | **Fixed** — `_maybeShowDecision()` additionally gates on `Navigator.of(context, rootNavigator: true).canPop()`; the guest Login action is now `_goToLogin()`, which awaits the push and re-offers the decision on return |
| 4 | non-blocking | **Fixed** — the end cue moved into `_playEndCue()`, which awaits `_requestFocus()` before `playEnd()` |
| 5 | non-blocking | **No change — behaviour is the plan's.** `plan.md` device-checklist row 22 specifies it verbatim: after answering the dialog the timer view still shows the previous duration pre-loaded and the square control reads "Reset". Row 21 (sub-5 s discard) keeps the target too, so both end paths agree. Changing it would alter what the user sees, so it was not changed inside the review loop |
| 6 | non-blocking | **Fixed** — the pending start cue now has its own `kStartCueGraceSeconds = 15` bound instead of reusing `kMinimumSessionSeconds = 5`, so a slow first-ever asset load still gets its cue |
| 7 | non-blocking | **No change** — needs a server-side idempotency key on `/api/meditation/sessions`; the wire format is explicitly out of scope. Still listed in `report.md` limitation 1 |
| 8 | non-blocking | **No change** — dropping the volume-0 keep-alive is the documented fallback (`report.md` limitation 5) and would cost the end cue's punctuality behind a locked screen, i.e. part of requirement 6. Kept pending an actual App Store rejection |

An extra defect found while fixing finding 1: `ensurePrepared()`'s load and a fast Start could now
reach `MeditationCuePlayer.prepare()` concurrently, and two `setAsset()` calls on one player make
the loser throw — which the tier loop would have recorded as "cue unavailable" even though the
winner loaded it. `prepare()` now keeps the in-flight future: a second call for the same language
joins it, a call for a different language queues behind it.

## Commands run (iteration 2)

```
$ flutter pub get
Got dependencies!                                        # exit 0

$ flutter analyze lib/features/meditation lib/core/services
31 issues found. (ran in 5.2s)                           # PASS — identical to the iteration-1 baseline
$ flutter analyze lib/features/meditation lib/core/services | grep -E "error •"
                                                         # empty: zero errors
$ flutter analyze … | grep -E "meditation_cue_player|meditation_session_controller|
                               meditation_decision_dialog|meditation_cue_assets"
                                                         # empty: the new files still contribute no issue
```

The 31 are the same pre-existing set as before (`_presets` and the three legacy `_build*` helpers in
`meditation_timer_page.dart`, `_totalPages`, `_weekly`, the unused imports in `api_service.dart` /
`asset_cache_service.dart`, plus `info` lints). Nothing new in a touched file.

```
$ flutter build bundle --debug                           # exit 0
$ ls build/flutter_assets/assets/audio/ | grep -E "Meditation_|silence"
Meditation_end.mp3  Meditation_end_english.mp3  Meditation_end_telugu.mp3
Meditation_start.mp3  Meditation_start_english.mp3  Meditation_start_telugu.mp3
silence_10s.wav
$ for f in Meditation_start_english Meditation_end_english \
           Meditation_start_telugu Meditation_end_telugu; do
      grep -c "assets/audio/$f.mp3" build/flutter_assets/AssetManifest.bin; done
1
1
1
1
```

PASS — all four cues are in the runtime manifest that `MeditationCuePlayer` queries for tier
resolution, and both legacy fallback files are still bundled.

```
$ flutter test
+1852 ~1 -2: Some tests failed.                          # same counts as iteration 1
$ flutter test test/audit/protected_asset_preservation_test.dart test/widget_test.dart
  … protected_asset_preservation_test.dart [E]           # missing docs/…/icon-mapping-report.json
  … widget_test.dart: Counter increments smoke test [E]  # the untouched Flutter template test
```

PASS — both failures are the pre-existing, unrelated ones identified in iteration 1; the passing
count is unchanged (1852).

```
$ flutter test test/tool/audit/theme_token_scan_test.dart
00:04 +49: All tests passed!                             # PASS (49/49, both live gates)
```

Formatting was left as it is: `dart format --set-exit-if-changed` reports the HEAD versions of both
touched Dart files as already non-canonical under this toolchain's formatter (checked by formatting
`git show HEAD:<file>` in `/tmp`), so reformatting would have buried the fix in repo-wide churn.

## Residual from the finding-3 fix

The root-navigator gate makes a pending decision wait while any top-level route sits above the
shell. `/login` is re-checked explicitly when the push returns, and so is the only such route that a
user can reach *from* a pending-decision state (the history button exists only on the idle home
view). `/profile`, pushed from the bottom bar while a session runs, is the remaining case: if the
countdown ends while it is open, the dialog waits for the timer page's next rebuild — which
go_router's pop normally produces — rather than being drawn over the profile screen as it was
before. The session itself is never at risk; `awaitingDecision` is held in the controller and is
re-offered on the next page entry or app resume.

## Still not verified (unchanged from iteration 1)

The 24-row device checklist. Findings 2, 3 and 4 live exactly there — a real answered call on a real
iPhone is the only way to confirm that `setActive(true)` after an interruption actually restores the
keep-alive and the end cue, and the guest Login round trip needs a logged-out device run of row 24.
