import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/auth_guard.dart';
import '../../core/widgets/offline_banner.dart';
import '../../core/services/api_service.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/localization_service.dart';
import '../auth/auth_state.dart';
import 'classes_coming_soon_dialog.dart';

class LearningsPage extends StatefulWidget {
  const LearningsPage({super.key});

  @override
  State<LearningsPage> createState() => _LearningsPageState();
}

class _LearningsPageState extends State<LearningsPage> {
  final ApiService _apiService = ApiService();
  bool _isLoading = true;
  String? _errorMessage;
  Map<int, Map<String, dynamic>> _levelAccess = {};
  Map<String, dynamic>? _meditationTest;

  // Track whether we have ever loaded successfully so we can show cached
  // content instantly on revisit while refreshing silently in background.
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    _loadLevelAccess();
    // Classes are unreleased: show the "coming soon" popup once per visit,
    // after the first frame so it never blocks navigation. initState runs once
    // per mount, so rebuilds cannot re-trigger it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showClassesComingSoonDialog(context);
    });
  }

  Future<void> _loadLevelAccess({bool silent = false}) async {
    if (!mounted) return;

    // If we have data already, don't show the full-screen spinner —
    // just refresh silently in the background.
    if (_hasLoadedOnce && !silent) {
      // Trigger a background refresh without showing loading state
      _loadLevelAccess(silent: true);
      return;
    }

    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      debugPrint('🔍 Loading level access from API...');
      final response = await _apiService.get('/api/level-progression/access');
      
      debugPrint('📦 API Response: $response');
      
      if (response['success'] == true) {
        final accessData = response['levelAccess'];
        debugPrint('📊 Level Access Data: $accessData');
        debugPrint('📊 Data Type: ${accessData.runtimeType}');
        
        // Handle both Map<String, dynamic> and Map<int, dynamic>
        final Map<int, Map<String, dynamic>> parsedAccess = {};
        
        if (accessData is Map) {
          accessData.forEach((key, value) {
            try {
              final levelNum = key is int ? key : int.parse(key.toString());
              if (value is Map) {
                parsedAccess[levelNum] = Map<String, dynamic>.from(value);
              }
            } catch (e) {
              debugPrint('⚠️ Error parsing level $key: $e');
            }
          });
        }
        
        debugPrint('✅ Parsed Level Access: $parsedAccess');
        
        if (!mounted) return;
        setState(() {
          _levelAccess = parsedAccess;
          _meditationTest = response['meditationTest'] as Map<String, dynamic>?;
          _isLoading = false;
          _errorMessage = null;
          _hasLoadedOnce = true;
        });
        
        debugPrint('✅ Level access loaded successfully: ${_levelAccess.length} levels');
      } else {
        final errorMsg = response['message'] ?? 'Failed to load classes';
        debugPrint('❌ API returned success=false: $errorMsg');
        if (!mounted) return;

        // Token expired / session invalid — only redirect to login if
        // we have NO cached user at all. If the user is cached, they are
        // legitimately logged in — the token failure is a network issue,
        // not an authentication issue.
        if (errorMsg.toLowerCase().contains('not authenticated') ||
            errorMsg.toLowerCase().contains('unauthorized') ||
            errorMsg.toLowerCase().contains('token')) {
          final hasCachedUser = AuthState().user != null;
          if (!hasCachedUser) {
            debugPrint('🔐 Session expired + no cached user — redirecting to login');
            if (mounted) context.go('/login');
            return;
          }
          // User is cached — token issue is transient, just show empty state
          debugPrint('⚠️ Token failed but user is cached — showing empty state');
          if (!mounted) return;
          setState(() {
            _isLoading = false;
            _errorMessage = null;
          });
          return;
        }

        setState(() {
          _isLoading = false;
          _errorMessage = errorMsg;
        });
      }
    } catch (e, stackTrace) {
      debugPrint('❌ Error loading level access: $e');
      debugPrint('Stack trace: $stackTrace');
      if (!mounted) return;
      // Silent refresh failures don't overwrite existing good data
      if (!silent) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Unable to load classes. Please check your connection.';
        });
      }
    }
  }

  bool _isLevelUnlocked(int levelNumber) {
    return _levelAccess[levelNumber]?['unlocked'] == true;
  }

  bool _isLevelCompleted(int levelNumber) {
    return _levelAccess[levelNumber]?['completed'] == true;
  }

  int _getDaysCompleted(int levelNumber) {
    final value = _levelAccess[levelNumber]?['daysCompleted'];
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  int _getTotalDays(int levelNumber) {
    final value = _levelAccess[levelNumber]?['totalDays'];
    if (value == null) return 3;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 3;
    return 3;
  }

  @override
  Widget build(BuildContext context) {
    return AuthGuard(
      featureName: context.tr('learnings_title'),
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;

    // Show offline screen if no connection
    if (ConnectivityService().isOffline) {
      return OfflineScreen(
        message: context.tr('classes_require_internet'),
        onRetry: _loadLevelAccess,
      );
    }

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    // Show error message if API failed
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                color: colors.primary,
                size: 60,
              ),
              const SizedBox(height: 20),
              Text(
                context.tr('unable_to_load_classes'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                context.tr('unable_to_load_classes_desc'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: contentTextSecondary(context),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 30),
              ElevatedButton.icon(
                onPressed: _loadLevelAccess,
                icon: const Icon(Icons.refresh),
                label: Text(context.tr('retry')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.accentFill,
                  foregroundColor: colors.onAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('learnings_title'),
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.tr('learnings_subtitle'),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: contentTextSecondary(context),
              ),
            ),
            const SizedBox(height: 24),
            
            // Online Courses Section
            _buildSectionHeader(context.tr('online_courses'), Icons.video_library),
            const SizedBox(height: 16),
            _buildLevelCard(
              context,
              classId: 1,
              levelNumber: 1,
              level: context.tr('level_1'),
              title: context.tr('brahmarandhra_opening'),
              icon: Icons.looks_one,
              color: colors.primary,
              labelColor: colors.accentText,
            ),
            _buildLevelCard(
              context,
              classId: 2,
              levelNumber: 2,
              level: context.tr('level_2'),
              title: context.tr('sushumna_nadi_activation'),
              icon: Icons.looks_two,
              color: colors.secondary,
              labelColor: colors.secondaryText,
            ),
            
            // Meditation Test (between Level 2 and Level 3)
            if (_isLevelCompleted(2))
              _buildMeditationTestCard(context),
            
            _buildLevelCard(
              context,
              classId: 3,
              levelNumber: 3,
              level: context.tr('level_3'),
              title: context.tr('chakra_activation'),
              icon: Icons.looks_3,
              color: colors.secondary,
              labelColor: colors.secondaryText,
            ),
            _buildLevelCard(
              context,
              classId: 4,
              levelNumber: 4,
              level: context.tr('level_4'),
              title: context.tr('kundalini_activation'),
              icon: Icons.looks_4,
              color: colors.primary,
              labelColor: colors.accentText,
            ),
            
            const SizedBox(height: 32),
            
            // Residential Courses Section
            _buildSectionHeader(context.tr('residential_courses'), Icons.home),
            const SizedBox(height: 8),
            Text(
              context.tr('residential_courses_desc'),
              style: TextStyle(
                fontSize: 14,
                color: contentTextSecondary(context),
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 16),
            _buildResidentialCard(
              context,
              level: context.tr('level_5'),
              description: context.tr('advanced_practice_guruji'),
            ),
            _buildResidentialCard(
              context,
              level: context.tr('level_5_1'),
              description: context.tr('master_level_intensive'),
            ),
            
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
  
  Widget _buildSectionHeader(String title, IconData icon) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors.accentGradientStops),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: colors.onAccent, size: 20),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: contentTextPrimary(context),
            ),
          ),
        ),
      ],
    );
  }
  
  Widget _buildLevelCard(
    BuildContext context, {
    required int classId,
    required int levelNumber,
    required String level,
    required String title,
    required IconData icon,
    required Color color,
    required Color labelColor,
  }) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final isUnlocked = _isLevelUnlocked(levelNumber);
    final isCompleted = _isLevelCompleted(levelNumber);
    final daysCompleted = _getDaysCompleted(levelNumber);
    final totalDays = _getTotalDays(levelNumber);
    final minutesUntilNextLevelUnlock = _getMinutesUntilNextLevelUnlock(levelNumber);
    // levelUnlockMinutes is fetched for future use (e.g. progress bar display)

    // The card's "locked" treatment used to be a ladder of
    // `Colors.grey.shade100/200/300/400/500/600` literals, which stayed
    // light grey on the dark canvas. Each is now the role it was standing
    // in for: `divider` for the flat/greyed fills and borders,
    // `unselectedIconColor` for the padlock glyph and `onSurfaceMuted` for
    // the greyed label — the same mapping the other content screens use.
    //
    // `color` is the level's DECORATIVE accent (the icon tile tint, the
    // glyph, the unlocked border) and `labelColor` the text-safe member of
    // the same role, because gold-as-text at 16px does not clear 4.5:1 on
    // a light surface.
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: isUnlocked
            ? contentSurface(context)
            : colors.divider,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCompleted
              ? colors.primary.withValues(alpha: 0.5)
              : isUnlocked
                  ? color.withValues(alpha: 0.3)
                  : colors.divider,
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
                  context.push(
                    '/classes/$classId/days',
                    extra: {
                      'classTitle': title,
                      'level': level,
                    },
                  );
                }
              : null,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? colors.primary.withValues(alpha: 0.2)
                        : isUnlocked
                            ? color.withValues(alpha: 0.1)
                            : colors.divider,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isCompleted
                        ? Icons.check_circle
                        : isUnlocked
                            ? icon
                            : Icons.lock_outline,
                    color: isCompleted
                        ? colors.primary
                        : isUnlocked
                            ? color
                            : colors.unselectedIconColor,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        level,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isUnlocked
                              ? labelColor
                              : colors.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          color: isUnlocked
                              ? contentTextPrimary(context)
                              : colors.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      
                      // Status badge
                      if (isCompleted)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildStatusBadge(
                              context.tr('completed'),
                              colors.accentText,
                              Icons.check_circle,
                            ),
                            // Show unlock timing for next level
                            if (minutesUntilNextLevelUnlock != null && minutesUntilNextLevelUnlock > 0) ...[
                              const SizedBox(height: 6),
                              _buildStatusBadge(
                                '${context.tr('next_level_unlocks_in')} ${_formatUnlockTime(minutesUntilNextLevelUnlock, context)}',
                                colors.secondaryText,
                                Icons.lock_clock,
                              ),
                            ] else if (minutesUntilNextLevelUnlock != null && minutesUntilNextLevelUnlock == 0) ...[
                              const SizedBox(height: 6),
                              _buildStatusBadge(
                                context.tr('next_level_ready'),
                                colors.accentText,
                                Icons.lock_open,
                              ),
                            ],
                          ],
                        )
                      else if (isUnlocked && daysCompleted > 0)
                        _buildStatusBadge(
                          '$daysCompleted/$totalDays ${context.tr('days')}',
                          colors.secondaryText,
                          Icons.play_circle_outline,
                        )
                      else if (isUnlocked)
                        _buildStatusBadge(
                          '3 ${context.tr('days')}',
                          colors.accentText,
                          Icons.video_library,
                        )
                      else
                        _buildStatusBadge(
                          _getLockReason(levelNumber, context),
                          colors.onSurfaceMuted,
                          Icons.lock_outline,
                        ),
                    ],
                  ),
                ),
                if (isUnlocked)
                  Icon(
                    Icons.arrow_forward_ios,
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

  String _formatUnlockTime(int minutes, BuildContext context) {
    if (minutes < 60) {
      return '$minutes ${context.tr('min')}';
    } else {
      final hours = (minutes / 60).floor();
      final remainingMinutes = minutes % 60;
      if (remainingMinutes == 0) {
        return '$hours ${context.tr('hours')}';
      } else {
        return '$hours ${context.tr('hours')} $remainingMinutes ${context.tr('min')}';
      }
    }
  }

  int? _getMinutesUntilNextLevelUnlock(int levelNumber) {
    final value = _levelAccess[levelNumber]?['minutesUntilNextLevelUnlock'];
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    if (value is double) return value.toInt();
    return null;
  }

  // _getLevelUnlockMinutes kept for future use (e.g. progress bar display)
  // ignore: unused_element
  int _getLevelUnlockMinutes(int levelNumber) {
    final value = _levelAccess[levelNumber]?['levelUnlockMinutes'];
    if (value == null) return 1440;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 1440;
    if (value is double) return value.toInt();
    return 1440;
  }

  String _getLockReason(int levelNumber, BuildContext context) {
    if (levelNumber == 1) return context.tr('available');
    if (levelNumber == 2) return context.tr('complete_level_1');
    if (levelNumber == 3) {
      if (!_isLevelCompleted(2)) return context.tr('complete_level_2');
      if (_meditationTest?['passed'] != true) return context.tr('pass_meditation_test');
      return context.tr('locked');
    }
    if (levelNumber == 4) return context.tr('complete_level_3');
    return context.tr('locked');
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

  Widget _buildMeditationTestCard(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final testPassed = _meditationTest?['passed'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.secondary.withValues(alpha: 0.10),
            colors.primary.withValues(alpha: 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: testPassed
              ? colors.primary.withValues(alpha: 0.5)
              : colors.secondary.withValues(alpha: 0.3),
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: colors.accentGradientStops),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.self_improvement,
                  color: colors.onAccent,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('meditation_test'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.accentText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      testPassed
                          ? context.tr('meditation_test_completed')
                          : context.tr('meditation_test_required'),
                      style: TextStyle(
                        fontSize: 14,
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (testPassed)
                Icon(
                  Icons.check_circle,
                  color: colors.primary,
                  size: 32,
                ),
            ],
          ),
          if (!testPassed) ...[
            const SizedBox(height: 16),
            // Disabled button — test is conducted offline
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: null, // Always disabled — test is offline only
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.accentFill.withValues(alpha: 0.4),
                  disabledBackgroundColor:
                      colors.accentFill.withValues(alpha: 0.4),
                  disabledForegroundColor: colors.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  context.tr('take_test'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Offline test notice
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.secondary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.secondary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: colors.secondaryText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.tr('meditation_test_offline_notice'),
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceMuted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
  
  Widget _buildResidentialCard(
    BuildContext context, {
    required String level,
    required String description,
  }) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.secondary.withValues(alpha: 0.10),
            colors.primary.withValues(alpha: 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.secondary.withValues(alpha: 0.3),
          width: 2,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors.accentGradientStops),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.school,
              color: colors.onAccent,
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  level,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.accentText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 14,
                    color: colors.onSurfaceMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.event_available,
                      size: 16,
                      color: colors.secondaryText,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.tr('apply_via_event'),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceMuted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
