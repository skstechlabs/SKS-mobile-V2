# Implementation Plan — Sivoham Chanting Player Fix

Source of truth: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.agents/tasks/sivoham-player-fix/design.md`
(approved, verdict `APPROVED`). This plan sequences that design's §4 fixes by
dependency. All file paths below are absolute. Base commit: `64865fc`
(branch `main`, no worktree — work directly in
`/Users/srinath/SKS Techlabs/SKS-mobile-V2`).

Baseline `flutter analyze` on the five Dart files this plan touches, captured
before any change (for comparison in step 9 — these are pre-existing,
unrelated to this fix):
```
now_playing_screen.dart: 1 info (curly_braces, :103), 4 warnings (unnecessary_null_comparison :131,:284; invalid_null_aware_operator :259,:270,:271), 2 info (prefer_const_constructors :431,:433)
home_page.dart: 1 info (use_super_parameters :57), 1 info (use_build_context_synchronously :360), 3 info (curly_braces :2357,:2384,:2594), 1 info (unnecessary_to_list_in_spreads :2767)
all_songs_page.dart: 1 info (curly_braces :91), 1 warning (unnecessary_type_check :294), 1 info (prefer_const_constructors :352)
enhanced_audio_player_service.dart: clean
audio_handler.dart: clean
```

---

- [ ] 1. Add an opt-out `resetLoopMode` parameter to `playSong()` and update
      `playWithLoop()` to pass `resetLoopMode: false`, closing the
      cross-session `LoopMode` leak at its single source (design §4.1,
      Acceptance Criterion 9).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/lib/core/services/enhanced_audio_player_service.dart`
      Change `playSong`/`playWithLoop` (currently near the end of the class,
      just before `dispose()`) to:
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
      This is additive-only (new optional named parameter, default `true`
      preserves every existing call site's behavior unchanged) — no other
      file needs to change to keep compiling.
      Verify: `cd "/Users/srinath/SKS Techlabs/SKS-mobile-V2" && flutter analyze lib/core/services/enhanced_audio_player_service.dart` — 0 issues (unchanged from the clean baseline above). Also `flutter analyze lib/features/songs/all_songs_page.dart lib/features/audio/playlist_screen.dart lib/features/audio/now_playing_screen.dart lib/features/home/home_page.dart` to confirm the added parameter didn't newly break any existing bare `playSong(...)` call site (none should, since it's optional).

- [ ] 2. Make the Sivoham home card play a single-item, native-looped
      playlist, and drive its icon from the real playback-state stream
      instead of a stale value (design §4.1, §4.2, §3; Functional
      Requirements 1, 2, 5; Acceptance Criteria 1, 6).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/lib/features/home/home_page.dart`
      - Add `import '../../core/models/audio_model.dart';` to the import
        block (top of file, alongside the other relative imports).
      - Add a `bool _isSivohamCardPlaying = false;` field next to
        `_audioService`/`_audioProvider` (around line 63-66).
      - Add a getter near the other service fields:
        ```dart
        AudioModel? get _firstMeditation {
          final meditations = _audioProvider.meditations;
          return meditations.isNotEmpty ? meditations.first : null;
        }
        ```
      - In `_buildMeditationMusic()` (currently starts at line 2289), replace
        the local `final meditations = ...; final firstMeditation = ...;`
        pair with `final firstMeditation = _firstMeditation;` (keep a local
        `meditations` only where still needed, e.g. none — the tap handler
        no longer needs the full list). In the `onTap` handler, replace
        `await _audioService.playSong(meditations, 0);` with:
        ```dart
        await _audioService.playWithLoop(
          [firstMeditation],
          0,
          loopMode: LoopMode.one,
        );
        ```
        (`LoopMode` is already in scope via the existing
        `enhanced_audio_player_service.dart` import at the top of the file.)
      - Replace the no-op `_onAudioStateChanged()` body (currently lines
        368-373) with:
        ```dart
        void _onAudioStateChanged() {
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
      Depends on step 1 only for `playWithLoop`'s existing signature (no
      change needed there — `playWithLoop` is unchanged by step 1 except its
      internal `resetLoopMode: false` call, which is transparent to callers).
      Verify: `flutter analyze lib/features/home/home_page.dart` — no new
      issues beyond the pre-existing baseline above. Then `flutter test
      test/features/home/home_page_test.dart` — all existing tests still
      pass (none of them exercise the Sivoham card, so this is a pure
      regression check that the file still compiles/renders).

- [ ] 3. Route `AllSongsPage._playAll()`/`_shuffle()` through
      `playWithLoop()` so the new default `resetLoopMode: true` in step 1
      doesn't undo their own `setLoopMode(LoopMode.all)` call (design §4.1
      "Effect on dependents" / round-2 review finding 1; Acceptance
      Criterion 10).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/lib/features/songs/all_songs_page.dart`
      Replace (around lines 109-124):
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
      removing the separate `setLoopMode(LoopMode.all)` + plain `playSong`
      pair each method currently has. Leave `_play(index)` (the plain
      single-song tap path, line ~105) untouched — it should keep resetting
      loop mode via step 1's new default.
      Depends on step 1 (needs `playWithLoop`'s `resetLoopMode: false`
      internal behavior to be in place for this to be correct).
      Verify: `flutter analyze lib/features/songs/all_songs_page.dart` — no
      new issues beyond the pre-existing baseline above.

- [ ] 4. Disable `NowPlayingScreen`'s repeat-toggle button during
      single-track sessions so a user can't degrade the native gapless loop
      into a reload-based repeat (design §4.1 "Effect on dependents" /
      round-2 review finding 2; Acceptance Criterion 11).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/lib/features/audio/now_playing_screen.dart`
      Replace the loop-toggle `IconButton` (currently lines 375-391) with:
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
      No dependency on steps 1-3 (reads `_service.playlist`/`loopMode`
      directly), but logically completes the single-track-session UI
      contract they establish, so it's sequenced after them.
      Verify: `flutter analyze lib/features/audio/now_playing_screen.dart` —
      no new issues beyond the pre-existing baseline above.

- [ ] 5. Make `MyAudioHandler` broadcast real `PlaybackState` so the OS
      notification/lock-screen control has working, state-accurate controls
      (design §4.5; Functional Requirement 4; Acceptance Criterion 5).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/lib/core/services/audio_handler.dart`
      - Add a constructor that subscribes to `_player.playbackEventStream`:
        ```dart
        MyAudioHandler._internal() {
          _player.playbackEventStream.listen(_broadcastState, onError: (Object e, StackTrace st) {
            if (kDebugMode) print('playbackEventStream error: $e');
          });
        }
        ```
        (replacing the current empty `MyAudioHandler._internal();`).
      - Add the `_broadcastState` method:
        ```dart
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
      - Override `stop()` to also idle the processing state so the plugin
        tears the foreground service/notification down:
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
        (replacing the current one-line `Future<void> stop() => _player.stop();`).
      No dependency on steps 1-4. Independent of the Dart playback-logic
      changes.
      Verify: `flutter analyze lib/core/services/audio_handler.dart` — 0
      issues (unchanged from clean baseline above).

- [ ] 6. Wire `MainActivity` to `audio_service`'s shared `FlutterEngine` by
      inheriting from `AudioServiceFragmentActivity` instead of
      `FlutterActivity` (design §4.0; Functional Requirement 4; Acceptance
      Criterion 4). This is a prerequisite for the lock-screen control to
      keep working once the Activity backgrounds (screen lock).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/android/app/src/main/kotlin/com/spiritual/app/MainActivity.kt`
      - Remove `import io.flutter.embedding.android.FlutterActivity` (line
        20) — it becomes unused once the base class changes.
      - Add `import com.ryanheise.audioservice.AudioServiceFragmentActivity`
        in its place.
      - Change `class MainActivity : FlutterActivity() {` (line 26) to
        `class MainActivity : AudioServiceFragmentActivity() {`.
      - Every other member (`configureFlutterEngine`, the three
        `setup*Channel` methods, `onCreate`/`onResume`, all
        ringtone/wallpaper/secure-mode helpers) is unchanged.
      No dependency on steps 1-5.
      Verify: `flutter analyze` does not cover `.kt` files. Instead, run
      `cd "/Users/srinath/SKS Techlabs/SKS-mobile-V2/android" && ./gradlew :app:compileDebugKotlin` (or, if a full Gradle build is preferred/available, `cd "/Users/srinath/SKS Techlabs/SKS-mobile-V2" && flutter build apk --debug`) to confirm the Kotlin file still compiles against the `audio_service` plugin's `AudioServiceFragmentActivity` class. If no Android SDK/Gradle toolchain is available in this environment, perform a manual read-through instead: confirm the import block has no remaining reference to the removed `FlutterActivity` import, confirm `AudioServiceFragmentActivity` resolves to `com.ryanheise.audioservice` in the installed `audio_service` pub cache (`~/.pub-cache/hosted/pub.dev/audio_service-0.18.18/android/src/main/java/com/ryanheise/audioservice/AudioServiceFragmentActivity.java` exists), and confirm no other file references `MainActivity`'s old base class type. Record in the verification notes whether a compiling build was actually run or only read-verified.

- [ ] 7. Add the Android manifest permissions/service/receiver
      `audio_service` requires to start and run as a foreground media
      service (design §4.3; Functional Requirement 4; Acceptance Criterion
      4).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/android/app/src/main/AndroidManifest.xml`
      - Add after the existing `WAKE_LOCK` permission line (~line 32):
        ```xml
        <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
        <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>
        ```
      - Add inside `<application>`, after the `<activity>` block and before
        the `flutter_local_notifications` `<receiver>` entries (~line 92):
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
        The `xmlns:tools` namespace is already declared on the root
        `<manifest>` element (used today by `WRITE_SETTINGS`'s
        `tools:ignore="ProtectedPermissions"`), so no new namespace
        declaration is needed.
      No dependency on steps 1-6, but logically pairs with step 6 (both are
      required for the lock-screen control to work at all) — sequenced
      after it since step 6 is the activity-level prerequisite the plugin's
      README lists first.
      Verify: no `flutter analyze` coverage for manifest XML. Validate by
      (a) XML well-formedness: `xmllint --noout "/Users/srinath/SKS Techlabs/SKS-mobile-V2/android/app/src/main/AndroidManifest.xml"` (or equivalent XML parse) exits 0; (b) byte-for-byte diff the added `<service>`/`<receiver>`/permission block against the plugin's own reference manifest at `~/.pub-cache/hosted/pub.dev/audio_service-0.18.18/example/android/app/src/main/AndroidManifest.xml` to confirm the class names/attributes match exactly; (c) confirm no existing `<activity>`, `<receiver>`, or `<meta-data>` entry was removed or reordered (`git diff` should show only additions).

- [ ] 8. Add the `audio` background mode to iOS's `Info.plist` so the app
      can keep playing (and keep Control Center/lock-screen controls alive)
      while backgrounded/locked (design §4.4; Functional Requirement 4;
      Acceptance Criterion 4).
      Files: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/ios/Runner/Info.plist`
      Change:
      ```xml
      <key>UIBackgroundModes</key>
      <array>
        <string>remote-notification</string>
      </array>
      ```
      to:
      ```xml
      <key>UIBackgroundModes</key>
      <array>
        <string>remote-notification</string>
        <string>audio</string>
      </array>
      ```
      No dependency on steps 1-7.
      Verify: `plutil -lint "/Users/srinath/SKS Techlabs/SKS-mobile-V2/ios/Runner/Info.plist"` reports `OK` (on macOS; if `plutil` is unavailable, validate as well-formed XML via `xmllint --noout` instead). Confirm via `git diff` that only the `UIBackgroundModes` array changed.

- [ ] 9. Final verification pass: `flutter analyze` across every touched
      Dart file together, plus a static state-trace of the four reported
      user symptoms and the design's catalogued regressions.
      Files: none changed in this step — verification only.
      Verify:
      - `cd "/Users/srinath/SKS Techlabs/SKS-mobile-V2" && flutter analyze lib/core/services/enhanced_audio_player_service.dart lib/core/services/audio_handler.dart lib/features/home/home_page.dart lib/features/songs/all_songs_page.dart lib/features/audio/now_playing_screen.dart` — compare the output line-by-line against the baseline captured at the top of this file; confirm no *new* issue was introduced (the pre-existing warnings/infos in `now_playing_screen.dart`/`home_page.dart`/`all_songs_page.dart` are allowed to remain, per the task's "do not remove legacy dead code" / don't-widen-scope constraint — they predate this fix).
      - `flutter test test/features/home/home_page_test.dart` passes (regression guard for `home_page.dart`).
      - `flutter test` (full suite) passes — confirms no unrelated file was broken; there are no existing automated tests for `all_songs_page.dart`, `now_playing_screen.dart`, `audio_handler.dart`, or `enhanced_audio_player_service.dart`, so this is the available regression net for those.
      - Static state-trace, written down in the verification notes (no
        emulator/device available in this environment — see "cannot be
        runtime-verified" below):
        1. *"Tapping the card plays only the 10-min track, no 3-other-audio
           queue"*: `playWithLoop([firstMeditation], 0, loopMode: LoopMode.one)`
           → `_playlist` has length 1 → `NowPlayingScreen`'s `if (playlist.length > 1)` gate (now_playing_screen.dart) is false → "UP NEXT" strip does not render. Confirm by reading the gate's line in the modified file.
        2. *"It loops in infinite loop instead of advancing"*: `setLoopMode(LoopMode.one)` calls `player.setLoopMode(just_audio.LoopMode.one)` → native ExoPlayer/AVPlayer repeat intercepts the track's natural end before `ProcessingState.completed` fires (design §2.8) → `nextSong()` is never reached. Confirm by reading `setLoopMode`'s native call and the `processingStateStream` listener in `enhanced_audio_player_service.dart`.
        3. *"Lock screen shows a working player, dismissible from outside the app"*: requires steps 5-8 together (handler broadcasts `playbackState` with `MediaControl.play/pause/stop`; manifest declares the service/receiver; `MainActivity` shares the engine; iOS declares the `audio` background mode). Confirm each file's change is present; this symptom's actual on-device appearance is NOT runtime-verifiable here (no emulator/device in this environment) — flag explicitly in the report.
        4. *"Home card icon stays on pause after closing the player"*: closing (stop, from any of notification/expanded-player-close/mini-player-close) → `EnhancedAudioPlayerService.stop()` clears `_playlist`/`_currentIndex` and calls `notifyListeners()` → `HomePage._onAudioStateChanged` recomputes `isPlayingNow` (now `false`, since `currentSong` is `null`) → differs from cached `_isSivohamCardPlaying` → `setState` → icon rebuilds to `Icons.play_arrow`. Confirm by reading the modified listener and the icon's build-time condition in `_buildMeditationMusic()`.
      - Catalogued-regression static re-check (design §6 / Acceptance
        Criteria 8-11), confirm by reading the relevant file/lines after
        all 9 steps are applied:
        - `meditation_timer_page.dart` and `ringtone_settings_page.dart`
          still use their own standalone `AudioPlayer` instances, untouched
          by any of the above (no file in this plan modifies them — confirm
          by `git diff --stat` showing neither file touched).
        - A bhajan tapped in `AllSongsPage`/`PlaylistScreen` after the
          Sivoham card played advances normally (step 1's `resetLoopMode`
          default resets `_loopMode` to `off` on their plain `playSong`
          calls).
        - "Play All"/"Shuffle" in `AllSongsPage` still show the repeat-all
          icon state afterward (step 3's `playWithLoop` routing).
        - The repeat-toggle in `NowPlayingScreen` is disabled only when
          `playlist.length <= 1` (step 4), not during genuine multi-track
          sessions.
      - What cannot be runtime-verified here (record explicitly in the
        final report, per design §7): native on-device behavior of the
        Android foreground service/notification and iOS Control Center
        widget (steps 5-8); whether `AudioService.init()` degrades
        silently without the manifest entries versus throwing; whether a
        swiped-away notification's delete-intent reaches the handler's
        `stop()` (standard plugin behavior, not independently inspectable
        without a device); the actual gapless-loop audio quality across the
        10-minute boundary (step 2). All of these are traced/reasoned from
        source and the plugin's documented behavior, not observed running,
        consistent with the design's own §7/§8 "Integration/manual-only"
        section — the recommended manual smoke test (play the track, lock
        the screen, confirm the notification, dismiss it, unlock, confirm
        the home icon shows play) should be performed on a real
        device/emulator outside this environment before release.
