import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';
import 'package:uuid/uuid.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/bottom_chrome.dart';
import 'widgets/cloudflare_video_player.dart';
import 'widgets/native_hls_player.dart';
import 'widgets/secure_screen_wrapper.dart';

// Two regions, two rules.
//
//   - The PLAYER CHROME — the `Scaffold`'s black backdrop, its app bar,
//     the loading/error states drawn over it and the landscape overlay
//     controls — stays fixed black-and-white, because controls that sit
//     over video have to beat the video, which is neither light nor dark.
//     Every one of those literals carries a line-level
//     `// token-exempt: <reason>` suppression so the theme-token scan can
//     tell "deliberately fixed" from "not migrated yet"
//     (`.agents/tasks/dark-theme-overhaul/design.md` > "Audit tooling").
//   - EVERYTHING ELSE is ordinary themed chrome: the portrait "Video
//     Info" sheet below the player, the "Important Notes" card inside it,
//     the security and completion dialogs, and the progress snackbars.
//     These used to be a mix of `AppTheme.saffron`/`gold`/`beige` tints
//     with theme-derived text on top — the exact pairing that left text
//     unreadable in dark mode — and now read the token roles, with the
//     fixed warm panels taking `parchment` and its OWN bound foregrounds.

class DayVideoScreen extends StatefulWidget {
  final int dayId; // Keep for backward compatibility
  final int classId;
  final int dayNumber;
  final String dayTitle;
  final String level;

  const DayVideoScreen({
    super.key,
    required this.dayId,
    required this.classId,
    required this.dayNumber,
    required this.dayTitle,
    this.level = '',
  });

  @override
  State<DayVideoScreen> createState() => _DayVideoScreenState();
}

class _DayVideoScreenState extends State<DayVideoScreen>
    with WidgetsBindingObserver {
  final ApiService _apiService = ApiService();
  final String _sessionId = const Uuid().v4();

  bool _isLoading = true;
  String? _error;
  Map<String, dynamic>? _videoConfig;
  Timer? _trackingTimer;
  Timer? _screenRecordingTimer;
  int _lastTrackedPosition = 0;
  bool _hasStarted = false;
  bool _isCompleted = false;
  bool _isScreenRecording = false;
  bool _hasLoggedScreenRecording =
      false; // Prevent duplicate security event logging
  DateTime? _lastSecurityEventTime; // Debounce security events

  // CRITICAL: Cache the video player widget to prevent rebuilds during rotation
  Widget? _cachedVideoPlayer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Note: do NOT call _enableSecureMode here — it sets immersiveSticky which
    // conflicts with the video player's fullscreen toggle.
    _loadVideoConfig();
    _startScreenRecordingDetection();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    // Pause video when app goes to background (prevents screen recording)
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      debugPrint(
          '⚠️ App went to background - potential screen recording attempt');
      _logSecurityEvent('app_backgrounded');
    } else if (state == AppLifecycleState.resumed) {
      debugPrint('✅ App resumed');
      _checkScreenRecordingStatus();
    }
  }

  void _startScreenRecordingDetection() {
    // Check for screen recording every 2 seconds
    _screenRecordingTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _checkScreenRecordingStatus();
    });
  }

  Future<void> _checkScreenRecordingStatus() async {
    // Note: Flutter doesn't have direct API to detect screen recording
    // This is a placeholder for platform-specific implementation
    // You would need to use platform channels to implement this

    // For now, we log suspicious activity patterns
    // Only log once to prevent API spam
    if (_isScreenRecording && !_hasLoggedScreenRecording) {
      _hasLoggedScreenRecording = true; // Set flag to prevent duplicate logs
      _logSecurityEvent('screen_recording_detected');
      _showSecurityWarning();
    }
  }

  Future<void> _logSecurityEvent(String eventType) async {
    // Debounce: Don't log same event type within 5 seconds
    final now = DateTime.now();
    if (_lastSecurityEventTime != null &&
        now.difference(_lastSecurityEventTime!).inSeconds < 5) {
      debugPrint(
          '⏭️ Skipping duplicate security event: $eventType (debounced)');
      return;
    }

    _lastSecurityEventTime = now;

    try {
      debugPrint('🔒 Logging security event: $eventType');
      await _apiService.post(
        '/api/classes/days/${widget.dayId}/security-event',
        {
          'eventType': eventType,
          'sessionId': _sessionId,
          'timestamp': DateTime.now().toIso8601String(),
        },
      );
    } catch (e) {
      debugPrint('Error logging security event: $e');
    }
  }

  void _showSecurityWarning() {
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.security,
                color: DesignTokens.of(context).colors.error, size: 32),
            const SizedBox(width: 12),
            Flexible(child: Text(context.tr('security_warning'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('screen_recording_detected'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              context.tr('recording_prohibited_message'),
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 8),
            Text(context.tr('immediate_account_suspension'),
                style: const TextStyle(fontSize: 14)),
            Text(context.tr('legal_action_copyright'),
                style: const TextStyle(fontSize: 14)),
            Text(context.tr('loss_of_access_courses'),
                style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 12),
            Text(
              context.tr('incident_logged'),
              style: TextStyle(
                  fontSize: 14,
                  color: DesignTokens.of(context).colors.error,
                  fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.pop(); // Exit video screen
            },
            child: Text(context.tr('i_understand')),
          ),
        ],
      ),
    );
  }

  Future<void> _loadVideoConfig() async {
    try {
      debugPrint(
          '🎥 Loading video config for class ${widget.classId}, day ${widget.dayNumber}');

      // Get user's current language preference
      final currentLanguage = LocalizationService().currentLocale.languageCode;
      debugPrint('🌐 Using language: $currentLanguage');

      final response = await _apiService.get(
        '/api/classes-v2/classes/${widget.classId}/days/${widget.dayNumber}/video-config',
        queryParameters: {'language': currentLanguage},
      );

      debugPrint('📦 Video config response: $response');

      if (response['success'] == true) {
        final videoConfig = response['videoConfig'];

        // Detect streaming type
        final streamingType = videoConfig['streamingType'] ?? 'cloudflare';
        debugPrint('🎬 Streaming type: $streamingType');

        // Validate required fields based on streaming type
        if (streamingType == 'hls') {
          debugPrint('🔍 Validating HLS config...');
          if (videoConfig == null || videoConfig['hlsUrl'] == null) {
            debugPrint('❌ HLS validation failed - videoConfig: $videoConfig');
            setState(() {
              _error = 'HLS video configuration is incomplete. Missing hlsUrl.';
              _isLoading = false;
            });
            return;
          }
          debugPrint('✅ HLS URL found: ${videoConfig['hlsUrl']}');
          debugPrint(
              '📊 Video duration: ${videoConfig['videoDurationSeconds']}s');
          debugPrint('🔐 Allow skip: ${videoConfig['allowSkip']}');
          debugPrint(
              '⏮️ Last position: ${videoConfig['lastPositionSeconds']}s');
        } else {
          // Cloudflare Stream validation
          debugPrint('🔍 Validating Cloudflare Stream config...');
          if (videoConfig == null ||
              videoConfig['cloudflareVideoId'] == null ||
              videoConfig['cloudflareAccountId'] == null) {
            debugPrint(
                '❌ Cloudflare validation failed - videoConfig: $videoConfig');
            setState(() {
              _error =
                  'Video configuration is incomplete. Missing Cloudflare credentials.';
              _isLoading = false;
            });
            return;
          }
          debugPrint(
              '✅ Cloudflare Video ID: ${videoConfig['cloudflareVideoId']}');
          debugPrint(
              '✅ Cloudflare Account ID: ${videoConfig['cloudflareAccountId']}');
        }

        setState(() {
          _videoConfig = videoConfig;
          _isLoading = false;
        });
        debugPrint('✅ Video config loaded successfully');
        debugPrint('   Type: $streamingType');
        debugPrint('   Language: ${videoConfig['language']}');
        debugPrint('   Duration: ${videoConfig['videoDurationSeconds']}s');
        debugPrint('   Allow Skip: ${videoConfig['allowSkip']}');
        debugPrint('   Last Position: ${videoConfig['lastPositionSeconds']}s');
      } else {
        final errorMsg = response['message'] ?? 'Failed to load video';
        final errorCode = response['error_code'];

        debugPrint('❌ Failed to load video: $errorMsg (Code: $errorCode)');
        debugPrint('❌ Full response: $response');

        // Handle specific error cases with user-friendly messages
        if (errorCode == 'VIDEO_NOT_CONFIGURED') {
          setState(() {
            _error =
                'Video content is not available yet. Please try again later or contact support.';
            _isLoading = false;
          });
        } else if (errorCode == 'DAY_NOT_FOUND') {
          setState(() {
            _error = 'This day is not available in your selected language.';
            _isLoading = false;
          });
        } else if (errorCode == 'DAY_LOCKED') {
          setState(() {
            _error = 'This day is locked. Complete the previous day first.';
            _isLoading = false;
          });
        } else {
          setState(() {
            _error = 'Failed to load video: $errorMsg';
            _isLoading = false;
          });
        }
      }
    } catch (e, stackTrace) {
      debugPrint('❌ Error loading video config: $e');
      debugPrint('❌ Stack trace: $stackTrace');
      setState(() {
        _error =
            'Error loading video. Please check your connection and try again.';
        _isLoading = false;
      });
    }
  }

  Future<void> _markDayAsStarted() async {
    if (_hasStarted) return;

    try {
      await _apiService.post(
        '/api/classes/days/${widget.dayId}/start',
        {},
      );
      setState(() => _hasStarted = true);
    } catch (e) {
      debugPrint('Error marking day as started: $e');
    }
  }

  Future<void> _trackProgress(
      int positionSeconds, int durationSeconds, String eventType) async {
    // Don't track if already completed
    if (_isCompleted &&
        eventType != 'complete' &&
        !eventType.startsWith('milestone_')) {
      debugPrint('⏭️ Skipping tracking - already completed');
      return;
    }

    // ═══════════════════════════════════════════════════════════════
    // OPTIMIZED MILESTONE-BASED TRACKING
    // ═══════════════════════════════════════════════════════════════
    // Only make backend calls at critical milestones:
    // - 25% completion
    // - 50% completion
    // - 75% completion
    // - 90%+ completion (considered complete)
    // - Manual start/complete events
    //
    // This reduces from 1 call every 30s to only 4-5 calls total!
    // ═══════════════════════════════════════════════════════════════

    final isMilestone = eventType.startsWith('milestone_');
    final isStartOrComplete = eventType == 'start' || eventType == 'complete';

    // Only make backend calls for milestones or start/complete events
    if (!isMilestone && !isStartOrComplete) {
      debugPrint(
          '⏭️ Skipping non-milestone tracking: $eventType at ${positionSeconds}s');
      return;
    }

    try {
      debugPrint(
          '📡 Tracking MILESTONE: $eventType at ${positionSeconds}s / ${durationSeconds}s (${(positionSeconds / durationSeconds * 100).toStringAsFixed(1)}%)');

      final response = await _apiService.post(
        '/api/classes/days/${widget.dayId}/track',
        {
          'eventType': eventType,
          'positionSeconds': positionSeconds,
          'durationSeconds': durationSeconds,
          'sessionId': _sessionId,
          'deviceInfo': {
            'platform': Theme.of(context).platform.toString(),
            'userAgent': 'Flutter Mobile App',
          },
        },
      );

      if (response['success'] == true) {
        // Log milestones reached
        final milestonesReached = response['milestonesReached'] as List?;
        if (milestonesReached != null && milestonesReached.isNotEmpty) {
          debugPrint(
              '🎯 Backend confirmed milestones: ${milestonesReached.join('%, ')}%');

          // Show toast for 50% milestone
          if (mounted && milestonesReached.contains(50)) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.star,
                        color: DesignTokens.of(context).colors.secondaryText,
                        size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                          '${context.tr('halfway_there')}! 50% ${context.tr('completed')}'),
                    ),
                  ],
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }

        // Check for day completion
        if (response['dayCompleted'] == true && !_isCompleted) {
          setState(() => _isCompleted = true);

          final classCompleted = response['classCompleted'] ?? false;
          final completedAt = response['completedAt'] as String?;
          final nextDayInfo = response['nextDay'] as Map<String, dynamic>?;
          final nextLevelInfo = response['nextLevel'] as Map<String, dynamic>?;
          final levelInfo = response['levelInfo'] as Map<String, dynamic>?;

          debugPrint('🎉 Day completed! Class completed: $classCompleted');

          // Show toast notification
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle,
                        color: DesignTokens.of(context).colors.success,
                        size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        classCompleted
                            ? '${context.tr('congratulations')}! ${context.tr('class_completed')}'
                            : '${context.tr('congratulations')}! ${context.tr('day_completed')}',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                duration: const Duration(seconds: 3),
              ),
            );

            // Wait a moment before showing dialog so toast is visible
            Future.delayed(const Duration(milliseconds: 500), () {
              if (mounted) {
                _showCompletionDialog(
                  classCompleted: classCompleted,
                  completedAt: completedAt,
                  nextDayInfo: nextDayInfo,
                  nextLevelInfo: nextLevelInfo,
                  levelInfo: levelInfo,
                );
              }
            });
          }
        }
      }
    } catch (e) {
      debugPrint('❌ Error tracking progress: $e');

      // Show error toast only for important events
      if (mounted && (isStartOrComplete || eventType.contains('milestone'))) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline,
                    size: 20, color: DesignTokens.of(context).colors.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                      '${context.tr('error')}: ${context.tr('failed_to_save_progress')}'),
                ),
              ],
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _showCompletionDialog({
    required bool classCompleted,
    String? completedAt,
    Map<String, dynamic>? nextDayInfo,
    Map<String, dynamic>? nextLevelInfo,
    Map<String, dynamic>? levelInfo,
  }) {
    // Parse completion time
    DateTime? completionTime;
    if (completedAt != null) {
      try {
        completionTime = DateTime.parse(completedAt);
      } catch (e) {
        debugPrint('Error parsing completion time: $e');
      }
    }

    // Parse next unlock time
    DateTime? nextUnlockTime;
    if (nextDayInfo != null && nextDayInfo['willUnlockAt'] != null) {
      try {
        nextUnlockTime = DateTime.parse(nextDayInfo['willUnlockAt']);
      } catch (e) {
        debugPrint('Error parsing unlock time: $e');
      }
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.check_circle,
                color: DesignTokens.of(context).colors.primary, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(classCompleted
                  ? context.tr('class_completed')
                  : context.tr('day_completed')),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Completion message
              Text(
                classCompleted
                    ? '${context.tr('congratulations_completed_class')} ${widget.dayTitle}!'
                    : '${context.tr('congratulations_completed')} ${widget.dayTitle}.',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),

              // Completion timestamp
              if (completionTime != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: DesignTokens.of(context)
                        .colors
                        .success
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: DesignTokens.of(context)
                            .colors
                            .success
                            .withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.access_time,
                          size: 18,
                          color: DesignTokens.of(context).colors.success),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Completed at: ${_formatDateTime(completionTime)}',
                          style: TextStyle(
                            fontSize: 13,
                            color: DesignTokens.of(context).colors.success,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Class completion info
              if (classCompleted) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: DesignTokens.of(context)
                        .colors
                        .primary
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: DesignTokens.of(context)
                          .colors
                          .primary
                          .withValues(alpha: 0.3),
                      width: 2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.celebration,
                              color: DesignTokens.of(context).colors.primary,
                              size: 24),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              context.tr('all_days_completed'),
                              style: TextStyle(
                                fontSize: 14,
                                color: DesignTokens.of(context)
                                    .colors
                                    .accentText,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (levelInfo != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '${levelInfo['level']} - ${levelInfo['title']}',
                          style: TextStyle(
                            fontSize: 13,
                            color: DesignTokens.of(context).colors.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          'Completed ${levelInfo['completedDays']}/${levelInfo['totalDays']} days',
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                DesignTokens.of(context).colors.onSurfaceMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Next level info
                if (nextLevelInfo != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      // Informational, not a status: the elevated surface
                      // step with the palette's own divider around it.
                      color: DesignTokens.of(context).colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: DesignTokens.of(context).colors.divider),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.arrow_forward,
                                size: 20,
                                color: DesignTokens.of(context).colors.primary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                context.tr('next_level_unlocked'),
                                style: TextStyle(
                                  fontSize: 14,
                                  color: DesignTokens.of(context)
                                      .colors
                                      .accentText,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${nextLevelInfo['level']} - ${nextLevelInfo['title']}',
                          style: TextStyle(
                            fontSize: 13,
                            color: DesignTokens.of(context).colors.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (nextLevelInfo['isUnlocked'] == true)
                          Text(
                            context.tr('you_can_start_now'),
                            style: TextStyle(
                              fontSize: 12,
                              color: DesignTokens.of(context).colors.accentText,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ] else ...[
                // Next day info
                if (nextDayInfo != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      // A fixed warm inset panel, so every foreground
                      // inside it comes from parchment's bound pair.
                      color: DesignTokens.of(context).colors.parchment,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color:
                              DesignTokens.of(context).colors.parchmentBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.lock_clock,
                                color: DesignTokens.of(context)
                                    .colors
                                    .secondaryText,
                                size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Next Day: Day ${nextDayInfo['dayNumber']}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color:
                                      DesignTokens.of(context).colors.onParchment,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          nextDayInfo['title'] ?? '',
                          style: TextStyle(
                            fontSize: 13,
                            color: DesignTokens.of(context).colors.onParchment,
                          ),
                        ),
                        if (nextUnlockTime != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: DesignTokens.of(context)
                                  .colors
                                  .secondary
                                  .withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.schedule,
                                    size: 16,
                                    color: DesignTokens.of(context)
                                        .colors
                                        .secondaryText),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Will unlock at: ${_formatDateTime(nextUnlockTime)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: DesignTokens.of(context)
                                          .colors
                                          .onParchment,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _getTimeUntilUnlock(nextUnlockTime),
                            style: TextStyle(
                              fontSize: 11,
                              color: DesignTokens.of(context)
                                  .colors
                                  .onParchmentMuted,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: DesignTokens.of(context)
                                  .colors
                                  .warning
                                  .withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline,
                                    size: 16,
                                    color:
                                        DesignTokens.of(context).colors.warning),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Next day will unlock after ${nextDayInfo['hoursUntilUnlock'] ?? 24} hours',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: DesignTokens.of(context)
                                          .colors
                                          .onParchment,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.pop(); // Go back to class days list
            },
            child: Text(context.tr('continue')),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime dateTime) {
    final now = DateTime.now();
    final localTime = dateTime.toLocal();

    if (localTime.year == now.year &&
        localTime.month == now.month &&
        localTime.day == now.day) {
      // Today - show time only
      return '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';
    } else {
      // Different day - show date and time
      return '${localTime.day}/${localTime.month}/${localTime.year} ${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';
    }
  }

  String _getTimeUntilUnlock(DateTime unlockTime) {
    final now = DateTime.now();
    final difference = unlockTime.difference(now);

    if (difference.isNegative) {
      return 'Available now!';
    }

    final hours = difference.inHours;
    final minutes = difference.inMinutes % 60;

    if (hours > 0) {
      return 'Unlocks in $hours hour${hours > 1 ? 's' : ''} ${minutes} minute${minutes != 1 ? 's' : ''}';
    } else {
      return 'Unlocks in $minutes minute${minutes != 1 ? 's' : ''}';
    }
  }

  int _parseIntSafely(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is double) return value.toInt();
    return 0;
  }

  /// Build video player based on streaming type
  /// Uses a single instance with key to prevent rebuilds
  /// CRITICAL: Cached to prevent recreation during orientation changes
  Widget _buildVideoPlayer() {
    // Return cached player if available (prevents rebuilds during rotation)
    if (_cachedVideoPlayer != null) {
      return _cachedVideoPlayer!;
    }

    final streamingType = _videoConfig!['streamingType'] ?? 'cloudflare';
    final videoDuration =
        _parseIntSafely(_videoConfig!['videoDurationSeconds']);

    Widget player;
    if (streamingType == 'hls') {
      // Use native HLS Video Player (video_player + chewie) - works with SSL
      player = NativeHLSPlayer(
        key: const ValueKey('native_hls_player'),
        hlsUrl: _videoConfig!['hlsUrl']?.toString() ?? '',
        thumbnailUrl: _videoConfig!['thumbnailUrl']?.toString(),
        lastPositionSeconds:
            _parseIntSafely(_videoConfig!['lastPositionSeconds']),
        allowSkip: _videoConfig!['allowSkip'] == true,
        onStart: _markDayAsStarted,
        onProgress: _trackProgress,
        onComplete: () {
          _trackProgress(videoDuration, videoDuration, 'complete');
        },
      );
    } else {
      // Use Cloudflare Video Player (backward compatibility)
      player = CloudflareVideoPlayer(
        key: const ValueKey('cloudflare_player'), // Preserve player instance
        videoId: _videoConfig!['cloudflareVideoId']?.toString() ?? '',
        accountId: _videoConfig!['cloudflareAccountId']?.toString() ?? '',
        lastPositionSeconds: 0,
        allowSkip: _videoConfig!['allowSkip'] == true,
        onStart: _markDayAsStarted,
        onProgress: _trackProgress,
        onComplete: () {
          _trackProgress(videoDuration, videoDuration, 'complete');
        },
      );
    }

    // Cache the player to prevent rebuilds
    _cachedVideoPlayer = player;
    return player;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _trackingTimer?.cancel();
    _screenRecordingTimer?.cancel();
    _cachedVideoPlayer = null; // Clear cache
    _disableSecureMode();
    super.dispose();
  }

  Future<void> _disableSecureMode() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
        overlays: SystemUiOverlay.values,
      );
    } catch (e) {
      debugPrint('Error disabling secure mode: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return SecureScreenWrapper(
      child: Scaffold(
        // token-exempt: player chrome over video, correct in both themes
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false, // Prevent rebuilds on keyboard
        // Hide AppBar in landscape — video fills the screen
        appBar: isLandscape
            ? null
            : AppBar(
                // token-exempt: player chrome over video
                backgroundColor: Colors.black,
                // token-exempt: player chrome over video
                foregroundColor: Colors.white,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back,
                      // token-exempt: player chrome over video
                      color: Colors.white),
                  tooltip: context.tr('back'),
                  onPressed: () => context.pop(),
                ),
              ),
        body: _buildBody(isLandscape: isLandscape),
      ),
    );
  }

  Widget _buildBody({bool isLandscape = false}) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
            // token-exempt: player chrome over video
            color: Colors.white),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline,
                  // token-exempt: error state on the player's black backdrop
                  color: Colors.red,
                  size: 64),
              const SizedBox(height: 16),
              Text(
                context.tr('video_player_error'),
                style: const TextStyle(
                  // token-exempt: player chrome over video
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(
                    // token-exempt: player chrome over video
                    color: Colors.white70,
                    fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Day ID: ${widget.dayId}',
                style: const TextStyle(
                    // token-exempt: player chrome over video
                    color: Colors.white54,
                    fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: () {
                      setState(() {
                        _isLoading = true;
                        _error = null;
                      });
                      _loadVideoConfig();
                    },
                    icon: const Icon(Icons.refresh),
                    label: Text(context.tr('retry')),
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          DesignTokens.of(context).colors.accentFill,
                      foregroundColor: DesignTokens.of(context).colors.onAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: () => context.pop(),
                    icon: const Icon(Icons.arrow_back),
                    label: Text(context.tr('go_back')),
                    style: ElevatedButton.styleFrom(
                      // token-exempt: player chrome over video
                      backgroundColor: Colors.white24,
                      // token-exempt: player chrome over video
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final videoPlayer = _buildVideoPlayer();

    // In landscape: video fills the entire screen, no info panel
    if (isLandscape) {
      return SafeArea(
        child: Stack(
          children: [
            // Video player fills entire screen - SAME INSTANCE as portrait
            Positioned.fill(
              child: Container(
                // token-exempt: letterboxing around the video itself
                color: Colors.black,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: videoPlayer, // Reuse same player instance
                  ),
                ),
              ),
            ),
            // Back button overlay in landscape (top-left)
            Positioned(
              top: 8,
              left: 8,
              child: Semantics(
                label: context.tr('back'),
                button: true,
                child: GestureDetector(
                  onTap: () {
                    // Rotate back to portrait when back is pressed
                    SystemChrome.setPreferredOrientations([
                      DeviceOrientation.portraitUp,
                    ]).then((_) => context.pop());
                  },
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      // token-exempt: fullscreen overlay control over video
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.arrow_back,
                        // token-exempt: fullscreen overlay control over video
                        color: Colors.white,
                        size: 22),
                  ),
                ),
              ),
            ),
            // Fullscreen exit hint (top-right)
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  // token-exempt: fullscreen overlay control over video
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.screen_rotation,
                        // token-exempt: fullscreen overlay hint over video
                        color: Colors.white70,
                        size: 16),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.tr('rotate_to_exit_fullscreen'),
                        style: TextStyle(
                          // token-exempt: fullscreen overlay hint over video
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Portrait mode: video + info panel
    return Column(
      children: [
        // Video Player
        Container(
          // token-exempt: letterboxing around the video itself
          color: Colors.black,
          child: videoPlayer,
        ),

        // Video Info
        Expanded(
          child: Container(
            color: contentSurface(context),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            // The info panel's bottom padding used to be a flat 20, which
            // sits INSIDE the bottom chrome: this screen is pushed over the
            // shell, so `BottomChromeInset` resolves to the footer's
            // measured height (132lp at 2.0x text scale on a gesture-nav
            // Pixel 9) and the last important note stayed behind the
            // footer. Reserving the measured height keeps the same 20lp
            // visual gap below the last line while clearing the chrome.
            child: SingleChildScrollView(
              padding:
                  EdgeInsets.only(bottom: 20 + bottomContentInset(context)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.dayTitle,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: contentTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: DesignTokens.of(context)
                              .colors
                              .primary
                              .withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Day ${widget.dayNumber}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: DesignTokens.of(context).colors.accentText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        Icons.access_time,
                        size: 16,
                        color: contentTextSecondary(context),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${_parseIntSafely(_videoConfig!['videoDurationSeconds']) ~/ 60} ${context.tr('min')}',
                          style: TextStyle(
                            fontSize: 14,
                            color: contentTextSecondary(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Important Notes
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      // A fixed warm inset panel: `_buildNote`'s text below
                      // comes from parchment's own bound foregrounds, which
                      // is what makes this card legible in dark mode.
                      color: DesignTokens.of(context).colors.parchment,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: DesignTokens.of(context).colors.parchmentBorder,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: DesignTokens.of(context)
                                  .colors
                                  .secondaryText,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                context.tr('important_notes'),
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: DesignTokens.of(context)
                                      .colors
                                      .onParchment,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _buildNote(
                          context.tr('watch_complete_video'),
                        ),
                        _buildNote(
                          context.tr('next_day_unlock_after_24h'),
                        ),
                        if (!(_videoConfig!['allowSkip'] ?? false))
                          _buildNote(
                            context.tr('video_seeking_disabled'),
                          ),
                        _buildNote(
                          context.tr('progress_auto_saved'),
                        ),
                        _buildNote(
                          context.tr('screen_recording_monitored'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNote(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 6),
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: DesignTokens.of(context).colors.secondaryText,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                color: DesignTokens.of(context).colors.onParchmentMuted,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
