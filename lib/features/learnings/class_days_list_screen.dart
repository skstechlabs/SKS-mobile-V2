import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/bottom_chrome.dart';
import 'classes_coming_soon_dialog.dart';

class ClassDaysListScreen extends StatefulWidget {
  final int classId;
  final String classTitle;
  final String level;

  const ClassDaysListScreen({
    super.key,
    required this.classId,
    required this.classTitle,
    required this.level,
  });

  @override
  State<ClassDaysListScreen> createState() => _ClassDaysListScreenState();
}

class _ClassDaysListScreenState extends State<ClassDaysListScreen> {
  final ApiService _apiService = ApiService();
  bool _isLoading = true;
  bool _isEnrolling = false;
  String? _error;
  List<Map<String, dynamic>> _days = [];
  bool _isEnrolled = false;

  @override
  void initState() {
    super.initState();
    _loadDays();
  }

  Future<void> _loadDays() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      debugPrint('📚 Loading days for class ${widget.classId}');

      // Auto-enroll in Level 1 if not yet enrolled — Level 1 is always free
      if (widget.classId == 1) {
        await _apiService.post(
            '/api/classes/1/enroll', {}).catchError((_) => <String, dynamic>{});
      }

      final currentLanguage = LocalizationService().currentLocale.languageCode;
      debugPrint('🌐 Using language: $currentLanguage');

      final response = await _apiService.get(
        '/api/classes-v2/${widget.classId}/days',
        queryParameters: {'language': currentLanguage},
      );

      debugPrint('📦 Days response: $response');

      if (response['success'] == true) {
        final daysData = response['days'];
        if (daysData == null) {
          setState(() {
            _error = 'No days data received from server';
            _isLoading = false;
          });
          return;
        }

        setState(() {
          _days = List<Map<String, dynamic>>.from(daysData);
          _isEnrolled =
              _days.isNotEmpty && _days.any((d) => d['isUnlocked'] == true);
          _isLoading = false;
        });
        debugPrint('✅ Loaded ${_days.length} days, enrolled: $_isEnrolled');
      } else if (response['isBlocked'] == true) {
        // User is blocked from accessing classes
        setState(() {
          _isLoading = false;
          _error = null;
        });

        if (mounted) {
          _showUserBlockedDialog(
            reason: response['blockInfo']?['reason'] ??
                'Your account has been blocked',
            blockType: response['blockInfo']?['type'] ?? 'permanent',
            expiresAt: response['blockInfo']?['expiresAt'],
          );
        }
      } else if (response['isRestricted'] == true) {
        // User is restricted from this specific class
        setState(() {
          _isLoading = false;
          _error = null;
        });

        if (mounted) {
          _showClassRestrictedDialog(
            reason: response['restrictionInfo']?['reason'] ??
                'You are restricted from accessing this class',
            restrictionType:
                response['restrictionInfo']?['type'] ?? 'specific_class',
            expiresAt: response['restrictionInfo']?['expiresAt'],
          );
        }
      } else if (response['levelLocked'] == true) {
        // Level is locked due to level_unlock_minutes timing
        final minutesUntilUnlock = response['minutesUntilUnlock'] ?? 0;
        final hoursUntilUnlock = response['hoursUntilUnlock'] ?? 0;
        final levelUnlockMinutes = response['levelUnlockMinutes'] ?? 1440;

        setState(() {
          _isLoading = false;
          _error = null;
        });

        // Show level locked dialog
        if (mounted) {
          _showLevelLockedDialog(
            minutesUntilUnlock: minutesUntilUnlock,
            hoursUntilUnlock: hoursUntilUnlock,
            levelUnlockMinutes: levelUnlockMinutes,
          );
        }
      } else {
        final errorMsg = response['message'] ?? 'Failed to load days';
        debugPrint('❌ Failed to load days: $errorMsg');
        setState(() {
          _error = errorMsg;
          _isLoading = false;
        });
      }
    } catch (e, stackTrace) {
      debugPrint('❌ Error loading days: $e');
      debugPrint('Stack trace: $stackTrace');
      setState(() {
        _error = 'Error loading days. Please check your connection.';
        _isLoading = false;
      });
    }
  }

  void _showUserBlockedDialog({
    required String reason,
    required String blockType,
    String? expiresAt,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.block,
                color: DesignTokens.of(context).colors.error, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(context.tr('account_blocked')),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('account_blocked_message'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DesignTokens.of(context)
                    .colors
                    .error
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DesignTokens.of(context)
                      .colors
                      .error
                      .withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('reason_label'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reason,
                    style: const TextStyle(fontSize: 14),
                  ),
                  if (blockType == 'temporary' && expiresAt != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      context.tr('block_type_label'),
                      style:
                          const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Temporary (expires: ${_formatDateTime(expiresAt)})',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Text(
                      context.tr('block_type_permanent'),
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: DesignTokens.of(context).colors.error),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              context.tr('contact_support_if_mistake_short'),
              style: TextStyle(fontSize: 12, color: contentTextSecondary(context)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.pop(); // Go back to classes list
            },
            child: Text(context.tr('go_back')),
          ),
        ],
      ),
    );
  }

  void _showClassRestrictedDialog({
    required String reason,
    required String restrictionType,
    String? expiresAt,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning,
                color: DesignTokens.of(context).colors.warning, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(context.tr('access_restricted')),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('class_access_restricted_message'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DesignTokens.of(context)
                    .colors
                    .warning
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DesignTokens.of(context)
                      .colors
                      .warning
                      .withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('reason_label'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reason,
                    style: const TextStyle(fontSize: 14),
                  ),
                  if (expiresAt != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Restriction expires: ${_formatDateTime(expiresAt)}',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Text(
                      context.tr('permanent_restriction_message'),
                      style:
                          const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              context.tr('contact_support_more_info'),
              style: TextStyle(fontSize: 12, color: contentTextSecondary(context)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.pop(); // Go back to classes list
            },
            child: Text(context.tr('go_back')),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(String isoString) {
    try {
      final dateTime = DateTime.parse(isoString);
      return '${dateTime.day}/${dateTime.month}/${dateTime.year} ${dateTime.hour}:${dateTime.minute.toString().padLeft(2, '0')}';
    } catch (e) {
      return isoString;
    }
  }

  void _showLevelLockedDialog({
    required int minutesUntilUnlock,
    required int hoursUntilUnlock,
    required int levelUnlockMinutes,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.lock_clock,
                color: DesignTokens.of(context).colors.secondaryText,
                size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(context.tr('level_locked')),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('level_not_accessible'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              'You must wait ${_formatUnlockTime(minutesUntilUnlock)} after completing the previous level before accessing this content.',
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                // A fixed warm inset panel, so its text comes from the
                // panel's own bound foreground rather than the dialog's.
                color: DesignTokens.of(context).colors.parchment,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DesignTokens.of(context).colors.parchmentBorder,
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.access_time,
                      color: DesignTokens.of(context).colors.secondaryText,
                      size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Unlocks in: ${_formatUnlockTime(minutesUntilUnlock)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: DesignTokens.of(context).colors.onParchment,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'This waiting period is designed to give you time to integrate the teachings from the previous level.',
              style: TextStyle(fontSize: 12, color: contentTextSecondary(context)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.pop(); // Go back to classes list
            },
            child: Text(context.tr('go_back')),
          ),
        ],
      ),
    );
  }

  String _formatUnlockTime(int minutes) {
    if (minutes < 60) {
      return '$minutes minutes';
    } else {
      final hours = (minutes / 60).floor();
      final remainingMinutes = minutes % 60;
      if (remainingMinutes == 0) {
        return '$hours ${hours == 1 ? 'hour' : 'hours'}';
      } else {
        return '$hours ${hours == 1 ? 'hour' : 'hours'} $remainingMinutes minutes';
      }
    }
  }

  Future<void> _enrollInClass() async {
    setState(() => _isEnrolling = true);

    try {
      final response = await _apiService.post(
        '/api/classes/${widget.classId}/enroll',
        {},
      );

      if (!mounted) return;

      if (response['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.check_circle_outline,
              DesignTokens.of(context).colors.success,
              'Successfully enrolled! Day 1 is now unlocked.',
            ),
          ),
        );
        // Reload days to show unlocked status
        await _loadDays();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.error_outline,
              DesignTokens.of(context).colors.error,
              response['message'] ?? 'Enrollment failed',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: _snackContent(
            Icons.error_outline,
            DesignTokens.of(context).colors.error,
            'Error: $e',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isEnrolling = false);
      }
    }
  }

  /// A snackbar's content row.
  ///
  /// These used to paint their own saffron/red plate under the themed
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

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.level,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.accentText,
              ),
            ),
            Text(
              widget.classTitle,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: contentTextSecondary(context)),
            ),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: colors.error,
                          size: 64,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          style: const TextStyle(fontSize: 16),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        ElevatedButton(
                          onPressed: _loadDays,
                          child: Text(context.tr('retry')),
                        ),
                      ],
                    ),
                  ),
                )
              : _days.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.video_library_outlined,
                              size: 64,
                              color: contentTextSecondary(context),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              context.tr('no_days_available_yet'),
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              context.tr('videos_added_soon'),
                              style: TextStyle(color: contentTextSecondary(context)),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        // Enrollment banner if not enrolled
                        if (!_isEnrolled)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  colors.primary.withValues(alpha: 0.10),
                                  colors.secondary.withValues(alpha: 0.10),
                                ],
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.lock_outline,
                                  size: 48,
                                  color: colors.primary,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  context.tr('enroll_to_start_learning'),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  context.tr('get_access_all_video_lessons'),
                                  style:
                                      TextStyle(color: colors.onSurfaceMuted),
                                ),
                                const SizedBox(height: 16),
                                ElevatedButton(
                                  onPressed:
                                      _isEnrolling ? null : _enrollInClass,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: colors.accentFill,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                      vertical: 16,
                                    ),
                                  ),
                                  child: _isEnrolling
                                      ? SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            color: colors.onAccent,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(
                                          context.tr('enroll_now'),
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: colors.onAccent,
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ),

                        // Days list
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.all(16).copyWith(
                                bottom: 16 + bottomContentInset(context)),
                            itemCount: _days.length,
                            itemBuilder: (context, index) {
                              final day = _days[index];
                              return _buildDayCard(day);
                            },
                          ),
                        ),
                      ],
                    ),
    );
  }

  Widget _buildDayCard(Map<String, dynamic> day) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final isUnlocked = day['isUnlocked'] == true;
    final isCompleted = day['isCompleted'] == true;
    final dayNumber = day['dayNumber'] as int? ?? 1;

    // Safe parsing of hoursUntilUnlock - handle both int and string
    int? hoursUntilUnlock;
    if (day['minutesUntilUnlock'] != null) {
      final minutes = day['minutesUntilUnlock'] is int
          ? day['minutesUntilUnlock'] as int
          : int.tryParse(day['minutesUntilUnlock'].toString()) ?? 0;
      hoursUntilUnlock = (minutes / 60).ceil();
    }

    // Safe parsing of stats
    final completionPercentage =
        (day['completionPercentage'] as num?)?.toDouble() ?? 0.0;
    final watchTimeSeconds = (day['watchTimeSeconds'] as num?)?.toInt() ?? 0;
    final completedAt = day['completedAt'] as String?;
    final startedAt = day['startedAt'] as String?;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: contentSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCompleted
              ? colors.primary.withValues(alpha: 0.3)
              : contentDivider(context),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadowColor,
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        // token-exempt: no fill; ink paints the Container's own decoration
        color: Colors.transparent,
        child: InkWell(
          onTap: isUnlocked
              ? () {
                  if (showClassesComingSoonDialog(context)) return;
                  // Safely get day ID, class ID, and day number
                  final dayId = day['id']?.toString() ?? '0';
                  final dayNumber = day['dayNumber']?.toString() ?? '1';
                  final title = day['title']?.toString() ?? 'Video';
                  final classIdStr = widget.classId.toString();

                  context.push(
                    '/classes/days/$dayId/video?title=${Uri.encodeComponent(title)}&dayNumber=$dayNumber&classId=$classIdStr&level=${Uri.encodeComponent(widget.level)}',
                  );
                }
              : () {
                  // 🆕 Show detailed lock info when tapping locked day
                  _showLockedDayDialog(day, hoursUntilUnlock);
                },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Icon
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? colors.primary.withValues(alpha: 0.10)
                        : isUnlocked
                            ? colors.secondary.withValues(alpha: 0.10)
                            : contentDivider(context).withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isCompleted
                        ? Icons.check_circle
                        : isUnlocked
                            ? Icons.play_circle_outline
                            : Icons.lock_outline,
                    color: isCompleted
                        ? colors.primary
                        : isUnlocked
                            ? colors.secondaryText
                            : contentTextSecondary(context),
                    size: 32,
                  ),
                ),
                const SizedBox(width: 16),

                // Content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        day['title'],
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isUnlocked
                              ? contentTextPrimary(context)
                              : contentTextSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (day['description'] != null)
                        Text(
                          day['description'],
                          style: TextStyle(
                            fontSize: 13,
                            color: isUnlocked
                                ? contentTextSecondary(context)
                                : contentTextSecondary(context)
                                    .withValues(alpha: 0.6),
                          ),
                        ),
                      const SizedBox(height: 8),

                      // Status badge and stats
                      if (isCompleted)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildStatusBadge(
                              'Completed',
                              colors.accentText,
                              Icons.check_circle,
                            ),
                            if (completedAt != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Completed: ${_formatDate(completedAt)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: contentTextSecondary(context),
                                ),
                              ),
                            ],
                            if (watchTimeSeconds > 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Watch time: ${_formatWatchTime(watchTimeSeconds)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: contentTextSecondary(context),
                                ),
                              ),
                            ],
                          ],
                        )
                      else if (isUnlocked)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (completionPercentage > 0)
                              _buildStatusBadge(
                                '${completionPercentage.toStringAsFixed(0)}% watched',
                                colors.secondaryText,
                                Icons.play_circle_outline,
                              )
                            else
                              _buildStatusBadge(
                                'Start watching',
                                colors.secondaryText,
                                Icons.play_circle_outline,
                              ),
                            if (startedAt != null &&
                                completionPercentage > 0) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Started: ${_formatDate(startedAt)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: contentTextSecondary(context),
                                ),
                              ),
                            ],
                            if (watchTimeSeconds > 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Watch time: ${_formatWatchTime(watchTimeSeconds)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: contentTextSecondary(context),
                                ),
                              ),
                            ],
                          ],
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (hoursUntilUnlock != null &&
                                hoursUntilUnlock > 0)
                              _buildStatusBadge(
                                'Unlocks in ${_formatUnlockTime(hoursUntilUnlock * 60)}',
                                contentTextSecondary(context),
                                Icons.lock_clock,
                              )
                            else if (dayNumber == 1)
                              _buildStatusBadge(
                                'Enroll to unlock',
                                contentTextSecondary(context),
                                Icons.lock_outline,
                              )
                            else
                              _buildStatusBadge(
                                'Complete previous day',
                                contentTextSecondary(context),
                                Icons.lock_outline,
                              ),
                            // 🆕 Add notification hint
                            if (!isUnlocked && dayNumber > 1) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    Icons.notifications_outlined,
                                    size: 12,
                                    color: contentTextSecondary(context)
                                        .withValues(alpha: 0.7),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'You\'ll be notified when unlocked',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: contentTextSecondary(context)
                                            .withValues(alpha: 0.7),
                                        fontStyle: FontStyle.italic,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),

                // Arrow icon or info icon
                Icon(
                  isUnlocked ? Icons.arrow_forward_ios : Icons.info_outline,
                  size: 16,
                  color: contentTextSecondary(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 🆕 Show detailed info when tapping locked day
  void _showLockedDayDialog(Map<String, dynamic> day, int? hoursUntilUnlock) {
    final dayNumber = day['dayNumber'] as int? ?? 1;
    final title = day['title'] as String? ?? 'Day $dayNumber';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.lock_clock,
                color: DesignTokens.of(context).colors.secondaryText,
                size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Day $dayNumber Locked',
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),

            // Lock reason
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                // Fixed warm inset panel: its text comes from the panel's
                // own bound foreground, not the dialog's.
                color: DesignTokens.of(context).colors.parchment,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DesignTokens.of(context).colors.parchmentBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.info_outline,
                          size: 18,
                          color:
                              DesignTokens.of(context).colors.secondaryText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr('why_is_this_locked'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color:
                                DesignTokens.of(context).colors.onParchment,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (dayNumber == 1)
                    Text(
                      context.tr('enroll_to_watch_videos'),
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              DesignTokens.of(context).colors.onParchment),
                    )
                  else if (hoursUntilUnlock != null && hoursUntilUnlock > 0)
                    Text(
                      'This day will unlock ${_formatUnlockTime(hoursUntilUnlock * 60)} after completing Day ${dayNumber - 1}.',
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              DesignTokens.of(context).colors.onParchment),
                    )
                  else
                    Text(
                      'Complete Day ${dayNumber - 1} to unlock this day.',
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              DesignTokens.of(context).colors.onParchment),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Notification info
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                // Informational, not a status: the raw blue plate becomes
                // the elevated surface step with the brand icon on it.
                color: DesignTokens.of(context).colors.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DesignTokens.of(context).colors.divider,
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.notifications_active,
                      size: 20, color: DesignTokens.of(context).colors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'You\'ll receive a push notification when this day unlocks!',
                      style: TextStyle(
                        fontSize: 13,
                        color: DesignTokens.of(context).colors.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (hoursUntilUnlock != null && hoursUntilUnlock > 0) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.access_time,
                      size: 18, color: contentTextSecondary(context)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Unlocks in: ${_formatUnlockTime(hoursUntilUnlock * 60)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: contentTextPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('got_it')),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(String? dateStr) {
    if (dateStr == null) return '';
    try {
      final date = DateTime.parse(dateStr);
      final now = DateTime.now();
      final diff = now.difference(date);

      if (diff.inDays == 0) {
        return 'Today';
      } else if (diff.inDays == 1) {
        return 'Yesterday';
      } else if (diff.inDays < 7) {
        return '${diff.inDays} days ago';
      } else {
        return '${date.day}/${date.month}/${date.year}';
      }
    } catch (e) {
      return '';
    }
  }

  String _formatWatchTime(int seconds) {
    if (seconds < 60) {
      return '${seconds}s';
    } else if (seconds < 3600) {
      final minutes = seconds ~/ 60;
      return '${minutes}m';
    } else {
      final hours = seconds ~/ 3600;
      final minutes = (seconds % 3600) ~/ 60;
      return '${hours}h ${minutes}m';
    }
  }
}
