# Sivoham Chanting Player — Requirements & Design

Base commit: `73a57f9d1d0022fdf2d7bee524fbb1bde514c92d` (see `base-sha.txt`).

## 1. Requirements

### Summary
The home-screen "Sivoham Chanting" card plays the correct 10-minute track when
tapped, but opening the now-playing player surfaces three unrelated tracks
(15-min chanting, meditation start, meditation end) as a browsable queue, the
track auto-advances through them instead of looping, and the home card's
play/pause icon does not reliably revert to "play" once playback stops. This
is a bug fix against existing audio infrastructure (`EnhancedAudioPlayerService`
+ `audio_service`/`just_audio`), not a new feature.

### Functional Requirements
1. Tapping the Sivoham card on the home screen plays only the 10-minute
   Sivoham track.
2. That track loops infinitely until the user stops it; it never
   auto-advances to another track.
3. The expanded "Now Playing" screen shows only the single Sivoham track —
   no queue/"UP NEXT" strip of other tracks.
4. While the device is locked, an OS media control (notification / lock
   screen) shows this single track and lets the user play/pause/stop it,
   including dismissing it from outside the app. This requires the Android
   activity to be correctly wired to `audio_service`'s shared `FlutterEngine`
   (see §4.0) in addition to the manifest/handler changes in §4.3-4.5 — all
   four are part of satisfying this requirement, not just the latter three.
5. When playback stops — by the notification/lock-screen control, the
   expanded player's close button, the mini player's close button, or any
   other path — the home card's icon reverts to the play icon. This must be
   driven by the actual player/handler state stream, not a boolean set
   optimistically by the tap handler.
6. No regression to: the meditation timer's start/end chime sounds, the
   ringtone settings preview player, or bhajan/other meditation playback
   elsewhere in the app (All Songs, Playlist screen). This explicitly
   includes loop behavior: playing an individual song in All Songs or
   Playlist screen after the Sivoham track has played must advance normally
   through its own list, not loop on itself (see §4.1's `resetLoopMode`
   fix — this was a real leak in the first draft of this design, caught in
   review, not a hypothetical).

### Non-Functional Requirements
- The fix must not add per-frame/per-tick full-page rebuilds to `HomePage`
  (today's audio-position stream fires many times per second).
- No change to the public shape of `EnhancedAudioPlayerService` that would
  break its other call sites (`AudioProvider`, `AllSongsPage`,
  `PlaylistScreen`, `NowPlayingScreen`, `MiniAudioPlayer`, and others such
  as `ProfileScreen` that only call `.stop()`).

### Acceptance Criteria
1. Tapping the Sivoham card calls the player with a playlist containing
   exactly one `AudioModel` (the 10-min track) and `LoopMode.one`.
2. After the Sivoham track reaches the end of its duration, the native
   player (ExoPlayer on Android, `AVPlayer` on iOS) loops it directly at
   the native layer — reached via
   `EnhancedAudioPlayerService.setLoopMode(LoopMode.one)` →
   `player.setLoopMode(just_audio.LoopMode.one)`
   (`enhanced_audio_player_service.dart:357-376`) → native
   `setRepeatMode`/`onComplete` repeat handling (§2.8). The loaded item
   never reaches `ProcessingState.completed` while this mode is active, so
   the Dart-level `processingStateStream` listener's seek-to-zero/
   `nextSong()` branches (`:99-108`) are **not** what execute this loop —
   verify instead by confirming `_audioService.loopMode == LoopMode.one`
   immediately after the tap handler's `playWithLoop` call, and by
   on-device/emulator observation of gapless, uninterrupted playback across
   the 10-minute boundary with no reload/buffering blip (the documented,
   user-visible signature of the native loop path versus a reload-based
   one — see §2.8's rejected Dart-only alternative).
3. `NowPlayingScreen`'s "UP NEXT" strip does not render while this track is
   playing (`playlist.length == 1`, so its `playlist.length > 1` gate is
   false). The "`i / n`" index label is gated separately by
   `playlist.isNotEmpty` and will still show "`1 / 1`" — that is expected
   and acceptable, not a defect to fix here (see §4.1 correction).
4. `AndroidManifest.xml` declares the `audio_service` foreground-service
   permissions/service/receiver (including `android:foregroundServiceType
   ="mediaPlayback"` on the `<service>` element), `Info.plist` includes
   `audio` in `UIBackgroundModes`, and `MainActivity` inherits from
   `AudioServiceFragmentActivity` (§4.0) so the OS media control can
   actually start **and** keep working once the Activity most recently
   bound to it goes away (screen lock) — not just at first launch.
5. `MyAudioHandler` broadcasts a real `playbackState` (controls, `playing`,
   `processingState`) reacting to the underlying player, so the
   notification's buttons work and reflect true state.
6. `HomePage`'s audio listener recomputes "is the Sivoham card's track
   playing" on every `EnhancedAudioPlayerService` notification and calls
   `setState` only when that boolean changes, so the icon tracks real state
   without flooding rebuilds.
7. `flutter analyze` is clean on every touched file.
8. Tracing `meditation_timer_page.dart` and `ringtone_settings_page.dart`
   confirms neither shares the modified playlist/queue state, so their
   behavior is unchanged by inspection.
9. After the Sivoham track plays (which sets `_loopMode` to `LoopMode.one`),
   tapping an individual song in `AllSongsPage` or `PlaylistScreen` (the
   plain `playSong()` path, not `playWithLoop()`/`_playAll()`/`_shuffle()`)
   resets `_loopMode` to `LoopMode.off` before loading the new playlist, so
   that song advances to the next one on completion instead of looping on
   itself forever (§4.1's `resetLoopMode` parameter).
10. After the Sivoham track plays, tapping "Play All" or "Shuffle" in
    `AllSongsPage` still leaves `_loopMode == LoopMode.all` (not reset to
    `off`), so `NowPlayingScreen`'s repeat icon correctly shows "repeat all"
    immediately afterward — `_playAll()`/`_shuffle()` route through
    `playWithLoop()` instead of a bare `setLoopMode` + `playSong` pair
    (§4.1).
11. While the Sivoham single-track session is active, `NowPlayingScreen`'s
    repeat-toggle button is disabled (`onPressed == null`, rendered in the
    standard Flutter disabled visual state) and cannot be used to switch
    away from `LoopMode.one` (§4.1's "Effect on dependents").

### Out of Scope
- Whether "Play All"/"Shuffle" in `AllSongsPage` actually auto-advance to
  the next song when the current one reaches its *natural* end (as opposed
  to a manual next/previous tap) while `_loopMode == LoopMode.all`. §2.8
  shows this is doubtful — the native player's own repeat handling likely
  intercepts `ProcessingState.completed` before the Dart listener's
  `nextSong()` branch runs, for the same reason the Sivoham card's
  `LoopMode.one` loop works at the native layer. This is a **pre-existing**
  characteristic of how `setLoopMode()` already drives the native player
  for every mode (both methods already call `setLoopMode(LoopMode.all)`
  before this design touches them), present in production today and
  unmodified by this fix either way. Confirming it on-device and deciding
  whether "Play All"/"Shuffle" should instead stop forwarding `LoopMode.all`
  to the native player (so the Dart listener's `nextSong()` reliably fires)
  is a separate change to `AllSongsPage`'s semantics, not a dependency of
  the Sivoham card fix — flagged explicitly per round-3 review rather than
  left as the design's earlier, now-corrected claim that it already worked.
- Reclassifying "meditation start"/"meditation end" audios on the backend
  (whether they belong in category `meditation` vs `meditation_sound` is a
  content/admin data question, not a client code defect — see §2.5).
- Deleting the dead legacy `AudioPlayerService`
  (`lib/core/services/audio_player_service.dart`) or
  `AppConstants.meditationMusic` — both are proven unreferenced (§2.6) but
  removing them is a separate cleanup, not required to fix this bug.
- Writing `provideFlutterEngine`/`getCachedEngineId`/
  `shouldDestroyEngineWithHost` overrides by hand as an alternative to
  inheriting from `AudioServiceFragmentActivity` (§4.0) — both are valid
  per `audio_service`'s README, but inheriting from the plugin's base class
  is strictly less code and is the approach this design takes; hand-rolling
  the overrides is not pursued as a second option.
- Rewriting `MiniAudioPlayer`'s always-enabled prev/next buttons for
  single-track playlists — pre-existing behavior for any 1-item playlist
  app-wide, not something this report asked to change.

---

## 2. Traced call path (tap → player/handler)

**2.1 — Tile tap → service (today, buggy)**
`lib/features/home/home_page.dart`, `_buildMeditationMusic()` (~2289-2334):
```
final meditations = _audioProvider.meditations;              // line 2290
final firstMeditation = meditations.isNotEmpty ? meditations[0] : null; // 2291
...
onTap: () async {
  if (firstMeditation != null) {
    ...
    if (!isCurrentlyPlaying) {
      await _audioService.playSong(meditations, 0);          // line 2329 — BUG
    }
    if (mounted) openNowPlaying(context);                     // line 2332
  }
},
```
`_audioService` is `EnhancedAudioPlayerService` (singleton, `lib/core/services/enhanced_audio_player_service.dart`). `_audioProvider.meditations` is `List<AudioModel>` populated by `AudioProvider.fetchAllAudios()` → `AudioRepository.fetchAllAudios()` → `GET /api/audios` (`lib/core/repositories/audio_repository.dart:71-131`), client-filtered by `a.category == 'meditation'` (`lib/core/providers/audio_provider.dart:63`). **This list is live, API-sourced data, not hardcoded** — and per the user's report it currently contains 4 items (10-min, 15-min, start, end). `AppConstants.meditationMusic` (`app_constants.dart:143-145`, a 2-item hardcoded fallback) is never read by this card — confirmed by `grep` across `lib/`, its only reference is its own doc comment and `AudioProvider`'s header comment.

**2.2 — `playSong` → playlist/queue origin**
`EnhancedAudioPlayerService.playSong(songs, index)` (`enhanced_audio_player_service.dart:171-174`) calls `setPlaylist(songs, startIndex: index)` (`:111-116`), which assigns `_playlist = songs` (the full 4-item list) and `_currentIndex = 0`, then `play()`. **This is where the 4-track queue originates** — the home tile call site, exactly as hypothesized in the task brief, not the handler, not the mini player, not the expanded-player screen.

**2.3 — Why the expanded player shows 4 tracks**
`lib/features/audio/now_playing_screen.dart`:
- `final playlist = _service.playlist;` (`:110`) reads the same `_playlist` set in 2.2.
- The `UP NEXT` horizontal strip (`_buildQueueStrip`, defined at `:483`, rendered via `Flexible(child: _buildQueueStrip(playlist, idx))` gated by `if (playlist.length > 1)` at `:468`) renders every item in that 4-item list, each independently tappable via `onTap: () => _service.playSong(playlist, i)` (`:515`). This is the "player opens with 3 other audios" the user sees — an in-app UI element reading the service's playlist, **not** the OS notification/queue.
- The "`idx+1 / playlist.length`" index label (`:180-182`) is a separate element gated by `if (playlist.isNotEmpty)` — **not** `playlist.length > 1`. It shows a count (e.g. "`1 / 4`") rather than a tappable list, so it is not itself the "opens with other audios" symptom the user is describing, but it is worth noting precisely because §4.1's fix does **not** make it disappear — see the correction there.

**2.4 — Why it auto-advances instead of looping**
`EnhancedAudioPlayerService._loopMode` defaults to `LoopMode.off` and is only ever changed by `toggleLoopMode()`/`setLoopMode()`/`playWithLoop()` — none of which the home tile calls. The processing-state listener (`:99-108`):
```
_audioPlayer!.processingStateStream.listen((state) {
  if (state == ProcessingState.completed) {
    if (_loopMode == LoopMode.one) { seek(zero); play(); }
    else { nextSong(); }                      // <- taken today
  }
});
```
falls into `nextSong()` (`:225-236`), which advances `_currentIndex` through the 4-item playlist (15-min → start → end → wraps to 10-min) — exactly the reported "it opens with 4 other audios" / unwanted playlist behavior, compounding with 2.3.

**2.5 — Why "start"/"end" are even in the meditation list (cannot be fixed here)**
`lib/core/services/image_preloader_service.dart:206-230` fetches a **separate** backend category, `meditation_sound` (not `meditation`), specifically to pre-cache start/end chime files by matching `title.contains('start'|'end')`. This shows the backend's intended data model separates "guided meditation tracks" (`meditation`) from "timer chime sounds" (`meditation_sound`). Whether the 4 items the user observed are genuinely all tagged `category: 'meditation'` on the live server (a content-tagging issue) cannot be verified without backend/API access in this environment. **The design below does not depend on the backend ever fixing this** — the client always slices to exactly one track before handing anything to the player (§4.1), so regardless of how many items `category=meditation` returns, the Sivoham card can only ever queue itself.

**2.6 — Which of the two player services is live**
Only `enhanced_audio_player_service.dart` (`EnhancedAudioPlayerService`) is imported anywhere in `lib/` (`main.dart:21`, `mini_audio_player.dart:2`, `main_scaffold.dart:9`, `home_page.dart:12`, `audio_provider.dart:4`, `all_songs_page.dart:5`, `playlist_screen.dart:4`, `now_playing_screen.dart:6`, `profile_screen.dart:8`, `meditation_timer_page.dart:9`). `lib/core/services/audio_player_service.dart` (`AudioPlayerService`, the older class) has **zero** importers anywhere in `lib/` — it is dead code. Left untouched per the task's delete-nothing constraint; flagged as an optional future cleanup, out of scope here.

**2.7 — Mini player / handler mediaItem population**
`MiniAudioPlayer` (`lib/core/widgets/mini_audio_player.dart`) and `NowPlayingScreen` both hold their own `EnhancedAudioPlayerService()` reference (same singleton) and read `currentSong`/`playlist`/`isPlaying` directly — no separate queue state to keep in sync. `MyAudioHandler.setMediaItem()` (`lib/core/services/audio_handler.dart:69-78`) is called from `EnhancedAudioPlayerService._loadCurrentSong()` (`:118-170`) with the **single current song's** title/artist — the OS-level `mediaItem` was already never a 4-item queue (the handler's `queue` stream, provided by the `QueueHandler` mixin, is never populated — no `queue.add(...)` call anywhere). So the notification's `mediaItem` was already showing the right single track; the “4 other audios” the user reports is specifically the in-app `NowPlayingScreen` queue strip (§2.3), not the lock-screen notification.

**2.8 — Settling round-3's HIGH finding: does multi-track advance rely on a listener calling `nextSong()`, or a native queue? And does native loop pre-empt it?**
This was re-derived from the code in this round rather than accepted from the review's assertion, per the task's instruction.

*Is there a native queue?* No. `EnhancedAudioPlayerService._loadCurrentSong()` (`:118-170`) always loads exactly **one** file per call — `h.player.setFilePath(cached)`, `h.setUrl(url)`, or `player.setAudioSource(LockCachingAudioSource(Uri.parse(url)), preload: true)` — never `just_audio`'s `ConcatenatingAudioSource` (re-confirmed this round: zero matches for that class anywhere in `lib/`). Multi-track advance is driven entirely by one Dart-level listener, registered once in `initialize()` (`:99-108`):
```
_audioPlayer!.processingStateStream.listen((state) {
  if (state == ProcessingState.completed) {
    if (_loopMode == LoopMode.one) {
      _audioPlayer!.seek(Duration.zero);
      _audioPlayer!.play();
    } else {
      nextSong();                 // the only call site of nextSong() from natural completion
    }
  }
});
```
So: **a `processingStateStream` listener calling `nextSong()`, not a native queue** — confirmed, not assumed.

*Does native repeat pre-empt that listener?* Yes, on both platforms this app ships, verified by reading the installed `just_audio-0.9.46` package's native sources directly (not its public API docs). `EnhancedAudioPlayerService.setLoopMode()`/`toggleLoopMode()` (`:357-376`, `:338-355`) don't only set the Dart `_loopMode` field — every branch of both methods also calls `player.setLoopMode(just_audio.LoopMode.X)` on the same native `AudioPlayer`. Tracing that call:
- **Android** (`android/src/main/java/com/ryanheise/just_audio/AudioPlayer.java`): `setLoopMode` (`:1016-1017`) is `player.setRepeatMode(mode)` — ExoPlayer's own native repeat. `processingState` only flips to `ProcessingState.completed` from the `Player.STATE_ENDED` branch (`:345-348`). With ExoPlayer's native repeat active and this app's always-single-item timeline (no `ConcatenatingAudioSource`, confirmed above), `REPEAT_MODE_ONE`/`REPEAT_MODE_ALL` are indistinguishable — ExoPlayer loops the one item internally and never reaches `STATE_ENDED` for its natural end.
- **iOS** (`darwin/just_audio/Sources/just_audio/AudioPlayer.m`, re-verified this round rather than extrapolated from the Android-only finding, since this app ships iOS too — see `ios/Runner/Info.plist` in §4.4): `onComplete:` (`:738-758`) branches on `_loopMode`: `loopOne` seeks to zero (`:744-746`) and `loopAll` seeks to zero plus advances `_index` within the shuffle/play order (`:747-751`) — both return without calling `[self complete]`, the only method that sets `processingState = completed` (`:1058-1060`), reached only from the handler's final `else` (natural end, no active loop mode).

**Conclusion: once `_loopMode != LoopMode.off`, `ProcessingState.completed` never fires for the currently-loaded track's natural end on either platform — native repeat intercepts it first.** The Dart listener's `nextSong()`/seek+play branches only execute when `_loopMode == LoopMode.off` (every ordinary, non-looping `playSong()` call site — `AllSongsPage._play()`, `PlaylistScreen`'s three play paths, `NowPlayingScreen`'s queue-item tap, all unaffected by this finding) or for manual next/previous taps, which call `_loadCurrentSong()` directly and never depend on natural completion at all, on either platform.

**Chosen loop mechanism for the Sivoham track: native `LoopMode.one`, via the existing `playWithLoop()`/`setLoopMode()` path (§4.1) — not a Dart-only manual seek+play fallback.** Reasoning: (1) it's what the code already does for every loop mode today — `toggleLoopMode()`'s pre-existing user-facing repeat button already relies on this exact native call for `LoopMode.one`/`LoopMode.all`, so this isn't a new mechanism being introduced, just reusing the existing one; (2) it's documented gapless on Android/iOS/macOS (`just_audio.dart`'s own doc comment directly above `setLoopMode`), which a Dart-level `seek(zero)+play()` fallback (re-opening the decoder each cycle) would not match as closely; (3) the one safety property that actually matters here — that the Sivoham session's loop mode must never leak into a later session — is already structurally guaranteed independently of which layer (native or Dart) performs the looping: `playSong(..., resetLoopMode: true)` (the default, §4.1, used by every call site except the Sivoham card and `playWithLoop`) calls `setLoopMode(LoopMode.off)` (`:357-376`) **before** `setPlaylist()`/`_loadCurrentSong()` loads the next track — and that call sets the native player's repeat mode off too, on both platforms, before any new source is loaded. So the native repeat is explicitly turned off at its single source before the next track could ever reach its natural end, ruling out cross-session leakage regardless of which mechanism looped the previous session. A Dart-only alternative (never forward `LoopMode.one` to the native player; rely solely on the existing `seek`/`play` branch) was considered and rejected: it would require special-casing `setLoopMode()` to skip its native call only for `.one` while keeping it for `.all`/`.off`, inconsistent with how the method already behaves for the pre-existing repeat-toggle button, for no safety benefit `resetLoopMode` doesn't already provide.

**Consequence for `_playAll()`/`_shuffle()` and Acceptance Criterion 2/§4.1 — corrected, see those sections.** The design's earlier claim that "Play All"/"Shuffle" would keep auto-advancing through the list regardless of `_loopMode` (making their `resetLoopMode` fix purely cosmetic for the icon) does not hold, for the same native-repeat-pre-emption reason: once `_loopMode == LoopMode.all` (which `_playAll()`/`_shuffle()` already set in production, before this fix), natural completion of the currently-loaded song likely does not reach `ProcessingState.completed` either, so `nextSong()` is not reliably called there by natural completion. This is a **pre-existing** characteristic of how `setLoopMode()` already drives the native player for every mode — present in production today, independent of and unmodified by this fix — not a new regression this design introduces. It's recorded as an explicit Out of Scope item below rather than left as the design's earlier incorrect claim. It does not change this design's approach to the Sivoham card itself, nor the need for the `_playAll()`/`_shuffle()` → `playWithLoop()` change (still needed, for the Dart-side repeat-icon state per Acceptance Criterion 10) or the `NowPlayingScreen` repeat-toggle disable (still needed and still correctly reasoned — re-verified: with the toggle disabled, `_loopMode` stays `LoopMode.one` and native repeat handles the loop as described above; if a user could toggle it off, `toggleLoopMode()` would also turn the native repeat off, genuinely reaching `ProcessingState.completed` on the next natural end and triggering the described reload-based repeat via `nextSong()`'s `(0+1) % 1 == 0` wrap — that specific chain of reasoning in §4.1 is independently correct and needed no change).

---

## 3. Why the home card's button stays on "pause"

`HomePage._onAudioStateChanged` (`home_page.dart:368-373`):
```
void _onAudioStateChanged() {
  // Do NOT rebuild the entire home page on audio state changes.
  // MiniAudioPlayer is its own widget that listens independently.
  // HomePage only needs to rebuild if audio affects a visible home element.
}
```
This is a deliberate no-op, written for a time when no home-screen element depended on live playback state — but `_buildMeditationMusic()`'s icon/border *does* depend on it (`currentSong.id == firstMeditation.id && _audioService.isPlaying`, `home_page.dart:2306-2310, 2352-2359, 2378-2389`). Because this listener never calls `setState`, the icon only reflects `EnhancedAudioPlayerService`'s state at whatever moment `HomePage` last rebuilt for an *unrelated* reason (`_onAudioProviderChanged` on data load, quote/event/gathering loads, language change). The tap handler itself (2.1) also never calls `setState` after `playSong`/`openNowPlaying`. Net effect: the icon is not wired to the real playback-state stream at all — it is whatever stale value happened to be computed at the last incidental rebuild, which is exactly the "stays on pause after closing" symptom. The comment's premise (no visible home element depends on audio state) is the actual defect; the fix is to make this listener's own responsibility match reality.

---

## 4. Fix design

### 4.0 — `MainActivity` is not wired to `audio_service`'s shared `FlutterEngine`
File: `android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt`.

Verified: `MainActivity.kt:26` is `class MainActivity : FlutterActivity()`, overriding only `configureFlutterEngine` (for the app's own `SECURITY_CHANNEL`/`RINGTONE_CHANNEL`/`WALLPAPER_CHANNEL` method channels — `:129-133`). `audio_service` 0.18.18's README ("Custom Android activity" section) is unconditional: an app using its own custom activity (as this app does, for the method channels above) "must also include some code to link to audio_service's shared `FlutterEngine`," either by inheriting from `AudioServiceActivity`/`AudioServiceFragmentActivity`, or by hand-writing `provideFlutterEngine`/`getCachedEngineId`/`shouldDestroyEngineWithHost`. Nothing in `MainActivity.kt` does either today. Without this, the background `AudioService` may not share the Activity's `FlutterEngine` the way the plugin expects, which is exactly the lock-screen scenario (Activity goes to the background, `AudioService` must keep running and stay bound to the same engine) that Functional Requirement 4 depends on — this is a blocking dependency of that requirement, not an optional hardening step, so it is in scope for this fix (superseding the previous draft's decision to leave it out of scope).

**Fix**: change the base class to inherit from the plugin's own base class, which keeps every existing override unchanged. This also removes the now-unused `import io.flutter.embedding.android.FlutterActivity` (`MainActivity.kt:20`) — once the base class is `AudioServiceFragmentActivity`, that import has no remaining reference and Android Studio/Kotlin lint flags it as dead:
```kotlin
// remove: import io.flutter.embedding.android.FlutterActivity
import com.ryanheise.audioservice.AudioServiceFragmentActivity

class MainActivity : AudioServiceFragmentActivity() {
    // ... every existing member (configureFlutterEngine, the three
    // setup*Channel methods, onCreate/onResume, all ringtone/wallpaper/
    // secure-mode helpers) is unchanged — only the base class changes.
```
`AudioServiceFragmentActivity` extends `FlutterFragmentActivity` (not `FlutterActivity`), which is itself a drop-in replacement in the `io.flutter.embedding.android` package for apps that don't use native fragments elsewhere — this app's `MainActivity.kt` has no competing fragment usage, so there's no conflict. `configureFlutterEngine(flutterEngine: FlutterEngine)` is declared `open` on both `FlutterActivity` and `FlutterFragmentActivity`, so overriding it continues to work unchanged. This is the smaller of the two options the plugin documents (inherit vs. hand-roll three lifecycle overrides) and needs no new imports beyond the one shown, so it is chosen over hand-rolling `provideFlutterEngine`/`getCachedEngineId`/`shouldDestroyEngineWithHost` directly.

Edge case: `AudioServiceFragmentActivity`'s shared-engine behavior means the Flutter engine used by `MainActivity` is cached and potentially reused across the app's lifecycle (the same mechanism `audio_service` uses to let the background service keep driving UI-adjacent state). This does not change `OneSignal`'s notification channel setup (`createSksNotificationChannel()`, called from `onCreate`, which still runs once per Activity creation) or the method channels (each is re-registered in `configureFlutterEngine`, which still fires once per engine attach) — both are orthogonal to which `FlutterActivity` subclass hosts them.

### 4.1 — Single-track, infinite-loop playback
File: `lib/features/home/home_page.dart`.

Add an import for `AudioModel` (needed for the extracted getter's return type):
```dart
import '../../core/models/audio_model.dart';
```

Add a getter next to the other service fields (near line 69-72), so both the
tap handler and the new listener (§4.2) share one definition of "the Sivoham
track":
```dart
AudioModel? get _firstMeditation {
  final meditations = _audioProvider.meditations;
  return meditations.isNotEmpty ? meditations.first : null;
}
```
This preserves today's existing, user-confirmed-correct selection rule
(`meditations[0]` is already the 10-min track in production) — only the
*consumption* of that selection changes, not the selection logic itself.
Hardening the selection to match by filename/title instead of trusting
backend order is a reasonable future improvement but is out of scope (§
Out of Scope) since the bug report confirms index 0 already resolves
correctly today.

In `_buildMeditationMusic()` (`:2289`), replace the local recomputation with
the getter, and change the play call:
```dart
Widget _buildMeditationMusic() {
  final firstMeditation = _firstMeditation;
  ...
        onTap: () async {
          if (firstMeditation != null) {
            final currentSong = _audioService.currentSong;
            final bool isCurrentlyPlaying = currentSong != null &&
                currentSong.id == firstMeditation.id &&
                _audioService.isPlaying;

            if (!isCurrentlyPlaying) {
              // Single-item playlist + native LoopMode.one: the expanded
              // player's queue strip only renders for playlist.length > 1
              // (now_playing_screen.dart:468). The loop itself happens at
              // the native player layer (ExoPlayer/AVPlayer repeat, wired
              // by setLoopMode -> player.setLoopMode(just_audio.LoopMode.one),
              // enhanced_audio_player_service.dart:357-376) — the loaded
              // item never reaches ProcessingState.completed while loop
              // mode is non-off, so the Dart-level processingStateStream
              // listener (:99-108) is not what executes this loop; see
              // §2.8 for the full settlement of this question.
              await _audioService.playWithLoop(
                [firstMeditation],
                0,
                loopMode: LoopMode.one,
              );
            }
            if (mounted) openNowPlaying(context);
          }
        },
```
`playWithLoop` already exists (`enhanced_audio_player_service.dart:377-380`)
and does `setLoopMode(mode); playSong(songs, index);`. `LoopMode` is already
in scope (defined in `enhanced_audio_player_service.dart`, already imported
at `home_page.dart:12`).

**This alone is not sufficient — it leaks `LoopMode.one` into every later,
unrelated playback session.** `_loopMode` is one field on the
`EnhancedAudioPlayerService` *singleton*, shared by every screen that plays
audio through it (`AllSongsPage`, `PlaylistScreen`, `NowPlayingScreen`'s
queue strip). `setLoopMode` persists until something else calls
`setLoopMode`/`toggleLoopMode` again, and the ordinary `playSong()` path
used by `AllSongsPage._play()` (`all_songs_page.dart:105`), all three of
`PlaylistScreen`'s play paths
(`lib/features/audio/playlist_screen.dart:103, 215, 224`), and
`NowPlayingScreen`'s queue-item tap (`now_playing_screen.dart:515`) never
resets it. So after playing the Sivoham card, `_loopMode` stays
`LoopMode.one`; the next individual bhajan tapped in All Songs or Playlist
screen hits the `ProcessingState.completed` branch at
`enhanced_audio_player_service.dart:101-102` and loops on itself forever
instead of advancing — a direct regression against Functional Requirement 6
and Acceptance Criterion 9. This needs a small, additive service change
(the one place in this design that touches
`enhanced_audio_player_service.dart`): give `playSong` an opt-out default
reset, so the leak is closed at its single source instead of depending on
every current and future call site remembering to reset it themselves:
```dart
Future<void> playSong(List<AudioModel> songs, int index,
    {bool resetLoopMode = true}) async {
  if (resetLoopMode && _loopMode != LoopMode.off) {
    await setLoopMode(LoopMode.off);
  }
  await setPlaylist(songs, startIndex: index);
  await play();
}

Future<void> playWithLoop(List<AudioModel> songs, int index,
    {LoopMode loopMode = LoopMode.all}) async {
  await setLoopMode(loopMode);
  await playSong(songs, index, resetLoopMode: false);
}
```
`resetLoopMode` is a new optional named parameter defaulting to `true`. For
the plain, no-loop-intended call sites this makes today's implicit
behavior explicit and self-maintaining: `all_songs_page.dart`'s `_play()`
(line 105), and `lib/features/audio/playlist_screen.dart`'s three play
paths (lines 103, 215, 224) all call `playSong(songs, index)` with no
third argument and never
touch `_loopMode` themselves, so after this change they continue to reset
to `LoopMode.off` on every call, regardless of what played before them —
unchanged behavior, just now guaranteed. `now_playing_screen.dart`'s
queue-item tap (`:515`, `onTap: () => _service.playSong(playlist, i)`)
behaves the same way: unchanged.

**`all_songs_page.dart`'s `_playAll()` and `_shuffle()` are a different
case and must be updated in this same change (review-caught; the first
draft of this design missed them).** Verified by reading the file: both
methods call `setLoopMode(LoopMode.all)` immediately before `playSong()`,
specifically so `_loopMode` stays `LoopMode.all` for that session —
`NowPlayingScreen`'s repeat icon (`:375-391`) depends on this to render
"repeat all" (saffron, correct tooltip) after the user taps "Play All" or
"Shuffle". Unlike the other call sites above, these two *do* set
`_loopMode` away from `off` themselves, one line before calling
`playSong()`. With `resetLoopMode` defaulting to `true`, the plain
`playSong(_songs, 0)` / `playSong(shuffled, 0)` calls in these two methods
would immediately undo their own preceding `setLoopMode(LoopMode.all)`
call, leaving `_loopMode == off` right after the user explicitly chose
"Play All"/"Shuffle" — a real regression in the repeat icon's displayed
state. **Correction (round 3 review, settled in §2.8):** an earlier draft
of this paragraph additionally claimed the regression was icon-only
because "the audio itself would still cycle through the list either way,
since `nextSong()` wraps unconditionally via modulo regardless of
`_loopMode`." That claim does not hold — §2.8 traces `just_audio`'s native
Android/iOS sources and shows that once `_loopMode != LoopMode.off`, the
native player's own repeat handling intercepts the track's natural end
before the Dart `nextSong()` branch is ever reached, so auto-advance on
natural completion is not actually guaranteed for `LoopMode.all` either.
That is a pre-existing characteristic of how `setLoopMode()` already
drives the native player for every mode, present in production before
this fix and independent of it (see Out of Scope) — it does not change
what this paragraph is actually fixing here, which is the Dart-side
`_loopMode` field (and therefore the repeat icon/tooltip) being correct
after "Play All"/"Shuffle," per Acceptance Criterion 10. Both methods are
fixed in place to route through `playWithLoop()` instead of duplicating
the `setLoopMode`+`playSong` pair, which also removes the duplication:
```dart
Future<void> _playAll() async {
  if (_songs.isEmpty) return;
  if (mounted) _openPlayer();
  await _service.playWithLoop(_songs, 0); // defaults to LoopMode.all
}

Future<void> _shuffle() async {
  if (_songs.isEmpty) return;
  final shuffled = List<AudioModel>.from(_songs)..shuffle();
  if (mounted) _openPlayer();
  await _service.playWithLoop(shuffled, 0); // defaults to LoopMode.all
}
```
`lib/features/songs/all_songs_page.dart` is therefore added to this
design's change set (it was absent from both the "files changed" sections
and §4.6's "files NOT changed" list in the prior draft, even though this
`playSong()` signature change affects it).

This keeps the Non-Functional Requirement ("no change to
`EnhancedAudioPlayerService`'s public shape that would break its other
call sites") intact — `resetLoopMode` is a new optional parameter, not a
signature-breaking change, and every existing call site either compiles
and behaves identically (the `off`-intended ones) or is updated in this
same change set to keep its intended loop behavior (`_playAll`/`_shuffle`).

Effect on dependents (verified by re-reading each):
- `NowPlayingScreen`: `playlist.length` is now `1` → the "UP NEXT" strip
  doesn't render (`if (playlist.length > 1)`, `:468`); prev/next buttons
  disable themselves (`_service.playlist.length > 1 ? ... : null`,
  `:399-400, 453-454`). The "`i/n`" index label (`:180-182`) is gated by
  `if (playlist.isNotEmpty)`, not `playlist.length > 1` — it will still
  render, showing "`1 / 1`" instead of disappearing. This is cosmetic, not
  a functional regression (it correctly reflects "track 1 of 1"), and the
  user's report never mentioned this label — only the queue strip and
  auto-advance. Left as-is rather than widening scope to also change this
  gate; see Acceptance Criterion 3 below, corrected to match.

  **The repeat-toggle button needs a code change here (review-caught; the
  first draft left it unaddressed).** Unlike the "UP NEXT" strip and
  prev/next buttons, the loop-toggle `IconButton` (`:375-391`,
  `onPressed: () => _service.toggleLoopMode()`) is not gated on
  `playlist.length` at all — it stays visible and tappable during the
  Sivoham single-track session. Tapping it calls `toggleLoopMode()`
  (`enhanced_audio_player_service.dart:338-353`), flipping `_loopMode` from
  `LoopMode.one` to `LoopMode.off`. Acceptance Criterion 2 depends on the
  `ProcessingState.completed` listener's `_loopMode == LoopMode.one` branch
  (instant seek-to-zero + `play()`, no reload); with the mode flipped to
  `off`, completion instead falls into `nextSong()`, which — because the
  playlist still has exactly one item — wraps via `(0+1) % 1 == 0` and
  reloads/replays the same track. Playback never actually stops (it still
  never leaves the one track), but the seamless instant loop silently
  degrades to a reload-based repeat (a brief buffering/reload gap each
  cycle) and the icon state no longer matches Functional Requirement 3's
  "shows only the single Sivoham track" intent — there is no reason to let
  the user touch loop mode at all during a session that is defined to be
  exactly one track. Chosen fix: disable the button for single-track
  sessions, mirroring the existing prev/next disable pattern exactly:
  ```dart
  IconButton(
    icon: Icon(
      _service.loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
      color: _service.playlist.length > 1 && _service.loopMode != LoopMode.off
          ? AppTheme.saffron
          : Colors.white54,
      size: 24,
    ),
    tooltip: _service.playlist.length <= 1
        ? 'Repeat (unavailable for single track)'
        : _service.loopMode == LoopMode.one
            ? 'Repeat one song'
            : _service.loopMode == LoopMode.all
                ? 'Repeat all songs'
                : 'Repeat off',
    onPressed: _service.playlist.length > 1
        ? () => _service.toggleLoopMode()
        : null,
  ),
  ```
  `IconButton.onPressed == null` already renders in Flutter's standard
  disabled visual state (reduced opacity, no ripple/tap feedback) with no
  extra styling needed, consistent with how `_CtrlBtn`'s `onTap: null`
  already disables prev/next in this same screen. This adds
  `now_playing_screen.dart` to this design's change set — it is no longer
  "no change needed," correcting §4.6 and the earlier (incorrect) framing
  that nothing here required a code change.
- `MiniAudioPlayer`: unaffected — it only reads `currentSong`/`isPlaying`.
  Its prev/next buttons remain unconditionally tappable; with a 1-item
  playlist they just restart the same track (pre-existing behavior for any
  single-song playback elsewhere in the app, e.g. `AllSongsPage`; not part
  of this report). It has no loop-toggle control at all, so it needs no
  equivalent fix.
- Completion handling: `_loopMode == LoopMode.one` is now true, so
  `enhanced_audio_player_service.dart:101-102` seeks to zero and replays
  instead of calling `nextSong()` — infinite loop, never auto-advances
  (as long as the user hasn't disabled-away the loop toggle above, which
  is exactly why it's disabled rather than left enabled-but-ignored).

### 4.2 — Home card icon driven by real playback state
File: `lib/features/home/home_page.dart`.

Add a field alongside the other audio fields (~line 72):
```dart
bool _isSivohamCardPlaying = false;
```

Replace the no-op listener (`:368-373`):
```dart
void _onAudioStateChanged() {
  // The Sivoham-chanting card's play/pause icon (_buildMeditationMusic) is
  // the one home-screen element that depends on live playback state — this
  // gate recomputes it on every EnhancedAudioPlayerService notification
  // (fired many times/sec while playing, e.g. on every position tick) and
  // only calls setState when the card's own state actually flips, so the
  // icon tracks the real player/handler stream instead of a value frozen
  // at whatever unrelated rebuild last ran. Mirrors the _hadAudio-change
  // guard MainScaffold already uses for the same reason
  // (main_scaffold.dart:62-71).
  final firstMeditation = _firstMeditation;
  final isPlayingNow = firstMeditation != null &&
      _audioService.currentSong?.id == firstMeditation.id &&
      _audioService.isPlaying;
  if (isPlayingNow != _isSivohamCardPlaying) {
    _isSivohamCardPlaying = isPlayingNow;
    if (mounted) setState(() {});
  }
}
```
No change to `_buildMeditationMusic()`'s existing inline icon/border
computation — it already derives the same condition directly from
`_audioService` on every build, which is correct; this fix only ensures a
build is actually triggered when that condition changes via any path: tap
handler's own `play()`, the expanded player's pause/play button, the mini
player's pause/play/close, the notification's controls, or `stop()` clearing
`currentSong` to `null`. All of those call into the same
`EnhancedAudioPlayerService` singleton and all funnel through its
`notifyListeners()` (every setter path already calls it — `play()`:177-191,
`pause()`:193-206, `stop()`:208-223), so this one listener covers every stop
path required by Acceptance Criterion 6/requirement 5, including closing the
OS notification (via `MyAudioHandler.stop()` → `_player.stop()` →
`EnhancedAudioPlayerService`'s own `playerStateStream`/`processingStateStream`
listeners → `notifyListeners()`).

### 4.3 — OS media control cannot currently start (Android)
File: `android/app/src/main/AndroidManifest.xml`.

The app's manifest is missing the permissions/components `audio_service`
requires (confirmed against the plugin's own documented setup steps and its
example manifest at
`~/.pub-cache/hosted/pub.dev/audio_service-0.18.18/README.md` "Android
setup" / `example/android/app/src/main/AndroidManifest.xml` — the plugin's
own `android/src/main/AndroidManifest.xml` is empty, so none of this is
auto-merged):
- `android.permission.FOREGROUND_SERVICE` — missing.
- `android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK` — missing (required
  since `targetSdk = flutter.targetSdkVersion`, which is ≥34 on any current
  Flutter release; `android/app/build.gradle.kts:62`).
- `<service android:name="com.ryanheise.audioservice.AudioService" .../>`
  with a `MediaBrowserService` intent-filter — missing entirely. Without
  this, Android cannot start the component `AudioService.init()` tries to
  bind/start as a foreground service.
- `<receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver" .../>`
  with a `MEDIA_BUTTON` intent-filter — missing; this is what lets headset/
  Bluetooth/lock-screen hardware buttons reach the handler.
- `android:foregroundServiceType="mediaPlayback"` on the `<service>` element
  itself — easy to drop if copied from memory instead of the plugin's exact
  example, and required on API 31+ (enforced more strictly on 34, which this
  app targets per `build.gradle.kts:62`): a foreground service of type media
  playback started without a declared `foregroundServiceType` throws
  `MissingForegroundServiceTypeException` at start time. Called out
  explicitly here, not left to "read the README," per review feedback.

`android.permission.WAKE_LOCK` is already present (`AndroidManifest.xml`
line ~24, shared with `wakelock_plus`), so that one requirement is already
satisfied.

**Fix**: add the following, verified verbatim against the plugin's own
`example/android/app/src/main/AndroidManifest.xml`
(`~/.pub-cache/hosted/pub.dev/audio_service-0.18.18/example/...`), to
`android/app/src/main/AndroidManifest.xml`. The two `<uses-permission>`
elements go alongside the existing permission block (e.g. after the
`WAKE_LOCK` line); the `<service>` and `<receiver>` go inside the existing
`<application>` block, after the `<activity>` entry and before the
`flutter_local_notifications` receivers:
```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>
```
```xml
<service
    android:name="com.ryanheise.audioservice.AudioService"
    android:foregroundServiceType="mediaPlayback"
    android:exported="true"
    tools:ignore="Instantiatable">
    <intent-filter>
        <action android:name="android.media.browse.MediaBrowserService"/>
    </intent-filter>
</service>
<receiver
    android:name="com.ryanheise.audioservice.MediaButtonReceiver"
    android:exported="true"
    tools:ignore="Instantiatable">
    <intent-filter>
        <action android:name="android.intent.action.MEDIA_BUTTON"/>
    </intent-filter>
</receiver>
```
This is additive only — no existing `<activity>`, `<receiver>`, or
`<meta-data>` entry is removed or reordered, so OneSignal, the
wallpaper-rotation receiver, and the boot receivers are unaffected. Note
this app keeps its own `.MainActivity` (not
`com.ryanheise.audioservice.AudioServiceActivity`, which is only what the
plugin's *standalone example app* uses as its launcher activity) — §4.0's
fix is what makes `.MainActivity` itself capable of hosting the shared
engine, so the `<activity>` block in this app's manifest does not need to
change, only gains the sibling `<service>`/`<receiver>` elements shown
above.

### 4.4 — OS media control cannot currently start (iOS)
File: `ios/Runner/Info.plist`.

`UIBackgroundModes` currently contains only `remote-notification`. Per
`audio_service`'s iOS setup instructions, `audio` must also be present for
the app to keep playing (and keep its Control Center/lock-screen media
control alive) once backgrounded/locked.

**Fix**: change
```xml
<key>UIBackgroundModes</key>
<array>
  <string>remote-notification</string>
</array>
```
to
```xml
<key>UIBackgroundModes</key>
<array>
  <string>remote-notification</string>
  <string>audio</string>
</array>
```

### 4.5 — Handler never broadcasts playback state
File: `lib/core/services/audio_handler.dart`.

Even once 4.3/4.4 let the service/session exist, `MyAudioHandler` never
calls `playbackState.add(...)`. `BaseAudioHandler`'s default
`PlaybackState()` has `controls: []` and `playing: false` and is never
updated — so the notification, once it can exist at all, would show no
usable play/pause/stop buttons and would never reflect real `playing`/
`processingState`. This is the same class of bug as §3 (UI not wired to the
real stream), at the native-bridge layer instead of the Flutter-widget
layer.

**Fix**: have `MyAudioHandler` subscribe to `_player.playbackEventStream` and
broadcast a `PlaybackState` on every event, following the plugin's own
documented integration pattern:
```dart
MyAudioHandler._internal() {
  _player.playbackEventStream.listen(_broadcastState, onError: (Object e, StackTrace st) {
    if (kDebugMode) print('playbackEventStream error: $e');
  });
}

void _broadcastState(PlaybackEvent event) {
  final playing = _player.playing;
  playbackState.add(playbackState.value.copyWith(
    controls: [
      playing ? MediaControl.pause : MediaControl.play,
      MediaControl.stop,
    ],
    systemActions: const {MediaAction.seek},
    androidCompactActionIndices: const [0, 1],
    processingState: const {
      ProcessingState.idle: AudioProcessingState.idle,
      ProcessingState.loading: AudioProcessingState.loading,
      ProcessingState.buffering: AudioProcessingState.buffering,
      ProcessingState.ready: AudioProcessingState.ready,
      ProcessingState.completed: AudioProcessingState.completed,
    }[_player.processingState]!,
    playing: playing,
    updatePosition: _player.position,
    bufferedPosition: _player.bufferedPosition,
    speed: _player.speed,
  ));
}
```
`stop()` should additionally set `processingState: AudioProcessingState.idle` so the
plugin tears the foreground service/notification down:
```dart
@override
Future<void> stop() async {
  await _player.stop();
  playbackState.add(playbackState.value.copyWith(
    processingState: AudioProcessingState.idle,
    playing: false,
  ));
}
```
This directly satisfies Acceptance Criterion 5 and requirement 4's "play/
pause/stop" control, and ensures dismissing the notification (which the
plugin wires to call the handler's stop path once `controls` legitimately
contains `MediaControl.stop`) flows back into
`EnhancedAudioPlayerService`'s own stream listeners → `notifyListeners()` →
the §4.2 fix → the home card icon.

### 4.6 — Files NOT changed, and why
(Note: an earlier draft of this section listed
`enhanced_audio_player_service.dart` and `MainActivity.kt` as unchanged —
both are now changed, per §4.0 and §4.1's `resetLoopMode` fix respectively,
following review. A second review pass additionally moved
`lib/features/songs/all_songs_page.dart` and
`lib/features/audio/now_playing_screen.dart` out of this list: the former
needs its `_playAll()`/`_shuffle()` updated so `resetLoopMode` doesn't undo
their own `setLoopMode(LoopMode.all)` call, and the latter needs its
repeat-toggle button gated off for single-track sessions (see §4.1's
"Effect on dependents" for both). They are therefore removed from this
"not changed" list; see §4.0/§4.1 for what changes and why.)
- `lib/core/widgets/mini_audio_player.dart`,
  `lib/core/widgets/main_scaffold.dart` — no change. Both already read
  `EnhancedAudioPlayerService`'s live state directly (no cached/local
  booleans), so once the service's playlist is correctly a single item
  (4.1) and the handler broadcasts real state (4.5), their existing render
  logic produces the correct UI without modification. `MainScaffold`'s own
  `_onAudioStateChanged` (`:59-66`) was already the correct pattern this
  design copies into `HomePage`.
- `lib/features/meditation/meditation_timer_page.dart` — no change. It owns
  two standalone `AudioPlayer` instances (`_startPlayer`/`_endPlayer`,
  playing local assets `Meditation_start.mp3`/`Meditation_end.mp3`) and only
  *reads* `EnhancedAudioPlayerService().isPlaying` to pause the global
  player while the timer runs (`:207-211`) — it never touches `_playlist`,
  `_loopMode`, or the handler. None of the §4.1/4.2/4.5 changes alter that
  interaction.
- `lib/features/settings/ringtone_settings_page.dart` — no change. Its
  preview player is its own standalone `AudioPlayer` (`:47`), playing
  `assets/audio/Sivoham_ringtone.mp3` directly via `setAudioSource`/`play`,
  entirely independent of `EnhancedAudioPlayerService`/`MyAudioHandler`.
- `lib/core/constants/app_constants.dart`,
  `lib/core/services/audio_player_service.dart` — no change (dead/legacy,
  see §2.6; out of scope to delete per task constraints).

---

## 5. Edge cases

- **`_audioProvider.meditations` is empty on first paint** (API still
  loading / offline with no persisted cache): `_firstMeditation` returns
  `null`, the tap handler's outer `if (firstMeditation != null)` guard
  already short-circuits (unchanged behavior) — card is inert until data
  loads, then `_onAudioProviderChanged` (`:374-377`, unchanged) triggers a
  rebuild and the card becomes tappable.
- **User backgrounds the app mid-playback, then resumes**: `_onAudioStateChanged`
  only fires on `EnhancedAudioPlayerService.notifyListeners()`, which keeps
  firing as the underlying streams tick regardless of `HomePage`'s
  lifecycle state, since the service is a singleton independent of this
  particular `State`. No special handling needed.
- **User taps the Sivoham card again while it's already playing**: the
  existing `isCurrentlyPlaying` check (unchanged) skips the redundant
  `playWithLoop` call and just calls `openNowPlaying(context)` — avoids
  restarting the loop from zero on a second tap.
- **Backend's `meditation` category returns zero or one item** (if content
  admins ever fix the tagging per §2.5): `_firstMeditation` still resolves
  correctly (`meditations.first`), and `[firstMeditation]` is still a
  valid 1-item list — the fix has no dependency on the category containing
  exactly 4 items today.
- **Android 12+ "cannot restart a foreground service from the background"**
  (`ForegroundServiceStartNotAllowedException`): the existing
  `AudioServiceConfig(androidStopForegroundOnPause: true, ...)`
  (`main.dart:173`) is the documented trade-off the plugin's README calls
  out for this exact exception; keeping it as-is (not changing to `false`)
  matches current behavior and is not part of the reported bug — noted here
  only so it isn't mistaken for an oversight.
- **Dismissing the notification while paused vs. playing**: both should
  reach `MyAudioHandler.stop()` once 4.3-4.5 are in place, since
  `androidNotificationOngoing: false` already allows the notification to be
  swiped away in either state.

## 6. Regression risks

| Area | Risk | Mitigation / why it's safe |
|---|---|---|
| Bhajans / All Songs / Playlist screen | (a) Could break if they relied on the home tile ever pre-loading a multi-item playlist; (b) could break via the shared `_loopMode` field left at `LoopMode.one` after the Sivoham card plays; (c) could break "Play All"/"Shuffle"'s own repeat-all state via the new `resetLoopMode` default | (a) They each call their own `playSong(fullList, index)` with their *own* full list (`all_songs_page.dart`, `lib/features/audio/playlist_screen.dart`) — independent of the home tile's call, unaffected by §4.1's playlist change. (b) **Was a real, review-caught leak, not a hypothetical** — §4.1's `resetLoopMode` default on `playSong()` closes it: every one of these screens' existing calls resets `_loopMode` to `LoopMode.off` before loading its own playlist, so a bhajan played after the Sivoham track advances normally instead of looping on itself. (c) **Also review-caught, second pass** — `_playAll()`/`_shuffle()` deliberately call `setLoopMode(LoopMode.all)` immediately before `playSong()` so the repeat-all icon state persists; left as plain `playSong()` calls, the new default would have undone that one line later. Fixed by routing both through `playWithLoop()` (§4.1), which already passes `resetLoopMode: false` internally. |
| `NowPlayingScreen`'s repeat-toggle button during the Sivoham session | User could tap repeat-toggle to flip `_loopMode` away from `.one`, degrading the seamless loop to a reload-based repeat and desyncing the icon from Functional Requirement 3's "single track" intent | Disabled (`onPressed: null`) whenever `playlist.length <= 1` (§4.1), mirroring the existing prev/next disable pattern — the button is only reachable (and only has its original behavior) for genuine multi-track sessions (All Songs, Playlist screen), which is unaffected by this gate since those always have `playlist.length > 1`. |
| Meditation timer start/end chimes | Could break if they shared `_loopMode`/`_playlist` | They use separate `AudioPlayer()` instances, never touch `EnhancedAudioPlayerService` state except reading `isPlaying` to pause it (§4.6) — unaffected. |
| Ringtone preview | Could break if it routed through the shared handler | It's a fully standalone `AudioPlayer`, never references `EnhancedAudioPlayerService` or `MyAudioHandler` — unaffected. |
| OneSignal / wallpaper-rotation / boot receivers (Android manifest) | Adding new `<service>`/`<receiver>`/permissions could conflict | Changes in §4.3 are additive elements with fully-qualified plugin class names (`com.ryanheise.audioservice.*`), not touching any existing `<activity>`/`<receiver>`/`<meta-data>` — no name collisions. |
| iOS background modes | Adding `audio` could change app-store review background-mode justification | `audio` is the documented, narrowly-scoped mode for "plays audio in background"; it doesn't grant any additional capability beyond what this feature already needs. |
| Perf: `HomePage` rebuild frequency | §4.2's listener could still over-rebuild if the boolean check is wrong | Guarded by an explicit equality check against a cached field (`_isSivohamCardPlaying`), mirroring the already-shipped `MainScaffold._hadAudio` pattern — same proven technique, not a novel one. |
| `MainActivity`'s other method channels (security/ringtone/wallpaper) and OneSignal's native setup | Changing the base class to `AudioServiceFragmentActivity` (§4.0) could disturb `configureFlutterEngine`, `onCreate`'s notification-channel setup, or lifecycle timing | `AudioServiceFragmentActivity` only overrides `provideFlutterEngine`/`onCreate`/`getCachedEngineId`/`shouldDestroyEngineWithHost`/`getInitialRoute`/`shouldHandleDeeplinking` — `configureFlutterEngine` is untouched by the plugin's base class and remains `MainActivity`'s own override; `onCreate` is still called via `super.onCreate()` in the existing override, now one level deeper in the chain but still invoked exactly once per Activity creation, same as today. |

## 7. What cannot be runtime-verified here

No emulator/device is available in this environment, so the following are
traced/reasoned from source and plugin documentation, not observed running:
- Whether `AudioService.init()` currently throws/no-ops at runtime given the
  missing manifest entries (§4.3), versus degrading silently to the
  `_audioPlayer = AudioPlayer()` fallback path in
  `EnhancedAudioPlayerService.initialize()` (`:77-85`) — either way the
  manifest entries are required per the plugin's own setup docs, so the fix
  stands regardless of which failure mode is occurring today.
- Whether `audio_service`'s native Android code auto-wires a swiped-away
  notification's delete-intent to the handler's `stop()` when `controls`
  contains `MediaControl.stop` (standard, documented plugin behavior, not
  independently inspectable without the plugin's Android/Kotlin source or a
  running device).
- Whether inheriting from `AudioServiceFragmentActivity` (§4.0) is, on an
  actual device, sufficient on its own (together with §4.3-4.5) to make the
  lock-screen/notification control appear and survive the Activity
  backgrounding that happens on screen lock. §4.0 is applying the plugin's
  own documented, unconditional requirement, and is no longer left
  unchanged as the first draft had it — but like §4.3-4.5, its on-device
  effect still cannot be observed without a running device/emulator in
  this environment. The recommended on-device smoke test is unchanged: lock
  the screen while the Sivoham track is playing and confirm the
  notification appears and its controls work.
- Exact on-device appearance/behavior of the Android notification and iOS
  Control Center widget after §4.3-4.5 — only buildable/traceable via
  `flutter analyze` and manual code reasoning in this environment.

## 8. Testability

- **Unit-testable**: `EnhancedAudioPlayerService.playWithLoop`/`setLoopMode`/
  the new `playSong(..., resetLoopMode: ...)` parameter already have clear,
  synchronous-shaped async APIs that could be unit tested with a fake/mock
  `just_audio` player if such tests are added later (none exist today for
  this service) — the specific regression cases worth covering:
  `playWithLoop([a], 0, loopMode: LoopMode.one)` followed by
  `playSong([b, c], 0)` should leave `loopMode == LoopMode.off`; and
  `playWithLoop([a, b], 0, loopMode: LoopMode.all)` (what `_playAll()`/
  `_shuffle()` now call) should leave `loopMode == LoopMode.all`, not `off`
  — the exact case the first design draft got wrong (§4.1). `HomePage`'s
  new `_firstMeditation` getter and the boolean-gating logic in
  `_onAudioStateChanged` are pure enough to cover with a widget test that
  pumps a fake `AudioProvider`/`EnhancedAudioPlayerService` state and
  asserts `setState`/icon changes only on actual transitions. The
  repeat-toggle button's `onPressed == null` gating in `NowPlayingScreen`
  is a pure function of `_service.playlist.length` and is coverable the
  same way (pump a 1-item vs. 2-item playlist, assert tappability).
- **Integration/manual-only**: the OS notification/lock-screen appearance
  and button wiring (§4.3-4.5) fundamentally require a real device/emulator
  with the screen lockable — not unit-testable, and not available in this
  environment (§7). The recommended manual check post-implementation: play
  the Sivoham track, lock the screen, confirm the notification/lock-screen
  control shows one track with working play/pause/stop, dismiss it, unlock,
  and confirm the home card shows the play icon.
- **Static verification performed here**: `flutter analyze` should be run
  on every touched file after implementation
  (`home_page.dart`, `audio_handler.dart`,
  `AndroidManifest.xml`/`Info.plist` are not analyzable by `flutter
  analyze` but should be diffed by eye against the plugin's documented
  snippets) as the acceptance gate given no device is available.

## 9. Self-check pass (citation spot-check against the code)

No `design-review.json` existed, so this was a re-read-and-verify pass over
the design produced by the previous step, checked against the working tree
at the pinned base commit (`73a57f9d1d0022fdf2d7bee524fbb1bde514c92d`; `git
diff --stat` against it shows only unrelated changes in `lib/main.dart`
further down the file and `MainActivity.kt`, neither overlapping the lines
cited below). Findings and fixes:

- Several `enhanced_audio_player_service.dart` line citations were off by
  5-12 lines (`setPlaylist`, `_loadCurrentSong`, `playSong`, the
  processing-state listener, `nextSong`) — corrected to the real line
  numbers (§2.2, §2.4).
- `playWithLoop` was cited as `:327-331`, which is actually
  `clearSongCache`/`clearAllCache`; the real method is at `:377-380` —
  corrected (§2.2, §4.1).
- `now_playing_screen.dart` citations for the `UP NEXT` strip gate/body and
  the `playSong` queue-item `onTap` were off by ~90-130 lines (`:342`→`:468`
  for the gate, `_buildQueueStrip` body `:483` not `:342-470`, `onTap`
  `:421`→`:515`); prev/next button gates were off by ~90 lines
  (`:306-313, 321-328` → `:399-400, 453-454`) — all corrected (§2.3, §4.1).
- Substantive error, not just a line-number typo: the design originally
  claimed the "`i/n`" index label in `NowPlayingScreen` would stop
  rendering once the playlist has one item, citing the same
  `playlist.length > 1` gate as the `UP NEXT` strip. Re-reading the code
  shows the label is actually gated by `if (playlist.isNotEmpty)`
  (`:180-182`) — a different, weaker condition — so with a 1-item playlist
  it keeps rendering as "`1 / 1`" rather than disappearing. Fixed by
  correcting §2.3, §4.1, and Acceptance Criterion 3 to state this
  precisely: the `UP NEXT` strip correctly disappears, the index label
  does not, and that's cosmetic/acceptable rather than a defect, since the
  user's report was about the queue strip and auto-advance, not this
  label. Not fixing the label's gate in code — doing so wasn't requested
  and the label showing "1/1" doesn't reproduce the reported symptom.
- Minor (2-5 line) citation drift fixed for completeness:
  `audio_handler.dart` `setMediaItem` (`:67-75`→`:69-78`), `_loadCurrentSong`
  (`:128-141`→`:118-170`), `main_scaffold.dart`'s `_hadAudio` guard
  (`:59-66`→`:62-71`), `main.dart`'s `androidStopForegroundOnPause`
  (`:171`→`:173`), and the loop-completion `seek`/`play` calls
  (`:98-99`→`:101-102`).
- Everything else spot-checked held up as written: the `home_page.dart`
  tap-handler/icon/border line ranges (within a few lines), the dead
  `AudioPlayerService` having zero importers, `AppConstants.meditationMusic`
  having no readers outside its own declaration and one comment, the
  `AndroidManifest.xml` manifest genuinely missing
  `FOREGROUND_SERVICE`/`FOREGROUND_SERVICE_MEDIA_PLAYBACK` and the
  `AudioService`/`MediaButtonReceiver` entries, `build.gradle.kts:62`'s
  `targetSdk`, `Info.plist`'s `UIBackgroundModes` containing only
  `remote-notification`, `MainActivity.kt`'s `: FlutterActivity()` base
  class, and the `meditation_timer_page.dart`/`ringtone_settings_page.dart`
  standalone-player independence claims. No change needed to the overall
  approach (§4.1-4.5), the chosen stack, or the Out of Scope list — the
  design's conclusions were correct; only some of its line-number evidence
  needed tightening.

## 10. Review response (`design-review.json`, verdict `CHANGES_REQUESTED`)

Each finding was re-verified directly against the code/plugin sources in
this working tree (not taken on the review's word) before being addressed.

1. **[HIGH] `MainActivity` lacks the engine wiring `audio_service`
   requires — addressed.** Confirmed `MainActivity.kt:26` is
   `class MainActivity : FlutterActivity()` with no
   `provideFlutterEngine`/`getCachedEngineId` override, and confirmed
   `AudioServiceFragmentActivity.java` in the installed plugin
   (`audio_service-0.18.18`) does provide exactly those overrides, extending
   `FlutterFragmentActivity`. Added §4.0: change the base class to
   `com.ryanheise.audioservice.AudioServiceFragmentActivity`, keeping every
   existing override. Moved this out of the Out of Scope list (it was
   previously excluded there) and added it to Functional Requirement 4,
   Acceptance Criterion 4, the §6 regression table, and corrected §7's
   framing from "left unchanged" to "applied, on-device effect still
   needs a smoke test" — the review's point that this needed to be a
   blocking dependency of Requirement 4, not a footnote, is accepted as
   correct and acted on, not just noted.

2. **[HIGH] Loop mode leaks across sessions — addressed.** Confirmed by
   reading `enhanced_audio_player_service.dart` that `playSong()` never
   resets `_loopMode` and `playWithLoop()` sets it with nothing to undo it,
   and confirmed `all_songs_page.dart:105`,
   `lib/features/audio/playlist_screen.dart:103,215,224`,
   and `now_playing_screen.dart:515` all call the plain `playSong()` path.
   Adopted the review's proposed fix essentially as written: added an
   optional `resetLoopMode` parameter (default `true`) to `playSong()`,
   with `playWithLoop()` passing `resetLoopMode: false`. This is the one
   place this design now touches `enhanced_audio_player_service.dart`
   (§4.1); updated §4.6's "not changed" list, the §6 regression table, the
   Functional Requirements, and added Acceptance Criterion 9 to make the
   fix independently verifiable.

3. **[MEDIUM] §4.3 manifest fix was prose-only, missing
   `foregroundServiceType` — addressed.** Verified the exact required XML
   against the plugin's own
   `example/android/app/src/main/AndroidManifest.xml`, which does include
   `android:foregroundServiceType="mediaPlayback"` on the `<service>`
   element. §4.3 now inlines the literal manifest addition (permissions,
   `<service>`, `<receiver>`) copied from that verified source, matching
   how §4.4/§4.5 already presented their changes.

4. **[NIT] Invalid pseudo-code in §4.5 — addressed.** Replaced
   `MediaControl.pause.takeIf(playing) ?? MediaControl.play` with the real
   ternary `playing ? MediaControl.pause : MediaControl.play` directly in
   the snippet and removed the now-redundant caveat.

5. **[NIT] Residual citation drift — addressed.** Verified both corrections
   against the code: `audio_provider.dart`'s `category == 'meditation'`
   filter is at line 63, not 60 (fixed in §2.1); `ringtone_settings_page.dart`'s
   `_audioPlayer` field is at line 47, not 46 (fixed in §4.6).

No findings were backlogged or ignored — all five were verified reproducible
or correct against the current code/plugin sources and fixed in place.

## 11. Review response, round 2 (`design-review.json`, verdict `CHANGES_REQUESTED`)

Each finding was re-verified directly against the working tree before being
addressed — none were taken on the review's word alone.

1. **[HIGH] `resetLoopMode` default breaks "Play All"/"Shuffle" in All
   Songs — addressed.** Confirmed by reading
   `lib/features/songs/all_songs_page.dart:109-123`: `_playAll()` and
   `_shuffle()` do call `setLoopMode(LoopMode.all)` immediately before a
   plain `playSong()` call, exactly as the review describes, and neither
   was in the design's list of updated callers. The review's own
   observation that §6's old regression-table claim ("every one of these
   screens' existing calls resets `_loopMode` to `LoopMode.off`... which is
   what they already experienced before this feature") was factually wrong
   for these two methods is correct — before this feature, `playSong()`
   never touched `_loopMode` at all, so their `setLoopMode(all)` call
   persisted exactly as intended. Fixed by routing both through
   `playWithLoop()` (the review's second, simpler suggested fix, chosen
   over passing `resetLoopMode: false` explicitly, since it also removes
   the duplicated `setLoopMode`+`playSong` pair) — §4.1. Added
   `lib/features/songs/all_songs_page.dart` to the change set and to §4.6;
   corrected the §6 regression-table row; added Acceptance Criterion 10.

2. **[MEDIUM] Repeat-toggle button unaddressed for the single-track
   session — addressed.** Confirmed by reading
   `now_playing_screen.dart:375-391`: the loop-toggle `IconButton` has no
   `playlist.length` gate, unlike the "UP NEXT" strip and prev/next
   buttons. Chose the review's first suggested option — disable the button
   when `playlist.length == 1`, mirroring the existing prev/next
   `onTap: null` disable pattern — over accepting the reload-based-repeat
   degradation, because disabling is less code, removes a control surface
   that serves no purpose during a session defined to be exactly one
   track, and keeps Functional Requirement 3's "shows only the single
   Sivoham track" intent literally true of every control on the screen,
   not just the queue strip. Added `now_playing_screen.dart` to the change
   set and removed it from §4.6's "no change" list; added the regression
   table row; added Acceptance Criterion 11.

3. **[NIT] `audio_service` version citation (0.18.19 vs. resolved
   0.18.18) — addressed.** Confirmed `pubspec.lock` resolves `0.18.18`.
   Independently re-diffed `AudioServiceFragmentActivity.java` between the
   two cached versions (`~/.pub-cache/hosted/pub.dev/audio_service-0.18.18`
   and `-0.18.19`) and confirmed byte-identical, same conclusion the review
   reached — so no design conclusion changes, only the citations (§4.0,
   §4.3, §4.4/§9/§10 narrative) now say `0.18.18`.

4. **[NIT] Residual `play()`/`pause()`/`stop()` line-citation drift —
   addressed.** Re-read `enhanced_audio_player_service.dart:172-223`
   directly and confirmed exact spans: `play()` `:177-191`, `pause()`
   `:193-206`, `stop()` `:208-223` (the review's approximate `:193-206`/
   `:208-219` was close; corrected to the exact closing-brace lines found
   by direct inspection). Fixed in §4.2's `notifyListeners()` citation.

5. **[NIT] `MainActivity.kt`'s now-unused `FlutterActivity` import not
   called out — addressed.** Confirmed line 20 is exactly
   `import io.flutter.embedding.android.FlutterActivity`. §4.0's fix
   snippet now explicitly shows removing it alongside adding the
   `AudioServiceFragmentActivity` import.

No findings were backlogged or ignored — all five were verified reproducible
or correct against the current code and fixed in place.

## 12. Review response, round 3 (`design-review.json` / `design-review.md`, verdict `CHANGES_REQUESTED`)

Base commit re-confirmed before addressing these findings: `git log` on this
working tree shows `HEAD` at `64865fc`, two commits ahead of the pinned
`73a57f9d1d0022fdf2d7bee524fbb1bde514c92d` in `base-sha.txt`. `git diff
--stat 73a57f9..HEAD` against every file this design cites or modifies
(`home_page.dart`, `enhanced_audio_player_service.dart`,
`all_songs_page.dart`, `now_playing_screen.dart`, `audio_handler.dart`,
`playlist_screen.dart`, `android/app/src/main/kotlin/**`) shows exactly one
touched file: `MainActivity.kt` (13 insertions/13 deletions, net line count
unchanged — commit `468478f`, the edge-to-edge contrast-scrim fix).
Read the actual diff rather than trusting the line counts: the change is
entirely inside `onCreate()`'s body (the `WindowCompat.setDecorFitsSystemWindows`/
`isNavigationBarContrastEnforced` block and its comment), starting and
ending within one unchanged-length hunk — it does not touch the `import`
block or the `class MainActivity : FlutterActivity()` declaration §4.0
cites. Re-read the file at current `HEAD` directly to confirm: line 20 is
still `import io.flutter.embedding.android.FlutterActivity` and line 26 is
still `class MainActivity : FlutterActivity() {`, matching §4.0's existing
citations exactly. `base-sha.txt` is therefore left unchanged — the pin is
still accurate for every citation this design makes, even though it is no
longer byte-identical to `HEAD` on one file outside this design's scope.

Each finding below was re-verified by directly reading the code and, where
the finding required it, the installed plugin's native sources — not taken
on the review's word.

1. **[HIGH] The design's safety argument for "Play All"/"Shuffle," and
   Acceptance Criterion 2's stated loop mechanism, were both based on a
   claim about `nextSong()`/native repeat interaction that doesn't hold —
   addressed.** Settled definitively in new §2.8, which independently
   re-derives both of the task's two questions from the code rather than
   accepting the review's assertion:
   - *Does multi-track advance rely on a `processingStateStream` listener
     calling `nextSong()`, or a native queue?* Confirmed: a listener, not a
     queue. `_loadCurrentSong()` (`enhanced_audio_player_service.dart:118-170`)
     always loads exactly one file (never `ConcatenatingAudioSource` — zero
     matches in `lib/`, re-confirmed this round); `nextSong()`'s only
     natural-completion call site is the `processingStateStream` listener
     (`:99-108`).
   - *Does native repeat pre-empt that listener?* Confirmed yes, on both
     platforms, by reading the installed `just_audio-0.9.46` package's own
     native sources (not its public docs): Android's
     `AudioPlayer.java:1016-1017` (`setLoopMode` → `setRepeatMode`) and
     `:345-348` (`STATE_ENDED` → `completed`), and — re-verified
     independently this round rather than extrapolated from the
     Android-only review finding, since this app ships iOS too — iOS's
     `darwin/just_audio/Sources/just_audio/AudioPlayer.m`'s `onComplete:`
     (`:738-758`), where the `loopOne`/`loopAll` branches both return
     without ever calling `[self complete]` (`:1058-1060`, the only path to
     `processingState = completed`). On a single-item timeline (this app's
     only mode of loading), native repeat intercepts the natural-end event
     before the Dart listener sees it, on both platforms.
   - *Chosen mechanism:* native `LoopMode.one` via the existing
     `playWithLoop()`/`setLoopMode()` path, **not** a Dart-only manual
     seek+play fallback — justified in §2.8 (reuses the mechanism
     `toggleLoopMode()`'s pre-existing repeat button already depends on,
     is documented gapless, and the cross-session leak risk is already
     closed by `resetLoopMode` independently of which layer loops).
   - Acceptance Criterion 2 rewritten to describe the actual mechanism
     (native repeat, not the Dart listener).
   - §4.1's `_playAll()`/`_shuffle()` paragraph corrected: the "audio
     itself would still cycle through the list either way" claim is
     retracted with an inline correction, and the real reason the
     `playWithLoop()` fix is still needed (Dart-side `_loopMode`/repeat-icon
     correctness, Acceptance Criterion 10) is now the stated reason, not a
     side effect of a false claim about audio behavior.
   - Added a new Out of Scope item stating plainly that whether "Play
     All"/"Shuffle" auto-advance on a song's natural end is a pre-existing,
     unverified-on-device characteristic of the native-repeat interaction
     described above — present in production before this fix, unmodified
     by it, and not a blocking dependency of the Sivoham card fix.
   - Re-checked both follow-on questions the task asked about explicitly:
     the `all_songs_page.dart` `_playAll()`/`_shuffle()` →
     `playWithLoop()` routing (round 2) is **still needed**, now for the
     correct, narrower reason (icon/tooltip state, not audio
     auto-advance). The `NowPlayingScreen` repeat-toggle disable (round 2)
     is **still needed** and its original reasoning holds up unchanged
     under re-verification in §2.8 (disabling it keeps `_loopMode ==
     LoopMode.one` and native repeat active; enabling it would turn native
     repeat off via `toggleLoopMode()`'s own native call and genuinely
     reach the Dart `nextSong()` reload-wrap path, exactly as originally
     described).

2. **[NIT] Non-Functional Requirements' "other three call sites" undercounts
   — addressed.** Dropped the number; the sentence now reads "other call
   sites" and explicitly notes `ProfileScreen` (and other read-only
   callers) among them, without implying an exhaustive, counted list.

3. **[NIT] `playlist_screen.dart` cited by bare filename, inconsistent with
   `all_songs_page.dart`/`now_playing_screen.dart`'s full-path citations —
   addressed.** Every citation of this file in §4.1 and §10 now reads
   `lib/features/audio/playlist_screen.dart` (confirmed as the file's only
   location in `lib/` via `file_search`). Left unchanged in §2.6's
   "which files import this service" sentence, where every filename in that
   same list (including `main.dart`, `mini_audio_player.dart`,
   `main_scaffold.dart`, etc.) is deliberately bare and unambiguous in
   context — changing only `playlist_screen.dart` there would be
   inconsistent in the opposite direction.

No findings were backlogged or ignored — the one HIGH finding required a
genuine correction to the design's stated mechanism and acceptance
criterion (not just a citation fix), which is why it produced a new §2.8
rather than a one-line edit; both NITs were applied directly.
