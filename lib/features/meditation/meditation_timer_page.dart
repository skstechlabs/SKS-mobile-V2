import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/enhanced_audio_player_service.dart';
import '../auth/auth_state.dart';

/// Controls over media, and dialogs over the theme.
///
/// Both the idle and the running state are a full-bleed
/// `Image.asset('Guruji_Meditation.PNG')` with the controls floating on
/// top of it, so the control pill and the round buttons are painted with
/// the contract's MEDIA pair — `colors.mediaControlPlate` and the glyph
/// colour bound to it, `colors.onMediaControl`. Those two have the same
/// value in both palettes on purpose: what the plate has to stand out
/// against is a photograph, not a theme surface, so neither half of the
/// pair may flip while the other does not.
///
/// Everything that is NOT over the photo — the save/journal/duration
/// dialogs, their chips and snackbars — is ordinary themed chrome and
/// reads the surface roles like any other screen. This page used to
/// declare a blanket fixed-palette exception covering both, which is what
/// left `AppTheme.cream`, `AppTheme.saffron` and `AppTheme.textSecondary`
/// inside dialogs that render on the themed canvas.
class MeditationTimerPage extends StatefulWidget {
  const MeditationTimerPage({Key? key}) : super(key: key);

  @override
  State<MeditationTimerPage> createState() => _MeditationTimerPageState();
}

class _MeditationTimerPageState extends State<MeditationTimerPage>
    with SingleTickerProviderStateMixin {
  final ApiService _apiService = ApiService();

  // Two separate players so start and end sounds never conflict with each other
  final AudioPlayer _startPlayer = AudioPlayer();
  final AudioPlayer _endPlayer = AudioPlayer();

  // Timer state
  Timer? _timer;
  int _seconds = 0;
  int _targetSeconds = 0;
  bool _isRunning = false;
  bool _hasStarted = false;
  DateTime? _startTime;

  // Audio-interruption handling (phone calls, alarms, other media apps)
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;

  // Auth state — uses cached AuthState, works offline
  bool get _isLoggedIn => AuthState().isAuthenticated;

  // Preload states: 'idle' | 'loading' | 'ready' | 'error'
  String _startSoundState = 'idle';
  String _endSoundState = 'idle';

  bool get _soundsLoading => false; // Assets are always available instantly

  // Animation
  late AnimationController _breathingController;
  late Animation<double> _breathingAnimation;

  @override
  void initState() {
    super.initState();
    _listenForAudioInterruptions();
    _breathingController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _breathingAnimation = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _breathingController, curve: Curves.easeInOut),
    );

    // Load bundled asset audio files — instant, no network needed.
    _loadSoundsFromAssets();
  }

  @override
  void dispose() {
    _interruptionSub?.cancel();
    _releaseAudioSession();
    _timer?.cancel();
    WakelockPlus.disable();
    _breathingController.dispose();
    _startPlayer.dispose();
    _endPlayer.dispose();
    super.dispose();
  }

  /// Pause the running session when the OS interrupts our audio session:
  /// incoming phone/VoIP call, alarm, or another app taking audio focus.
  /// Screen lock and app switching do NOT pause the session.
  /// Ducking (e.g. a short notification sound) is ignored.
  /// The user resumes manually with Play; the start sound is not replayed.
  Future<void> _listenForAudioInterruptions() async {
    try {
      final session = await AudioSession.instance;
      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (event.begin && event.type != AudioInterruptionType.duck) {
          debugPrint('⏸️ Audio interruption (${event.type}) — pausing meditation');
          _pauseTimer();
        }
      });
    } catch (e) {
      debugPrint('⚠️ Could not listen for audio interruptions: $e');
    }
  }

  /// Hold audio focus (Android) / an active audio session (iOS) while a
  /// meditation runs, so the OS notifies us about calls even when no sound
  /// is playing. `androidWillPauseWhenDucked: false` keeps notification
  /// sounds reported as "duck" so they don't pause the session.
  Future<void> _activateAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(true, androidWillPauseWhenDucked: false);
    } catch (e) {
      debugPrint('⚠️ Could not activate audio session: $e');
    }
  }

  Future<void> _releaseAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(false);
    } catch (e) {
      debugPrint('⚠️ Could not release audio session: $e');
    }
  }

  /// Load bundled asset audio files directly — no network, no disk cache.
  /// Called once in initState so both players are buffered before the user
  /// ever taps Play.
  Future<void> _loadSoundsFromAssets() async {
    try {
      await Future.wait([
        _startPlayer.setAsset('assets/audio/Meditation_start.mp3').then((_) {
          _startSoundState = 'ready';
          debugPrint('✅ Start sound loaded from assets');
        }),
        _endPlayer.setAsset('assets/audio/Meditation_end.mp3').then((_) {
          _endSoundState = 'ready';
          debugPrint('✅ End sound loaded from assets');
        }),
      ]);
    } catch (e) {
      debugPrint('❌ Failed to load meditation sounds from assets: $e');
      _startSoundState = 'error';
      _endSoundState = 'error';
    }
  }

  /// Play the start sound then begin the timer tick.
  void _playStartSoundAndBeginTimer() {
    // Start the timer immediately — fire-and-forget the sound.
    _beginTimerTick();

    if (_startSoundState != 'ready') {
      debugPrint(
          '⚠️ Start sound not ready (state: $_startSoundState), skipping audio');
      return;
    }
    // Fire and forget — no await so the timer is never delayed by audio.
    _startPlayer
        .seek(Duration.zero)
        .then((_) => _startPlayer.play())
        .catchError((e) {
      debugPrint('⚠️ Start sound play error: $e');
    });
    debugPrint('✅ Start sound triggered');
  }

  void _beginTimerTick() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_targetSeconds > 0) {
          _seconds--;
          if (_seconds <= 0) {
            _seconds = 0;
            _completeTimer();
          }
        } else {
          _seconds++;
        }
      });
    });
  }

  Future<void> _playEndSound() async {
    if (_endSoundState != 'ready') {
      debugPrint('⚠️ End sound not ready (state: $_endSoundState), skipping');
      return;
    }
    try {
      await _endPlayer.seek(Duration.zero);
      await _endPlayer.play();
      debugPrint('✅ End sound play() called');

      // Wait for completion so the dialog shows after the sound finishes.
      // Use a safe timeout — if it never completes (e.g. audio focus lost),
      // continue after the timeout rather than hanging forever.
      await _endPlayer.playerStateStream
          .firstWhere(
        (s) => s.processingState == ProcessingState.completed,
      )
          .timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          debugPrint('⚠️ End sound timeout — continuing');
          return _endPlayer.playerState;
        },
      );
      debugPrint('✅ End sound finished');
    } catch (e) {
      debugPrint('⚠️ End sound error: $e');
    }
  }

  Future<void> _startTimer() async {
    if (_isRunning) return;
    if (!mounted) return;

    // Stop end sound if it's still playing from a previous session
    if (_endPlayer.playing) {
      await _endPlayer.stop();
      await _endPlayer.setAsset(
          'assets/audio/Meditation_end.mp3'); // re-buffer for next use
      _endSoundState = 'ready';
    }

    setState(() {
      _isRunning = true;
      _startTime = _startTime ?? DateTime.now();
      if (_targetSeconds > 0 && _seconds == 0) {
        _seconds = _targetSeconds;
      }
    });

    // Pause the global bhajan player in the background — don't block the timer.
    final globalPlayer = EnhancedAudioPlayerService();
    if (globalPlayer.isPlaying) {
      globalPlayer.pause().catchError(
          (e) => debugPrint('⚠️ Could not pause global player: $e'));
      debugPrint('⏸️ Pausing global audio player for meditation');
    }

    // Hold the audio session so calls/alarms are reported as interruptions.
    // Re-requested on every start/resume (Android drops focus on a
    // permanent loss). Fire-and-forget so the timer is never delayed.
    _activateAudioSession();

    if (!_hasStarted) {
      _hasStarted = true;
      WakelockPlus.enable();
      _playStartSoundAndBeginTimer(); // sync — timer starts immediately
    } else {
      // Resume after pause — don't replay start sound
      WakelockPlus.enable();
      _beginTimerTick();
    }
  }

  void _pauseTimer() {
    if (!_isRunning) return;

    _timer?.cancel();
    WakelockPlus.disable();
    if (mounted) setState(() => _isRunning = false);

    // Pause the start-sound if it's still playing
    if (_startPlayer.playing) _startPlayer.pause();

    // Give audio focus back while paused.
    _releaseAudioSession();
  }

  Future<void> _completeTimer() async {
    _timer?.cancel();
    WakelockPlus.disable();
    if (_startPlayer.playing) _startPlayer.pause();
    if (mounted) setState(() => _isRunning = false);

    final endTime = DateTime.now();
    final actualDuration = _targetSeconds > 0 ? _targetSeconds : _seconds;
    final startTime =
        _startTime ?? endTime.subtract(Duration(seconds: actualDuration));

    // Play end sound
    await _playEndSound();

    if (!mounted) return;

    // Same save flow as _stopTimer
    await _handleSessionEnd(startTime, endTime, actualDuration,
        completed: true);
  }

  void _resetTimer() {
    // Cancel timer
    _timer?.cancel();

    // Reset all state
    setState(() {
      _seconds = 0;
      _targetSeconds = 0;
      _isRunning = false;
      _hasStarted = false;
      _startTime = null;
    });
  }

  Future<void> _stopTimer() async {
    if (_seconds == 0 && _targetSeconds == 0) return;

    _timer?.cancel();
    WakelockPlus.disable();
    if (_startPlayer.playing) _startPlayer.pause();
    if (mounted) setState(() => _isRunning = false);

    final endTime = DateTime.now();
    final actualDuration =
        _targetSeconds > 0 ? (_targetSeconds - _seconds) : _seconds;
    final startTime =
        _startTime ?? endTime.subtract(Duration(seconds: actualDuration));

    // Play end sound
    await _playEndSound();

    if (!mounted) return;

    await _handleSessionEnd(startTime, endTime, actualDuration,
        completed: false);
  }

  /// Shared post-session flow: ask to save (logged-in) or prompt login (guest).
  /// [completed] = true when the timer ran to zero; false when stopped early.
  Future<void> _handleSessionEnd(
    DateTime startTime,
    DateTime endTime,
    int actualDuration, {
    required bool completed,
  }) async {
    if (!mounted) return;

    final title = completed ? 'Meditation Complete! 🎉' : 'End Meditation?';
    final durationText = _formatDuration(actualDuration);

    if (_isLoggedIn) {
      // Ask to save
      final shouldSave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: [
              Icon(completed ? Icons.check_circle : Icons.stop_circle,
                  color: completed
                      ? DesignTokens.of(context).colors.success
                      : DesignTokens.of(context).colors.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(title)),
            ],
          ),
          content: Text(
            'You meditated for $durationText.\nWould you like to save this session?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Discard'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: DesignTokens.of(context).colors.accentFill,
                foregroundColor: DesignTokens.of(context).colors.onAccent,
              ),
              child: const Text('Save'),
            ),
          ],
        ),
      );

      if (shouldSave == true && mounted) {
        await _saveMeditationSession(startTime, endTime, actualDuration);
      }
    } else {
      // Guest — prompt login
      final shouldLogin = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: [
              Icon(completed ? Icons.check_circle : Icons.info_outline,
                  color: completed
                      ? DesignTokens.of(context).colors.success
                      : DesignTokens.of(context).colors.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(title)),
            ],
          ),
          content: Text(
            'You meditated for $durationText.\n\n'
            'Login to save your sessions and track your progress.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Skip'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: DesignTokens.of(context).colors.accentFill,
                foregroundColor: DesignTokens.of(context).colors.onAccent,
              ),
              child: const Text('Login'),
            ),
          ],
        ),
      );

      if (shouldLogin == true && mounted) {
        context.push('/login');
      }
    }

    // Reset for next session
    if (mounted) {
      // Stop end sound in case it's still playing
      _endPlayer.stop().catchError((_) {});
      _releaseAudioSession();
      setState(() {
        _seconds = 0;
        _targetSeconds = 0;
        _startTime = null;
        _hasStarted = false;
      });
    }
  }

  Future<void> _saveMeditationSession(
    DateTime startTime,
    DateTime endTime,
    int durationSeconds,
  ) async {
    try {
      // Ask for journal entry
      String? journalEntry;
      if (mounted) {
        journalEntry = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (context) {
            final controller = TextEditingController();
            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(Icons.edit_note,
                      color: DesignTokens.of(context).colors.primary),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Your Experiences')),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'How was your meditation? Share your thoughts, feelings, or insights.',
                    style: TextStyle(
                      fontSize: 14,
                      color: DesignTokens.of(context).colors.onSurfaceMuted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    maxLines: 4,
                    maxLength: 500,
                    decoration: InputDecoration(
                      hintText: 'I felt peaceful and calm...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                            color: DesignTokens.of(context).colors.primary,
                            width: 2),
                      ),
                    ),
                    autofocus: true,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, ''),
                  child: const Text('Skip'),
                ),
                ElevatedButton(
                  onPressed: () =>
                      Navigator.pop(context, controller.text.trim()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DesignTokens.of(context).colors.accentFill,
                    foregroundColor: DesignTokens.of(context).colors.onAccent,
                  ),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      }

      if (!mounted) return;

      final response = await _apiService.recordMeditationSession(
        startTime: startTime.toIso8601String(),
        endTime: endTime.toIso8601String(),
        durationSeconds: durationSeconds,
        notes: journalEntry?.isNotEmpty == true ? journalEntry : null,
      );

      if (response['success'] == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.check_circle_outline,
              DesignTokens.of(context).colors.success,
              'Meditation session saved successfully!',
            ),
          ),
        );
      } else if (mounted) {
        final errorMsg = response['message'] ?? 'Failed to save session';
        debugPrint('❌ Meditation save failed: $errorMsg');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.warning_amber_rounded,
              DesignTokens.of(context).colors.warning,
              errorMsg,
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      debugPrint('❌ Exception saving meditation: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.warning_amber_rounded,
              DesignTokens.of(context).colors.warning,
              'Could not save session: '
                  '${e.toString().length > 50 ? 'Network error' : e.toString()}',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  /// A snackbar's content row.
  ///
  /// These used to paint their own green/orange plate under the themed
  /// `snackBarTheme` content color. They now take the themed plate and
  /// carry their severity in a leading [icon] tinted with the matching
  /// status token.
  Widget _snackContent(IconData icon, Color tint, String message) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: tint),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    );
  }

  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _showDurationPicker() async {
    int selectedHours = _targetSeconds ~/ 3600;
    int selectedMinutes = (_targetSeconds % 3600) ~/ 60;

    // Ensure at least 1 minute is selected by default
    if (selectedHours == 0 && selectedMinutes == 0) {
      selectedMinutes = 5;
    }

    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: const Text('Set Meditation Duration'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Quick presets
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildPresetChip('5 min', 0, 5, selectedHours,
                          selectedMinutes, setDialogState, context),
                      _buildPresetChip('10 min', 0, 10, selectedHours,
                          selectedMinutes, setDialogState, context),
                      _buildPresetChip('15 min', 0, 15, selectedHours,
                          selectedMinutes, setDialogState, context),
                      _buildPresetChip('20 min', 0, 20, selectedHours,
                          selectedMinutes, setDialogState, context),
                      _buildPresetChip('30 min', 0, 30, selectedHours,
                          selectedMinutes, setDialogState, context),
                      _buildPresetChip('45 min', 0, 45, selectedHours,
                          selectedMinutes, setDialogState, context),
                      _buildPresetChip('1 hour', 1, 0, selectedHours,
                          selectedMinutes, setDialogState, context),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 16),
                  Text(
                    context.tr('custom_duration'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 16),
                  // Custom time picker
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Hours
                      Column(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_drop_up),
                            tooltip: 'Increase hours',
                            onPressed: () {
                              setDialogState(() {
                                selectedHours = (selectedHours + 1) % 24;
                              });
                            },
                          ),
                          Container(
                            width: 60,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: DesignTokens.of(context)
                                  .colors
                                  .primary
                                  .withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: DesignTokens.of(context)
                                      .colors
                                      .primary
                                      .withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              selectedHours.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color:
                                    DesignTokens.of(context).colors.accentText,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_drop_down),
                            tooltip: 'Decrease hours',
                            onPressed: () {
                              setDialogState(() {
                                selectedHours =
                                    selectedHours > 0 ? selectedHours - 1 : 23;
                              });
                            },
                          ),
                          const Text('Hours', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                      const SizedBox(width: 16),
                      const Text(':',
                          style: TextStyle(
                              fontSize: 32, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 16),
                      // Minutes
                      Column(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_drop_up),
                            tooltip: 'Increase minutes',
                            onPressed: () {
                              setDialogState(() {
                                selectedMinutes = (selectedMinutes + 1) % 60;
                              });
                            },
                          ),
                          Container(
                            width: 60,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: DesignTokens.of(context)
                                  .colors
                                  .primary
                                  .withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: DesignTokens.of(context)
                                      .colors
                                      .primary
                                      .withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              selectedMinutes.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color:
                                    DesignTokens.of(context).colors.accentText,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_drop_down),
                            tooltip: 'Decrease minutes',
                            onPressed: () {
                              setDialogState(() {
                                selectedMinutes = selectedMinutes > 0
                                    ? selectedMinutes - 1
                                    : 59;
                              });
                            },
                          ),
                          const Text('Minutes', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (selectedHours == 0 && selectedMinutes == 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: _snackContent(
                            Icons.warning_amber_rounded,
                            DesignTokens.of(context).colors.warning,
                            'Please select at least 1 minute',
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                      return;
                    }
                    Navigator.of(context).pop({
                      'hours': selectedHours,
                      'minutes': selectedMinutes,
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DesignTokens.of(context).colors.accentFill,
                    foregroundColor: DesignTokens.of(context).colors.onAccent,
                  ),
                  child: const Text('Set'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null) {
      setState(() {
        _targetSeconds = (result['hours']! * 3600) + (result['minutes']! * 60);
      });
    }
  }

  Widget _buildPresetChip(
      String label,
      int hours,
      int minutes,
      int currentHours,
      int currentMinutes,
      StateSetter setDialogState,
      BuildContext dialogContext) {
    final AppColorTokens colors = DesignTokens.of(dialogContext).colors;
    final isSelected = currentHours == hours && currentMinutes == minutes;
    return ActionChip(
      label: Text(label),
      backgroundColor: isSelected
          ? colors.primary.withValues(alpha: 0.10)
          : colors.surfaceElevated,
      side: BorderSide(
        // The chip's edge is how an unselected preset reads as tappable.
        color: isSelected ? colors.primary : colors.outline,
        width: isSelected ? 2 : 1,
      ),
      labelStyle: TextStyle(
        color: isSelected ? colors.accentText : colors.onSurfaceMuted,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      onPressed: () {
        // Use dialogContext (not the page context) so only the dialog is popped
        Navigator.of(dialogContext).pop({'hours': hours, 'minutes': minutes});
      },
    );
  }

  // ── Preset session options shown on idle state ─────────────────────────
  static const _presets = [
    _PresetSession('Morning Meditation', '☀️', 15 * 60),
    _PresetSession('Evening Meditation', '🌙', 20 * 60),
    _PresetSession('Night Relaxation', '⭐', 10 * 60),
  ];

  @override
  Widget build(BuildContext context) {
    final isSmall = MediaQuery.of(context).size.height < 700;
    // Show timer screen when a session is running, started, or a duration is set
    final showTimer =
        _hasStarted || _isRunning || _seconds > 0 || _targetSeconds > 0;

    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        // token-exempt: the photo fills the screen behind this app bar
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: SafeArea(
          child: Container(
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              // The back disc floats on the photograph, so it takes the
              // scrim (identical in both palettes — it has to beat the
              // image, not the theme) with a white glyph on it.
              color: colors.scrim,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: const Icon(Icons.arrow_back,
                  // token-exempt: white glyph on the media scrim
                  color: Colors.white,
                  size: 20),
              tooltip: 'Back',
              onPressed: () => context.go('/'),
            ),
          ),
        ),
      ),
      extendBodyBehindAppBar: true,
      body: showTimer ? _buildTimerView(isSmall) : _buildHomeView(isSmall),
    );
  }

  // ── Home view — full-screen bg, light footer with timer + icons ─────────────
  Widget _buildHomeView(bool isSmall) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Full-screen background image
        Image.asset(
          'assets/images/Guruji_Meditation.PNG',
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
        ),

        // Footer pinned to bottom
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _buildFooterPanel(isSmall, isTimerView: false),
        ),
      ],
    );
  }

  // ── Timer view — same bg, footer shows active controls ───────────────────
  Widget _buildTimerView(bool isSmall) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Full-page background
        AnimatedBuilder(
          animation: _breathingAnimation,
          builder: (_, __) => Image.asset(
            'assets/images/Guruji_Meditation.PNG',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            opacity: AlwaysStoppedAnimation(
              _isRunning ? (0.85 + _breathingAnimation.value * 0.15) : 1.0,
            ),
          ),
        ),

        // Timer + footer pinned to bottom
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Timer display — compact, proportional to screen width,
              // clamped so it never balloons on tablets or shrinks away
              // on tiny phones.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Builder(builder: (context) {
                  final screenW = MediaQuery.of(context).size.width;
                  final timerFontSize =
                      (screenW * 0.11).clamp(30.0, 42.0).toDouble();
                  return Text(
                    _isRunning || _seconds > 0
                        ? _formatDuration(_seconds)
                        : _targetSeconds > 0
                            ? _formatDuration(_targetSeconds)
                            : _formatDuration(0),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: timerFontSize,
                      fontWeight: FontWeight.w700,
                      // token-exempt: the clock reads over the photograph
                      color: Colors.white,
                      letterSpacing: 2,
                      shadows: const [
                        // token-exempt: shadow that lifts it off the photo
                        Shadow(color: Colors.black54, blurRadius: 10),
                      ],
                    ),
                  );
                }),
              ),

              const SizedBox(height: 6),

              // Footer — buttons
              _buildFooterPanel(isSmall, isTimerView: true),
            ],
          ),
        ),
      ],
    );
  }

  /// Shared footer panel — timer on top, icons row at bottom, light transparent bg
  Widget _buildFooterPanel(bool isSmall, {required bool isTimerView}) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      // No fill: the footer is a layout shell over the photograph. The
      // control pill below is what carries the media plate.
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, isSmall ? 10 : 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const SizedBox(height: 4),

              // ── Icon buttons row — light pill background ──────────────
              Builder(builder: (context) {
                final screenW = MediaQuery.of(context).size.width;
                // Icons sized as % of screen width, clamped so they stay
                // compact (close to the audio player's control sizes) on
                // small phones and don't balloon on tablets.
                final large = (screenW * 0.19).clamp(60.0, 76.0).toDouble();
                final small = (screenW * 0.135).clamp(44.0, 56.0).toDouble();

                final iconRow = isTimerView
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isRunning ||
                              _seconds > 0 ||
                              _targetSeconds > 0) ...[
                            _buildRoundBtn(
                              Icons.stop_rounded,
                              _isRunning ? _stopTimer : _resetTimer,
                              bg: colors.mediaControlPlate,
                              iconColor: colors.onMediaControl,
                              size: small,
                              label: _isRunning ? 'Stop' : 'Reset',
                            ),
                            SizedBox(width: screenW * 0.04),
                          ],
                          _buildRoundBtn(
                            _isRunning
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            _soundsLoading && !_isRunning
                                ? () {}
                                : (_isRunning ? _pauseTimer : _startTimer),
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: large,
                            label: _isRunning ? 'Pause' : 'Start meditation',
                          ),
                          if (!_isRunning && _seconds == 0) ...[
                            SizedBox(width: screenW * 0.04),
                            _buildRoundBtn(
                              Icons.timer_outlined,
                              _showDurationPicker,
                              bg: colors.mediaControlPlate,
                              iconColor: colors.onMediaControl,
                              size: small,
                              label: 'Set duration',
                            ),
                          ],
                        ],
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildRoundBtn(
                            Icons.timer_outlined,
                            _showDurationPicker,
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: small,
                            label: 'Set duration',
                          ),
                          SizedBox(width: screenW * 0.06),
                          _buildRoundBtn(
                            Icons.play_arrow_rounded,
                            _soundsLoading ? () {} : _startTimer,
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: large,
                            label: 'Start meditation',
                          ),
                          SizedBox(width: screenW * 0.06),
                          _buildRoundBtn(
                            Icons.bar_chart_rounded,
                            () => context.push('/meditation/history'),
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: small,
                            label: 'Meditation history',
                          ),
                        ],
                      );

                return Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: screenW * 0.05, vertical: isSmall ? 6 : 8),
                  decoration: BoxDecoration(
                    // The pill sits ON the photograph: media plate, not a
                    // theme surface, and the same in both palettes.
                    color: colors.mediaControlPlate.withValues(alpha: 0.70),
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(
                        color: colors.mediaControlPlate.withValues(alpha: 0.60),
                        width: 1),
                  ),
                  child: iconRow,
                );
              }),

              if (_soundsLoading) ...[
                const SizedBox(height: 6),
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2,
                      // token-exempt: spinner over the photograph
                      color: Colors.white),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Standard Material-icon circle button — matches the look of the
  /// play/pause control on the Sivoham audio player's now-playing screen:
  /// a solid circle with a soft drop shadow, sized proportionally so it
  /// scales cleanly on any screen. Unlike the audio player (which sits on a
  /// dark backdrop), this footer overlays a light, pale image region, so a
  /// thin saffron-tinted border is kept to give the circle a visible edge
  /// instead of relying on the shadow alone.
  Widget _buildRoundBtn(IconData icon, VoidCallback onTap,
      {required Color bg,
      required Color iconColor,
      double size = 52,
      required String label}) {
    return Semantics(
      label: label,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: bg,
            border: Border.all(
              color: iconColor.withValues(alpha: 0.35),
              width: (size * 0.025).clamp(1.2, 2.0),
            ),
            boxShadow: [
              BoxShadow(
                color: DesignTokens.of(context).colors.scrim,
                blurRadius: size * 0.22,
                offset: Offset(0, size * 0.08),
              ),
            ],
          ),
          child: Icon(icon, size: size * 0.5, color: iconColor),
        ),
      ),
    );
  }

  // Legacy helpers kept so _showDurationPicker / dialogs still compile ──────
  Widget _buildGlassButton(
          {required IconData icon,
          required VoidCallback onPressed,
          required Color color,
          required Color iconColor,
          double size = 60,
          required String label}) =>
      _buildRoundBtn(icon, onPressed,
          bg: color, iconColor: iconColor, label: label);

  Widget _buildControlButton(
          {required IconData icon,
          required VoidCallback onPressed,
          required Color color,
          required Color iconColor,
          double size = 60,
          required String label}) =>
      _buildRoundBtn(icon, onPressed,
          bg: color, iconColor: iconColor, label: label);

  Widget _buildInfoCard(
          {required IconData icon,
          required String message,
          required Color color,
          bool isSmall = false}) =>
      const SizedBox.shrink();
}

class _PresetSession {
  final String label;
  final String emoji;
  final int durationSecs;
  const _PresetSession(this.label, this.emoji, this.durationSecs);
}
