import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/widgets/login_gate.dart';
import '../auth/auth_state.dart';
import '../../core/widgets/bottom_chrome.dart';
import '../../core/services/localization_service.dart';

// Theme-responsive helpers (UI Modernization & Production Readiness,
// Requirement 14.7) — see `meditation_sessions_page.dart`'s identical
// helpers (mirroring `home_page.dart`/`all_songs_page.dart`) for the
// no-op-in-light-mode rationale. `_surface` is used for this page's
// `Colors.white` backgrounds too: `AppColorTokens.light.surface` is
// `AppTheme.cardSurface` (`0xFFFFFFFF`), the same value as the
// `AppTheme.white` this page's `Scaffold` previously used literally, so
// substituting it is a no-op in light mode.
Color _appTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

Color _surface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

class MeditationHistoryPage extends StatefulWidget {
  const MeditationHistoryPage({Key? key}) : super(key: key);

  @override
  State<MeditationHistoryPage> createState() => _MeditationHistoryPageState();
}

class _MeditationHistoryPageState extends State<MeditationHistoryPage> {
  final ApiService _apiService = ApiService();

  bool _isLoadingSessions = true;
  bool _isLoadingStats = true;
  bool _isLoadingStreak = true;

  List<Map<String, dynamic>> _sessions = [];
  Map<String, dynamic>? _stats;
  Map<String, dynamic>? _streak;

  String _selectedPeriod = 'week';

  // Direct feature-request fix: this previously checked
  // `FirebaseAuth.instance.currentUser != null`, which is only ever
  // non-null for a Google-signed-in session — a user who logged in via
  // phone/OTP (the app's other, equally valid login path; see
  // `login_screen.dart`'s `_completePhoneLogin`) has no Firebase Auth
  // session at all, so this screen incorrectly showed the "please log in"
  // gate even though they were genuinely logged in. `AuthState()` is the
  // app's single source of truth for login state (already used correctly
  // by `ProfileScreen`, `AuthGuard`, and `meditation_timer_page.dart`) and
  // is backed by a persistent cache that survives app restarts
  // independent of Firebase, so this now matches every other screen.
  bool get _isLoggedIn => AuthState().isAuthenticated;

  // Motivational messages based on streak
  String get _motivationalMessage {
    final currentStreak = _parseIntValue(_streak?['current_streak']);
    final totalSessions = _parseIntValue(_stats?['total_sessions']);

    if (currentStreak >= 30) {
      return '🌟 Incredible! 30+ days of dedication. You\'re a meditation master!';
    } else if (currentStreak >= 21) {
      return '🎯 Amazing! 21 days - you\'ve built a solid habit!';
    } else if (currentStreak >= 14) {
      return '💪 Two weeks strong! Keep the momentum going!';
    } else if (currentStreak >= 7) {
      return '🔥 Seven days in a row — you\'re on fire!';
    } else if (currentStreak >= 3) {
      return '✨ Great start! Keep building your practice!';
    } else if (totalSessions > 0) {
      return '🌱 Every session counts. Keep growing!';
    } else {
      return '🧘 Begin your journey to inner peace today!';
    }
  }

  @override
  void initState() {
    super.initState();
    if (_isLoggedIn) {
      _loadData();
    } else {
      setState(() {
        _isLoadingSessions = false;
        _isLoadingStats = false;
        _isLoadingStreak = false;
      });
    }
  }

  Future<void> _loadData() async {
    await Future.wait([
      _loadSessions(),
      _loadStats(),
      _loadStreak(),
    ]);
  }

  Future<void> _loadSessions() async {
    setState(() => _isLoadingSessions = true);

    try {
      final response = await _apiService.getMeditationSessions(limit: 20);

      if (response['success'] == true && mounted) {
        setState(() {
          _sessions =
              List<Map<String, dynamic>>.from(response['sessions'] ?? []);
          _isLoadingSessions = false;
        });
      } else if (mounted) {
        setState(() {
          _sessions = [];
          _isLoadingSessions = false;
        });
        // Show error message if API returned an error
        if (response['message'] != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: _snackContent(
                'Unable to load sessions: ${response['message']}',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _sessions = [];
          _isLoadingSessions = false;
        });
        // Show generic error message
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              'Unable to load meditation sessions. Please try again later.',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// A warning snackbar's content row.
  ///
  /// These used to paint their own `Colors.orange` plate under the themed
  /// `snackBarTheme` content color. They now take the themed plate and
  /// carry their severity in the leading `warning` icon.
  Widget _snackContent(String message) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.warning_amber_rounded,
            size: 20, color: DesignTokens.of(context).colors.warning),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    );
  }

  Future<void> _loadStats() async {
    setState(() => _isLoadingStats = true);

    try {
      final response =
          await _apiService.getMeditationStats(period: _selectedPeriod);

      if (response['success'] == true && mounted) {
        setState(() {
          _stats = response['summary'] as Map<String, dynamic>?;
          _isLoadingStats = false;
        });
      } else if (mounted) {
        setState(() {
          _stats = null;
          _isLoadingStats = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _stats = null;
          _isLoadingStats = false;
        });
      }
    }
  }

  Future<void> _loadStreak() async {
    setState(() => _isLoadingStreak = true);

    try {
      final response = await _apiService.getMeditationStreak();

      if (response['success'] == true && mounted) {
        setState(() {
          _streak = response;
          _isLoadingStreak = false;
        });
      } else if (mounted) {
        setState(() {
          _streak = null;
          _isLoadingStreak = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _streak = null;
          _isLoadingStreak = false;
        });
      }
    }
  }

  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    return '${minutes}m';
  }

  @override
  Widget build(BuildContext context) {
    // Show login prompt if not logged in
    if (!_isLoggedIn) {
      return LoginGate(
        title: context.tr('meditation_history'),
        featureHint:
            '🧘 Track your sessions, daily practice record and progress',
        showBackButton: true,
      );
    }

    return Scaffold(
      backgroundColor: _surface(context),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: Text(context.tr('meditation_journey')),
        actions: [
          IconButton(
            icon: const Icon(Icons.timer),
            onPressed: () => context.push('/meditation/timer'),
            tooltip: context.tr('start_meditation'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          // Task 30.9 (Requirement 12.7): clears the device's own bottom
          // inset — this is a top-level route, so there is no footer.
          padding: EdgeInsets.only(bottom: bottomContentInset(context)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Motivational banner
              _buildMotivationalBanner(),

              const SizedBox(height: 16),

              // Streak cards
              _buildStreakSection(),

              const SizedBox(height: 24),

              // Period selector
              _buildPeriodSelector(),

              const SizedBox(height: 16),

              // Statistics cards
              _buildStatsSection(),

              const SizedBox(height: 24),

              // Weekly chart
              _buildWeeklyChart(),

              const SizedBox(height: 24),

              // Recent sessions
              _buildSessionsSection(),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/meditation/timer'),
        backgroundColor: DesignTokens.of(context).colors.accentFill,
        foregroundColor: DesignTokens.of(context).colors.onAccent,
        icon: const Icon(Icons.self_improvement),
        label: Text(context.tr('meditate')),
      ),
    );
  }

  Widget _buildMotivationalBanner() {
    if (_isLoadingStreak || _isLoadingStats) {
      return const SizedBox.shrink();
    }

    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.accentGradientStops,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: colors.shadowColor,
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.onAccent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.emoji_events,
              color: colors.onAccent,
              size: 32,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              _motivationalMessage,
              style: TextStyle(
                color: colors.onAccent,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyChart() {
    if (_isLoadingSessions) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_sessions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('last_7_days'),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: _surface(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: DesignTokens.of(context).colors.divider),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.bar_chart,
                      size: 48,
                      color: _appTextSecondary(context).withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.tr('no_data_to_display'),
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: _appTextSecondary(context),
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr('start_meditating_to_see_progress'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: _appTextSecondary(context),
                            fontSize: 13,
                          ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Prepare data for last 7 days
    final now = DateTime.now();
    final last7Days = List.generate(7, (index) {
      return DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: 6 - index));
    });

    // Calculate total minutes per day
    final Map<String, double> dailyMinutes = {};
    for (var day in last7Days) {
      dailyMinutes[DateFormat('yyyy-MM-dd').format(day)] = 0;
    }

    for (var session in _sessions) {
      final startTime = session['start_time'] as String?;
      if (startTime != null) {
        try {
          final date = DateTime.parse(startTime);
          final dateKey = DateFormat('yyyy-MM-dd').format(date);
          if (dailyMinutes.containsKey(dateKey)) {
            final durationSeconds = _parseIntValue(session['duration_seconds']);
            dailyMinutes[dateKey] =
                (dailyMinutes[dateKey] ?? 0) + (durationSeconds / 60);
          }
        } catch (e) {
          // Ignore parse errors
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('last_7_days'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _surface(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: DesignTokens.of(context).colors.divider),
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 200,
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: dailyMinutes.values.isEmpty
                          ? 10.0
                          : (dailyMinutes.values
                                      .reduce((a, b) => a > b ? a : b) *
                                  1.2)
                              .ceilToDouble()
                              .clamp(10.0, double.infinity),
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            return BarTooltipItem(
                              '${rod.toY.toInt()} min',
                              TextStyle(
                                // fl_chart paints its tooltip on a fixed
                                // dark plate.
                                color: DesignTokens.of(context)
                                    .colors
                                    .onInverseSurface,
                                fontWeight: FontWeight.bold,
                              ),
                            );
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        show: true,
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (value, meta) {
                              if (value.toInt() >= 0 &&
                                  value.toInt() < last7Days.length) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    DateFormat('E')
                                        .format(last7Days[value.toInt()]),
                                    style: TextStyle(
                                      color: _appTextSecondary(context),
                                      fontSize: 12,
                                    ),
                                  ),
                                );
                              }
                              return const Text('');
                            },
                          ),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                            getTitlesWidget: (value, meta) {
                              return Text(
                                '${value.toInt()}m',
                                style: TextStyle(
                                  color: _appTextSecondary(context),
                                  fontSize: 12,
                                ),
                              );
                            },
                          ),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                      ),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 10,
                        getDrawingHorizontalLine: (value) {
                          return FlLine(
                            color: DesignTokens.of(context).colors.divider,
                            strokeWidth: 1,
                          );
                        },
                      ),
                      borderData: FlBorderData(show: false),
                      barGroups: List.generate(last7Days.length, (index) {
                        final dateKey =
                            DateFormat('yyyy-MM-dd').format(last7Days[index]);
                        final minutes = dailyMinutes[dateKey] ?? 0;
                        final isToday =
                            DateFormat('yyyy-MM-dd').format(now) == dateKey;

                        return BarChartGroupData(
                          x: index,
                          barRods: [
                            BarChartRodData(
                              toY: minutes,
                              gradient: LinearGradient(
                                colors: isToday
                                    ? DesignTokens.of(context)
                                        .colors
                                        .accentGradientStops
                                    : [
                                        DesignTokens.of(context)
                                            .colors
                                            .secondary,
                                        DesignTokens.of(context)
                                            .colors
                                            .secondary
                                            .withValues(alpha: 0.7)
                                      ],
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                              ),
                              width: 20,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildChartLegend(
                        'Today', DesignTokens.of(context).colors.primary),
                    const SizedBox(width: 20),
                    _buildChartLegend(
                        'Past Days', DesignTokens.of(context).colors.secondary),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartLegend(String label, Color color) {
    return Row(
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: _appTextSecondary(context),
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStreakSection() {
    if (_isLoadingStreak) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final currentStreak = _streak?['current_streak'] ?? 0;
    final longestStreak = _streak?['longest_streak'] ?? 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Row(
        children: [
          Expanded(
            child: _buildStreakCard(
              'Days in a Row',
              currentStreak,
              Icons.local_fire_department,
              DesignTokens.of(context).colors.warning,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: _buildStreakCard(
              'Best Run',
              longestStreak,
              Icons.emoji_events,
              DesignTokens.of(context).colors.warning,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreakCard(String title, int days, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.1),
            color.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: color.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(height: 12),
          Text(
            '$days',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: _appTextSecondary(context),
                  fontSize: 12,
                ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodSelector() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Text(
            context.tr('statistics'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
          ),
          const Spacer(),
          DropdownButton<String>(
            value: _selectedPeriod,
            underline: const SizedBox(),
            items: [
              DropdownMenuItem(value: 'day', child: Text(context.tr('today'))),
              DropdownMenuItem(value: 'week', child: Text(context.tr('week'))),
              DropdownMenuItem(value: 'month', child: Text(context.tr('month'))),
              DropdownMenuItem(value: 'year', child: Text(context.tr('year'))),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() => _selectedPeriod = value);
                _loadStats();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStatsSection() {
    if (_isLoadingStats) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    // Parse values safely, handling both string and int types from API
    final totalDuration = _parseIntValue(_stats?['total_duration_seconds']);
    final totalSessions = _parseIntValue(_stats?['total_sessions']);
    final longestSession = _parseIntValue(_stats?['longest_session_seconds']);
    final avgDuration = _parseIntValue(_stats?['avg_daily_duration_seconds']);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  'Total Time',
                  _formatDuration(totalDuration),
                  Icons.timer_outlined,
                  DesignTokens.of(context).colors.accentText,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildStatCard(
                  'Sessions',
                  '$totalSessions',
                  Icons.self_improvement,
                  DesignTokens.of(context).colors.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  'Longest',
                  _formatDuration(longestSession),
                  Icons.trending_up,
                  DesignTokens.of(context).colors.success,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildStatCard(
                  'Daily Avg',
                  _formatDuration(avgDuration),
                  Icons.analytics_outlined,
                  DesignTokens.of(context).colors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Helper method to safely parse int values that might be strings or ints
  int _parseIntValue(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  Widget _buildStatCard(
      String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DesignTokens.of(context).colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: _appTextSecondary(context),
                  fontSize: 12,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            context.tr('recent_sessions'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ),
        const SizedBox(height: 16),
        if (_isLoadingSessions)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    Icons.self_improvement,
                    size: 64,
                    color: _appTextSecondary(context).withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No meditation sessions yet',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: _appTextSecondary(context),
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Start your first session to track your progress',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: _appTextSecondary(context),
                        ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _sessions.length,
            itemBuilder: (context, index) {
              final session = _sessions[index];
              return _buildSessionCard(session);
            },
          ),
      ],
    );
  }

  Widget _buildSessionCard(Map<String, dynamic> session) {
    final durationSeconds = _parseIntValue(session['duration_seconds']);
    final startTime = session['start_time'] as String?;
    final sessionDate = session['session_date'] as String?;
    final notes = session['notes'] as String?;
    final hasNotes = notes != null && notes.isNotEmpty;

    DateTime? dateTime;
    if (startTime != null) {
      try {
        dateTime = DateTime.parse(startTime);
      } catch (e) {
        // Ignore parse error
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: _surface(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: hasNotes ? () => _showSessionDetails(session) : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: DesignTokens.of(context).colors.divider),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors:
                          DesignTokens.of(context).colors.accentGradientStops,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.self_improvement,
                    color: DesignTokens.of(context).colors.onAccent,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _formatDuration(durationSeconds),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                            ),
                          ),
                          if (hasNotes) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: DesignTokens.of(context)
                                    .colors
                                    .primary
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.edit_note,
                                      size: 14,
                                      color: DesignTokens.of(context)
                                          .colors
                                          .primary),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      context.tr('journal'),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: DesignTokens.of(context)
                                            .colors
                                            .accentText,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        dateTime != null
                            ? DateFormat('MMM dd, yyyy • hh:mm a')
                                .format(dateTime)
                            : sessionDate ?? 'Unknown date',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: _appTextSecondary(context),
                              fontSize: 13,
                            ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle,
                      color: DesignTokens.of(context).colors.success,
                      size: 24,
                    ),
                    if (hasNotes) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.arrow_forward_ios,
                        size: 16,
                        color: _appTextSecondary(context),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showSessionDetails(Map<String, dynamic> session) {
    final durationSeconds = _parseIntValue(session['duration_seconds']);
    final startTime = session['start_time'] as String?;
    final endTime = session['end_time'] as String?;
    final notes = session['notes'] as String?;

    DateTime? startDateTime;
    DateTime? endDateTime;

    if (startTime != null) {
      try {
        startDateTime = DateTime.parse(startTime);
      } catch (e) {
        // Ignore
      }
    }

    if (endTime != null) {
      try {
        endDateTime = DateTime.parse(endTime);
      } catch (e) {
        // Ignore
      }
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: DesignTokens.of(context).colors.accentGradientStops,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.self_improvement,
                color: DesignTokens.of(context).colors.onAccent,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(context.tr('meditation_session'))),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Duration
              _buildDetailRow(
                Icons.timer,
                'Duration',
                _formatDuration(durationSeconds),
                DesignTokens.of(context).colors.accentText,
              ),
              const SizedBox(height: 12),

              // Start time
              if (startDateTime != null)
                _buildDetailRow(
                  Icons.play_circle_outline,
                  'Started',
                  DateFormat('MMM dd, yyyy • hh:mm a').format(startDateTime),
                  DesignTokens.of(context).colors.success,
                ),

              if (startDateTime != null) const SizedBox(height: 12),

              // End time
              if (endDateTime != null)
                _buildDetailRow(
                  Icons.stop_circle_outlined,
                  'Ended',
                  DateFormat('MMM dd, yyyy • hh:mm a').format(endDateTime),
                  DesignTokens.of(context).colors.error,
                ),

              if (endDateTime != null) const SizedBox(height: 16),

              // Journal entry
              if (notes != null && notes.isNotEmpty) ...[
                const Divider(),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.edit_note,
                        color: DesignTokens.of(context).colors.primary,
                        size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        context.tr('journal_entry'),
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color:
                                      DesignTokens.of(context).colors.accentText,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: DesignTokens.of(context)
                        .colors
                        .primary
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: DesignTokens.of(context)
                            .colors
                            .primary
                            .withValues(alpha: 0.2)),
                  ),
                  child: Text(
                    notes,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          height: 1.5,
                          fontSize: 14,
                        ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('close')),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(
      IconData icon, String label, String value, Color color) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: _appTextSecondary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
