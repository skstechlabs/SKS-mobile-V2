# iOS simulator verification — meditation audio & lifecycle fixes

Branch `meditation-fixes` (HEAD `8fc5ce4`, unchanged by this pass), debug build run from
the worktree `.worktrees/meditation-fixes` on the booted **iPhone 17 Pro, iOS 26.2**
(`9F83A07B-6E8A-4E74-8A99-7F398C3C531F`), bundle `com.spiritual.app`. Two app runs were
used: pid 21823 with the app language **Telugu**, pid 43749 with **English**.

No defect was found, so no code was changed and no new commit was made.

## Per-check results

| # | Requirement | Verdict | Evidence |
|---|---|---|---|
| 1 | English selected → English start cue on Start, English end cue on timer completion **and** on manual End | **PASS** (cue selection verified from logs; playback verified from CoreAudio; audible output not confirmed on simulator) | `applog2.txt`: `✅ Meditation cue start ← assets/audio/Meditation_start_english.mp3`, `✅ Meditation cue end ← assets/audio/Meditation_end_english.mp3` (22:58:04). 48 kHz-stereo converter created at **22:59:22.710** (Start tap) and **23:01:22.779** (completion, 120.07 s after start for an 02:00 target) and **06:44:12.015** (6 s after the manual End tap at 06:44:06). `23-en-complete-dialog.png` "You meditated for 02:00.", `30-en-lock-end-dialog.png` |
| 2 | Telugu selected → `_telugu` cues in both cases | **PASS** (same basis) | `applog.txt`: `✅ Meditation cue start ← assets/audio/Meditation_start_telugu.mp3`, `… end ← …_end_telugu.mp3` (22:35:12), with `📱 Saved language: te` and Telugu UI strings on screen. Completion: `12-te-complete-dialog.png` "You meditated for 02:00.", saved as session 74 (`Duration: 120 seconds`). Manual End: 48 kHz converters at **22:43:59.788** (start cue) and **22:44:24.803** (end cue, ~1 s after the End tap), `20-te-manualend-dialog.png` "You meditated for 00:25." |
| 3 | Interruption begin → pause; interruption end → auto-resume with continuous elapsed; manual Resume works | **Manual Resume PASS / interruption half BLOCKED** | Manual: `37-en-paused.png` 00:22 → `38-en-paused-25s.png` still 00:22 after 26 s (screenshot diff 0.05, frozen, no drift) → `39-en-resumed.png` 00:27, i.e. it continued from 22 s and the 64 s pause was excluded. Interruption: see "Blocked checks" below |
| 4 | Ignored call ends → session continues, never stuck paused | **BLOCKED** | See "Blocked checks". Only indirect observation: after the Safari audio takeover the session was still running and intact (`41-en-after-interruption.png`), but no interruption was delivered, so the handler was not exercised |
| 5 | Screen locked → timer keeps running on wall clock, audio keeps playing, session still saveable | **PASS** | Two cycles, details below. Cycle 2: displayed elapsed **19:42** against a wall-clock elapsed of **1182 s = 19:42**, exact to the second, after a measured 97 s lock; ended manually and saved → `Duration: 1232 seconds`, `✅ Meditation session response: {success: true, session_id: 78, message: Session recorded}` |
| 6 | Save/Discard popup closes only via Save or Discard | **PASS for outside taps; Android back-press N/A on iOS** | Scrim taps at device y≈700 (above the dialog), y≈1300 (dialog's blank area) and y≈2250 (below the dialog) each left the screen byte-near identical to the open dialog (diff 0.03): `13-te-scrim-tap-top.png`, `14-te-scrim-tap-bottom.png`, `15-te-scrim-tap-left.png` vs `12-te-complete-dialog.png`. The Save button then did close it (`17-te-save-retry.png` → journal), so taps in that area are delivered and only the buttons act |
| 7 | `audio` background mode + playback audio-session category | **PASS** | `ios/Runner/Info.plist:60-64` → `UIBackgroundModes` = `remote-notification`, **`audio`**. `lib/features/meditation/meditation_session_controller.dart:198-200` → `AudioSession.instance.configure(AudioSessionConfiguration(avAudioSessionCategory: AVAudioSessionCategory.playback, …))` |

## Check 5 in detail — lock-screen continuity

All stamps below were taken inside a single command invocation, which matters because the
host clock jumped forward twice between invocations (see "Harness caveats").

**Cycle 1 — audio continuity.** Open-ended session.

| Host epoch | Event | Evidence |
|---|---|---|
| 1797356130 | Start; display 00:02 two seconds later | `25-en-lock-running-prelock.png` |
| 1797356178 (23:06:18) | `ios_ui.sh lock`; screen off | `26-en-locked.png` (dark), `27-en-lockscreen.png` (lock screen on wake) |
| 1797356281 (23:08:01) | wake — **measured lock interval 103 s** | — |
| — | after unlock, still running, display 07:43 against 7:40 of wall clock (+3 s is the harness's settle before the start stamp) | `28/29-en-after-unlock*.png` |

Audio kept playing with the screen off: the CoreAudio stream shows `AudioQueueObject`
events at **23:06:18, :28, :38, :48, :58, 23:07:09, :19, :29, :39, :49, :59** — the
10-second silent keep-alive (`silence_10s.wav`) looping right through the locked window,
11 events, no gap larger than 11 s.

**Cycle 2 — exact elapsed and save.** Open-ended session, t0 = 1797384399.

| Host epoch | Event | Displayed | Evidence |
|---|---|---|---|
| 1797384399 | Start (display 00:02 at +2 s) | 00:02 | `31-en-lock2-start.png` |
| 1797384478 | lock | — | — |
| 1797384575 | wake — **measured lock interval 97 s** | — | `32-en-lock2-after-unlock.png` |
| 1797385581 | app in front, still running | **19:42** = wall-clock 1182 s, exact | `33-en-lock2-running-after-unlock.png` |
| 1797385628 | manual End | "You meditated for 20:32." | `34-en-lock2-end-dialog.png` |
| 07:19:39 | Save → journal → Save | `Duration: 1232 seconds`, session_id **78**, `Session recorded` | `35`, `36-en-lock2-after-save.png` |

A `Timer.periodic` implementation would have been short by the locked interval here; the
displayed value matched the wall clock to the second, which is what the start-timestamp
change was for.

## Blocked checks (3 and 4) — why, and what is needed

A genuinely answered or declined phone call **cannot** be simulated on an iOS simulator,
and the simulator also does not reproduce AVAudioSession interruption semantics reliably.
One real attempt was made: with a session running, Safari was made to autoplay an mp3
(`40-safari-audio.png`, playing, 00:02 / −01:30), which on a device would take the audio
session from a `playback`-category app. The app **was not interrupted** — after returning
to it, elapsed equalled wall clock minus only the earlier manual pause (411 s displayed vs
474 − 64 = 410 s). So no interruption-begin reached the handler, and neither the
pause-on-interruption nor the resume-on-interruption-end path was exercised on iOS.

- Check 3's interruption half and check 4 therefore need a **physical iPhone** with a real
  incoming call. They are **not** reported as passing here.
- What is covered on iOS: the manual Pause/Resume path, which shares the `_pausedTotal`
  accounting the interruption path uses (verified, see table), and the app never being left
  stuck paused after another app grabbed audio.
- The real-call behaviour is covered end-to-end on Android (`android-verification.md`,
  check 1: answered call, auto-resume, continuous elapsed).

## Harness caveats (affect confidence, not the verdicts above)

- **Audible output was never confirmed by ear.** Cue evidence is (a) the app's own
  resolution log naming the asset and (b) CoreAudio creating a 2 ch / 48000 Hz converter at
  the moment of each cue. The two cue mp3s are 2 ch / 48 kHz and the keep-alive wav is
  1 ch / 8 kHz (`afinfo`), which is what separates cue playback from the keep-alive in the
  trace — the iOS analogue of the Android `dumpsys` piid/sample-rate split.
- **Host clock jumps.** The Mac suspended twice between tool invocations, advancing the
  clock by ~7.5 h and ~13 min. Every timing claim above uses stamps taken within one
  invocation. One consequence: cycle 2 has no audio trace during its lock (the simulator was
  suspended with the host), which is why audio continuity is evidenced from cycle 1.
  A side effect worth noting as correct behaviour: across the 7.5 h suspension an
  open-ended session reported `07:38:44` — elapsed stayed wall-clock-true rather than
  freezing, and it was discarded rather than saved.
- **Tap delivery.** Synthetic clicks land roughly 60 device px above the requested row on
  this host, so small targets needed a retrying tapper (`tap_until.sh`, which taps,
  screenshots and compares). Taps on the header row (y≈265, the bell and profile icons)
  never registered at any offset; tap delivery above y≈500 could not be independently
  confirmed, so the "near the top" scrim tap of check 6 is weaker evidence than the
  "near the bottom" one, which sits in a region where taps are demonstrably delivered
  (the nav bar at y≈2355 and the timer buttons at y≈2097 both respond).
- **Language switching.** Because the Profile header icon could not be driven, English was
  selected by rewriting `flutter.selected_language` in the app's preferences plist and
  relaunching, not through the in-app language screen. The app then logged
  `📱 Saved language: en` and rendered English strings, and the Telugu run logged
  `te` with Telugu strings, so the selected language is still what the cue resolver saw.
- **Unlocking** needed Hardware ▸ Home presses and `simctl launch` (which reused pid 43749,
  i.e. did not restart the app); synthetic swipes do not dismiss the iOS lock screen. That
  is a harness limitation, not app behaviour.
- `flutter run`'s stdout is block-buffered when redirected to a file, so app prints were
  read live from the simulator system log instead (`watch_app_log.sh`). The old
  `flutter-run*.txt` files are not evidence for this pass.

## Tooling added by this pass (all small, all in the task directory)

`ios_ui.sh` was reused unchanged. New: `run_ios.sh` (launch with logging),
`watch_app_log.sh` (app prints from the simulator syslog), `ios_audio.sh` (CoreAudio
trace — the iOS counterpart of `watch_audio.sh`), `grid.py` (device-pixel coordinate grid
over a screenshot), `diff.py` (screenshot comparison, so "did that tap do anything" is
answered without pulling images around), `tap_until.sh` (tap-and-verify with offset retry).

## Evidence index

- Screenshots `ios/12-te-complete-dialog.png` … `ios/43-en-final-idle.png` (32 files;
  `01`-`11` are from the earlier session and unchanged).
- `ios/applog.txt` (Telugu run, app prints), `ios/applog2.txt` (English run, app prints),
  `ios/audio-en.txt` (CoreAudio trace covering both the English and the later Telugu work).
- Saved sessions confirmed by the server: **74** (Telugu, 120 s, scheduled completion) and
  **78** (English, 1232 s, manual End after a lock cycle).

**Overall verdict: checks 1, 2, 5, 6 and 7 PASS on the iOS simulator (cue selection and
CoreAudio playback verified, audible output not confirmed), check 3 passes only for manual
Pause/Resume, and checks 3's interruption half and 4 are BLOCKED on the simulator and need
a physical iPhone with a real call.**
