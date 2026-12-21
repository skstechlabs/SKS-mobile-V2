import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/localization_service.dart';
import '../auth/auth_state.dart';
import 'meditation_decision_dialog.dart';
import 'meditation_session_controller.dart';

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
  /// The session itself lives in a process-wide singleton, not in this State:
  /// a meditation has to survive navigating away, a rebuild and a locked
  /// screen. This page only renders it and forwards taps.
  final MeditationSessionController _controller = MeditationSessionController();

  // Last phase/pause pair this page rendered — used to skip no-op rebuilds.
  MeditationPhase _lastPhase = MeditationPhase.idle;
  PauseReason? _lastPauseReason;
  int _lastTarget = 0;

  bool _decisionDialogOpen = false;

  // Auth state — uses cached AuthState, works offline
  bool get _isLoggedIn => AuthState().isAuthenticated;

  // Animation
  late AnimationController _breathingController;
  late Animation<double> _breathingAnimation;

  @override
  void initState() {
    super.initState();
    _breathingController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _breathingAnimation = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _breathingController, curve: Curves.easeInOut),
    );

    _lastPhase = _controller.phase;
    _lastPauseReason = _controller.pauseReason;
    _lastTarget = _controller.targetSeconds;
    _controller.addListener(_onControllerChanged);
    // Loads the cues for the current language and reconciles a session that
    // may have finished while this page did not exist.
    _controller.ensurePrepared().then((_) {
      if (mounted) {
        setState(() {});
        // Re-entering the page on a session that is already running has to
        // re-take the wakelock this page's last dispose() gave up.
        _syncWakelock();
        _maybeShowDecision();
      }
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    WakelockPlus.disable();
    _breathingController.dispose();
    // Quietens the players only if nothing is in flight. The controller, its
    // players and its subscriptions outlive this page on purpose.
    unawaited(_controller.releaseIfIdle());
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final phase = _controller.phase;
    final reason = _controller.pauseReason;
    final target = _controller.targetSeconds;
    if (phase == _lastPhase &&
        reason == _lastPauseReason &&
        target == _lastTarget) {
      return;
    }
    _lastPhase = phase;
    _lastPauseReason = reason;
    _lastTarget = target;
    setState(() {});
    _syncWakelock();
    _maybeShowDecision();
  }

  /// The wakelock is page-scoped: the controller must never touch it, or a
  /// countdown ending here would switch off a wakelock another screen holds.
  void _syncWakelock() {
    if (_controller.phase == MeditationPhase.running) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
  }

  /// The single place a decision dialog is presented. Deliberately called
  /// from three sites (the listener, a post-frame callback in [build] and the
  /// `ensurePrepared` tail) — the guards make the extra calls harmless, and
  /// the post-frame one is what shows the dialog after an unlock or after
  /// returning from another route.
  void _maybeShowDecision() {
    if (!mounted) return;
    if (_decisionDialogOpen) return;
    if (_controller.phase != MeditationPhase.awaitingDecision) return;
    final result = _controller.pendingDecision;
    if (result == null) return;
    // Don't draw over the duration picker or another route in this navigator.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    // `ModalRoute.of` only speaks for the shell navigator this page lives in,
    // and it stays current when a top-level route (`/login`,
    // `/meditation/history`) is pushed onto the root navigator above the whole
    // shell. `showDialog` targets that root navigator, so without this gate a
    // non-dismissible dialog would re-appear on top of the login screen.
    if (Navigator.of(context, rootNavigator: true).canPop()) return;

    _decisionDialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _isLoggedIn
          ? MeditationDecisionDialog(result: result)
          : MeditationGuestDialog(
              result: result,
              onLogin: _goToLogin,
            ),
    ).whenComplete(() {
      _decisionDialogOpen = false;
      if (mounted) setState(() {});
    });
  }

  /// The guest dialog's Login action. The session stays in
  /// `awaitingDecision`, so the decision is re-offered when the user comes
  /// back — either here, if they backed out of the login screen without this
  /// page being torn down, or from `initState` on the next page entry after a
  /// successful login (which replaces the shell's child route).
  Future<void> _goToLogin() async {
    await context.push('/login');
    // The future resolves when the login route starts popping, so the root
    // navigator still reports it for the length of the exit transition; the
    // delay is what lets the gate in [_maybeShowDecision] see the real stack.
    // After a successful login this page is gone by then (the shell's child
    // route is replaced), and `mounted` is what stops a dialog being drawn
    // over the home screen.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    _maybeShowDecision();
  }

  /// Back (the app bar arrow, Android system back, iOS back gesture): ends
  /// any session in progress without saving, then returns home. A normal
  /// completion or the Stop button still goes through the save/discard
  /// decision dialog; this path never does.
  void _endSessionAndExit() {
    _controller.abandon();
    if (mounted) context.go('/');
  }

  void _resetTarget() => _controller.setTarget(0);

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
    final currentTarget = _controller.targetSeconds;
    int selectedHours = currentTarget ~/ 3600;
    int selectedMinutes = (currentTarget % 3600) ~/ 60;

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
              title: Text(context.tr('set_meditation_duration')),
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
                            tooltip: context.tr('increase_hours'),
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
                            tooltip: context.tr('decrease_hours'),
                            onPressed: () {
                              setDialogState(() {
                                selectedHours =
                                    selectedHours > 0 ? selectedHours - 1 : 23;
                              });
                            },
                          ),
                          // Bounded to the picker box's own 60lp width
                          // (Requirement 7.5): without it the label widens
                          // its Column at a large OS font size and the
                          // hours/minutes Row overflows the dialog.
                          SizedBox(
                            width: 60,
                            child: Text(context.tr('hours_label'),
                                style: const TextStyle(fontSize: 12),
                                textAlign: TextAlign.center),
                          ),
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
                            tooltip: context.tr('increase_minutes'),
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
                            tooltip: context.tr('decrease_minutes'),
                            onPressed: () {
                              setDialogState(() {
                                selectedMinutes = selectedMinutes > 0
                                    ? selectedMinutes - 1
                                    : 59;
                              });
                            },
                          ),
                          // Bounded to the picker box's own 60lp width
                          // (Requirement 7.5): without it the label widens
                          // its Column at a large OS font size and the
                          // hours/minutes Row overflows the dialog.
                          SizedBox(
                            width: 60,
                            child: Text(context.tr('minutes_label'),
                                style: const TextStyle(fontSize: 12),
                                textAlign: TextAlign.center),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.tr('cancel')),
                ),
                ElevatedButton(
                  // The "at least 1 minute" guard lives on the result handler
                  // below, so the preset chips — which pop straight past this
                  // button — go through it too.
                  onPressed: () {
                    Navigator.of(context).pop({
                      'hours': selectedHours,
                      'minutes': selectedMinutes,
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DesignTokens.of(context).colors.accentFill,
                    foregroundColor: DesignTokens.of(context).colors.onAccent,
                  ),
                  child: Text(context.tr('set_label')),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == null) return;

    final seconds = (result['hours']! * 3600) + (result['minutes']! * 60);
    if (seconds < 60) {
      if (mounted) {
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
      }
      return;
    }
    _controller.setTarget(seconds);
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
    // Show the timer screen whenever a session exists or a duration is set.
    final showTimer = _controller.phase != MeditationPhase.idle ||
        _controller.targetSeconds > 0;

    // Catches a session that finished while this page was not on screen —
    // after an unlock, or on returning from another route.
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowDecision());

    final AppColorTokens colors = DesignTokens.of(context).colors;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _endSessionAndExit();
      },
      child: Scaffold(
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
              tooltip: context.tr('back'),
              onPressed: _endSessionAndExit,
            ),
          ),
        ),
      ),
      extendBodyBehindAppBar: true,
      body: showTimer ? _buildTimerView(isSmall) : _buildHomeView(isSmall),
      ),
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
              _controller.phase == MeditationPhase.running
                  ? (0.85 + _breathingAnimation.value * 0.15)
                  : 1.0,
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
                  // Only the clock rebuilds every second; the controls hang
                  // off the controller's own (much rarer) notifications.
                  return ValueListenableBuilder<Duration>(
                    valueListenable: _controller.elapsedListenable,
                    builder: (context, elapsed, __) {
                      final target = _controller.targetSeconds;
                      // A targeted session counts down, an open-ended one up.
                      final shown = target > 0
                          ? (target - elapsed.inSeconds).clamp(0, target)
                          : elapsed.inSeconds;
                      return Text(
                        _formatDuration(shown),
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
                    },
                  );
                }),
              ),

              // Why the clock is frozen, when it is frozen by a call.
              if (_controller.phase == MeditationPhase.paused &&
                  _controller.pauseReason != PauseReason.user)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    context.tr('meditation_paused_interruption'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      // token-exempt: reads over the photograph
                      color: Colors.white,
                      fontSize: 14,
                      shadows: [
                        // The scrim is the token for "must beat the image,
                        // not the theme", so it needs no exemption here.
                        Shadow(
                            color: DesignTokens.of(context).colors.scrim,
                            blurRadius: 8),
                      ],
                    ),
                  ),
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

                final phase = _controller.phase;
                final isIdle = phase == MeditationPhase.idle;
                final isRunning = phase == MeditationPhase.running;
                final isPaused = phase == MeditationPhase.paused;

                final iconRow = isTimerView
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isIdle || _controller.targetSeconds > 0) ...[
                            _buildRoundBtn(
                              Icons.stop_rounded,
                              // While a session exists this ends it — even
                              // when paused, which used to destroy the
                              // session silently. Idle only clears the
                              // chosen duration.
                              isIdle ? _resetTarget : _controller.end,
                              bg: colors.mediaControlPlate,
                              iconColor: colors.onMediaControl,
                              size: small,
                              label: isIdle ? 'Reset' : 'Stop',
                            ),
                            SizedBox(width: screenW * 0.04),
                          ],
                          _buildRoundBtn(
                            isRunning
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            isRunning
                                ? _controller.pause
                                : isPaused
                                    ? _controller.resume
                                    : isIdle
                                        ? _controller.start
                                        : () {}, // ending / awaiting decision
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: large,
                            label: isRunning
                                ? 'Pause'
                                : isPaused
                                    ? 'Resume'
                                    : 'Start meditation',
                          ),
                          if (isIdle) ...[
                            SizedBox(width: screenW * 0.04),
                            _buildRoundBtn(
                              Icons.timer_outlined,
                              _showDurationPicker,
                              bg: colors.mediaControlPlate,
                              iconColor: colors.onMediaControl,
                              size: small,
                              label: context.tr('set_duration'),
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
                            label: context.tr('set_duration'),
                          ),
                          SizedBox(width: screenW * 0.06),
                          _buildRoundBtn(
                            Icons.play_arrow_rounded,
                            _controller.start,
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: large,
                            label: context.tr('start_meditation'),
                          ),
                          SizedBox(width: screenW * 0.06),
                          _buildRoundBtn(
                            Icons.bar_chart_rounded,
                            () => context.push('/meditation/history'),
                            bg: colors.mediaControlPlate,
                            iconColor: colors.onMediaControl,
                            size: small,
                            label: context.tr('meditation_history'),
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
