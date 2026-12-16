# Android device verification — answered call and screen lock

Closes the two gaps left open by the earlier Android pass. Branch `meditation-fixes`
(HEAD `8fc5ce4`), debug build running from the worktree on `emulator-5554`
(Android 17, `sdk_gphone16k_arm64`, 1080×2424), app pid 23875, package
`com.spiritual.app`.

App language during both checks: **Telugu**. That is what makes the audio traces
readable — the two bundled Telugu cues have distinct playback lengths
(`Meditation_start_telugu.mp3` ≈ 42 s, `Meditation_end_telugu.mp3` ≈ 8 s), so a run of
`48000 Hz` samples in a `dumpsys audio` trace identifies which cue was playing, while the
`8000 Hz` mono player is the silent keep-alive that marks "the session owns audio".
`flutter-run.txt:2625-2626` confirms the resolver bound the Telugu assets for these
sessions.

Capture used the existing helpers unchanged: `adb.sh`, `and_ui.sh`, `watch_audio.sh`,
`summarise_audio.py`. All host timestamps below are epoch seconds from `date` on the Mac;
the device clock runs ~1 s behind the host, which is the whole of the skew seen between a
recorded tap time and the value the app later posted.

No code was changed by this pass, so `flutter analyze` was not re-run; the recorded
baseline of 31 issues / 0 errors still stands for `8fc5ce4`.

---

## Check 1 — Answered incoming call: pause, auto-resume, continuous elapsed

**PASS.**

Target 5:00, Telugu. `watch_audio.sh android/audio-te-callanswered.tsv 260 1` sampled
`dumpsys audio` throughout (t0 = 1797336508.68, 566 rows).

| Host epoch | Clock | Event | On-screen | Elapsed | Evidence |
|---|---|---|---|---|---|
| 1797336526.81 | 17:38:46 | Start tapped | — | 0 | — |
| 1797336531 | 17:38:51 | running | 04:57 remaining | 3 s | `44-te-callanswered-started.png` |
| 1797336615 | 17:40:15 | pre-call baseline, `adb emu gsm call 5551234` | 03:33 remaining | 87 s | `45-te-precall-running.png` |
| 1797336621 | 17:40:21 | ringing — session already auto-paused, Telugu banner "will continue after the call ends", Play button exposed | 03:31 remaining | 89 s | `46-te-call-incoming.png` |
| 1797336656 | 17:40:56 | **Answer** tapped; `telephony.registry mCallState=2` (OFFHOOK) | in-call screen | — | `47-te-call-answered.png` |
| 1797336745 | 17:42:25 | call still connected, dialer shows 01:26 | in-call screen | — | `48-te-call-inprogress-86s.png` |
| 1797336764 | 17:42:44 | `adb emu gsm cancel 5551234`; `mCallState=0` | — | — | — |
| 1797336771 | 17:42:51 | app back in front, **auto-resumed** (Pause button shown) | 03:29 remaining | 91 s | `49-te-after-hangup-resumed.png` |

Elapsed went 89 s → 91 s across a 143.4 s span (ring 1797336621 → hang-up 1797336764) in
which the phone was ringing or connected. The clock did not restart (it did not return to
0) and did not double-count the call (it did not jump to ~230 s). The 2 s of growth is the
7 s between hang-up and the screenshot.

Audio followed the same shape. `summarise_audio.py android/audio-te-callanswered.tsv`:

```
   135 keep-alive      18.9   106.7   87.8      # keep-alive, session start → ring
   135 keep-alive     259.3   259.3    0.0      # restarted after hang-up (trace ended at 260)
   287 cue(48k)        18.9    60.2   41.3      # Telugu start cue
```

State transitions for the keep-alive player (piid 135), t relative to trace start:
`paused → started @18.9` (session start, ≈ host 1797336527) `→ paused @108.1`
(≈ 1797336616, the ring) `→ started @259.3` (≈ 1797336768, four seconds after hang-up).
So the app released playback for the entire ring-plus-call and took it back by itself.

**Manual Resume**, same session:

| Host epoch | Event | On-screen | Elapsed |
|---|---|---|---|
| 1797336920 | Pause tapped | — | — |
| 1797336924 | paused | 00:58 remaining | 242 s (`50-te-manual-paused.png`) |
| 1797336948 | still paused after 24 s | 00:58 remaining — frozen, no drift | 242 s (`51-te-manual-paused-20s.png`) |
| 1797336948 | Resume tapped | — | — |
| 1797336953 | running again | 00:55 remaining | 245 s (`52-te-manual-resumed.png`) |

The session then ran to completion and the dialog credited exactly **05:00**
(`53-te-callanswered-complete.png`) — i.e. neither the 143 s call nor the 24 s manual pause
was counted as meditation time, and neither was lost from the target. Discarded afterwards
(`54-te-callanswered-discarded.png`) to keep the save test below unambiguous.

---

## Check 2 — Screen lock continuity (user requirement 6)

**PASS.**

Target 5:00, Telugu. `watch_audio.sh android/audio-te-screenlock.tsv 340 1`
(t0 = 1797337208.50, 764 rows).

| Host epoch | Clock | Event | On-screen | Elapsed | Evidence |
|---|---|---|---|---|---|
| 1797337210.38 | 17:50:10 | Start tapped | — | 0 | — |
| 1797337216 | 17:50:16 | running | 04:57 remaining | 3 s | `55-te-lock-started.png` |
| 1797337305 | 17:51:45 | pre-lock baseline | 03:28 remaining | 92 s | `56-te-prelock-running.png` |
| 1797337305.19 | 17:51:45 | `input keyevent 26`; `dumpsys power` → `mWakefulness=Asleep` | screen off | — | — |
| 1797337466.90 | 17:54:26 | still `mWakefulness=Asleep` after the wait, then wake + swipe-up | — | — | — |
| 1797337473 | 17:54:33 | unlocked, still running | 00:39 remaining | 261 s | `57-te-after-unlock.png` |

**Measured lock interval: 161.7 s** (1797337305.19 → 1797337466.90), comfortably over the
required 90 s, and `mWakefulness=Asleep` was read at both ends of it.

Elapsed advanced 92 s → 261 s = **169 s** across **168 s** of wall clock
(1797337305 → 1797337473). Not frozen, not drifted; the 1 s is screenshot-versus-stamp
skew. A `Timer.periodic` implementation would have shown roughly 92 s here.

Audio kept playing with the screen off. `summarise_audio.py android/audio-te-screenlock.tsv`:

```
   135 keep-alive       2.8   310.7  307.9      # one unbroken run, host 1797337211 → 1797337519
   303 cue(48k)         2.8    44.8   42.0      # Telugu start cue
   327 cue(48k)       302.7   310.7    8.0      # Telugu end cue, host ≈ 17:55:11
```

The lock window maps to t = 96.7 … 258.4 in that trace, entirely inside the single
unbroken keep-alive run. Checked directly rather than inferred:
123 samples of piid 135 fall in t ∈ [96, 259], **all** with `state:started`, largest
sampling gap 1.9 s. AudioFlinger never saw the app stop playing while the device slept.

**Save after the lock cycle.** The countdown finished on schedule at 17:55:10, the Telugu
end cue played (the 8.0 s run above), the completion dialog was present on return
(`58-te-lock-complete-dialog.png`, "You meditated for 05:00"), Save led to the journal
sheet (`59`, `60-te-lock-journal-dialog*.png`), and submitting it closed the flow back to
idle 05:00 (`61-te-lock-after-save.png`, `62-te-lock-idle-after-save.png`).

Server confirmation from the run log (`android/flutter-run.txt`, lines 3066-3127):

```
Duration: 300 seconds
{started_at: 2026-12-15T17:50:10.263213, ..., ended_at: 2026-12-15T17:55:10.266120, duration_seconds: 300}
✅ Meditation session response: {success: true, session_id: 70, message: Session recorded}
```

`started_at` 17:50:10.263 matches the recorded Start tap at host 17:50:10.381 to within the
device's ~1 s clock offset, and the posted duration is the full 300 s even though 161.7 s
of it was spent with the screen off.

---

## Defects found

None. Neither check exposed a defect, so there is no fix and no new commit; the branch is
unchanged at `8fc5ce4`.

## Observed but not a defect

Bringing the app to the foreground while a call is still connected would run
`reconcile() → _resumeFromInterruption()` and resume the session mid-call. This was not
exercised (the app stayed backgrounded for the whole call, as a user on a call normally
would), so it is recorded as unverified behaviour rather than a finding — it is the
documented recovery path that the review approved, not a regression.

## Not covered by this pass

- iOS. Nothing on this page was exercised on a real or simulated iOS device; the only iOS
  evidence remains the build check in `verification-notes.md`.
- A real GSM network. All call behaviour here is the emulator's `gsm call` / `gsm cancel`
  telephony, which produces genuine focus loss and `mCallState` transitions but not
  carrier-specific audio routing.
- A lock longer than the 15-minute `kMaxInterruptionPause` bound, and a call longer than
  it; both bounds are code-read only.

## Evidence index (new files)

- Screenshots `android/44-te-callanswered-started.png` … `android/62-te-lock-idle-after-save.png`
  (19 files; `01`-`43` from the earlier pass are unchanged — 43 present, 5 earlier TSVs present).
- `android/audio-te-callanswered.tsv` (566 rows) — check 1.
- `android/audio-te-screenlock.tsv` (764 rows) — check 2.
- `android/flutter-run.txt` — appended by this session; save evidence at lines 3066-3127.
