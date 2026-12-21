import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/login_gate.dart';
import '../auth/auth_state.dart';
import '../../core/widgets/bottom_chrome.dart';

// Theme-responsive helpers (UI Modernization & Production Readiness,
// Requirement 14.7) — see `meditation_sessions_page.dart`'s identical
// helpers (mirroring `home_page.dart`/`all_songs_page.dart`) for the
// no-op-in-light-mode rationale.
Color _appTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

Color _appTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

Color _surface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Meditation Journey page — replaces the old history page.
/// Shows 3 tabs: Journey (stats + history), Leaderboard, Achievements.
class MeditationJourneyPage extends StatefulWidget {
  const MeditationJourneyPage({Key? key}) : super(key: key);

  @override
  State<MeditationJourneyPage> createState() => _MeditationJourneyPageState();
}

class _MeditationJourneyPageState extends State<MeditationJourneyPage>
    with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();
  late TabController _tabs;

  // ── State ─────────────────────────────────────────────────────────────────
  bool _loadingStats = true;
  bool _loadingSessions = true;
  bool _loadingLB = true;

  Map<String, dynamic>? _stats;
  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _leaderboard = [];
  String _lbType = 'total_duration';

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

  // ── Computed helpers ──────────────────────────────────────────────────────
  int get _currentStreak =>
      _parseI(_stats?['current_streak'] ?? _stats?['streak']?['current']);
  int get _longestStreak =>
      _parseI(_stats?['longest_streak'] ?? _stats?['streak']?['longest']);
  int get _totalSessions => _parseI(_stats?['lifetime']?['total_sessions'] ??
      _stats?['summary']?['total_sessions']);
  int get _totalSeconds =>
      _parseI(_stats?['lifetime']?['total_duration_seconds'] ??
          _stats?['summary']?['total_duration_seconds']);
  int get _totalDays => _parseI(_stats?['lifetime']?['total_meditation_days']);

  List<dynamic> get _daily => (_stats?['daily'] as List?) ?? [];
  List<dynamic> get _weekly => (_stats?['weekly'] as List?) ?? [];
  List<dynamic> get _monthly => (_stats?['monthly'] as List?) ?? [];
  List<dynamic> get _yearly => (_stats?['yearly'] as List?) ?? [];

  String _motivationalMsg(BuildContext context) {
    if (_currentStreak >= 30) return context.tr('motivational_30');
    if (_currentStreak >= 21) return context.tr('motivational_21');
    if (_currentStreak >= 14) return context.tr('motivational_14');
    if (_currentStreak >= 7) return context.tr('motivational_7');
    if (_currentStreak >= 3) return context.tr('motivational_3');
    if (_totalSessions > 0) return context.tr('motivational_any');
    return context.tr('motivational_begin');
  }

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _tabs.addListener(() {
      if (_tabs.indexIsChanging && _tabs.index == 1) _loadLeaderboard();
    });
    LocalizationService().addListener(_onLocaleChanged);
    if (_isLoggedIn)
      _loadAll();
    else
      setState(() {
        _loadingStats = false;
        _loadingSessions = false;
        _loadingLB = false;
      });
  }

  @override
  void dispose() {
    _tabs.dispose();
    LocalizationService().removeListener(_onLocaleChanged);
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadAll() =>
      Future.wait([_loadStats(), _loadSessions(), _loadLeaderboard()]);

  Future<void> _loadStats() async {
    setState(() => _loadingStats = true);
    try {
      final r = await _api.getMeditationStats();
      if (mounted)
        setState(() {
          _stats = r['success'] == true ? r : null;
          _loadingStats = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingStats = false;
        });
    }
  }

  Future<void> _loadSessions() async {
    setState(() => _loadingSessions = true);
    try {
      // Always load last 10 on the Journey tab — lightweight
      final r = await _api.getMeditationSessions(limit: 10, page: 1);
      if (mounted)
        setState(() {
          _sessions = r['success'] == true
              ? List<Map<String, dynamic>>.from(r['sessions'] ?? [])
              : [];
          _loadingSessions = false;
        });
    } catch (_) {
      if (mounted) setState(() => _loadingSessions = false);
    }
  }

  Future<void> _loadLeaderboard() async {
    setState(() => _loadingLB = true);
    try {
      final now = DateTime.now();
      final extra = _lbType == 'monthly'
          ? {'month': now.month, 'year': now.year}
          : _lbType == 'weekly'
              ? {'weekStart': _getMonday(now)}
              : <String, dynamic>{};
      final r = await _api.getMeditationLeaderboard(
        type: _lbType,
        limit: 50,
        year: extra['year'] as int?,
        month: extra['month'] as int?,
        weekStart: extra['weekStart'] as String?,
        myRank: true,
      );
      if (mounted)
        setState(() {
          _leaderboard = r['success'] == true
              ? List<Map<String, dynamic>>.from(r['leaderboard'] ?? [])
              : [];
          _loadingLB = false;
        });
    } catch (_) {
      if (mounted) setState(() => _loadingLB = false);
    }
  }

  String _getMonday(DateTime d) {
    final monday = d.subtract(Duration(days: d.weekday - 1));
    return DateFormat('yyyy-MM-dd').format(monday);
  }

  // ── Formatters ────────────────────────────────────────────────────────────
  int _parseI(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is double) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  String _fmtDur(int secs) {
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    return h > 0 ? '${h}h ${m}m' : '${m}m';
  }

  String _fmtDurSecs(int secs) {
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    return h > 0
        ? '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  // ═════════════════════════════════════════════════════════════════════════
  // BUILD
  // ═════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    if (!_isLoggedIn) return _buildLoginGate();

    return Scaffold(
      backgroundColor: DesignTokens.of(context).colors.background,
      appBar: AppBar(
        backgroundColor: DesignTokens.of(context).colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_rounded,
              color: _appTextPrimary(context), size: 20),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: Text(context.tr('meditation_journey'),
            style: TextStyle(
                color: DesignTokens.of(context).colors.accentText,
                fontSize: 20,
                fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.self_improvement,
                color: DesignTokens.of(context).colors.primary, size: 22),
            onPressed: () => context.push('/meditation/timer'),
            tooltip: context.tr('meditate_now'),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: DesignTokens.of(context).colors.accentText,
          unselectedLabelColor: _appTextSecondary(context),
          indicatorColor: DesignTokens.of(context).colors.primary,
          tabs: [
            Tab(
                icon: const Icon(Icons.timeline),
                text: context.tr('journey_tab')),
            Tab(
                icon: const Icon(Icons.workspace_premium),
                text: context.tr('leaderboard_tab')),
            Tab(
                icon: const Icon(Icons.emoji_events),
                text: context.tr('stats_tab')),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: TabBarView(
          controller: _tabs,
          children: [
            _buildJourneyTab(),
            _buildLeaderboardTab(),
            _buildStatsTab(),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/meditation/timer'),
        backgroundColor: DesignTokens.of(context).colors.accentFill,
        foregroundColor: DesignTokens.of(context).colors.onAccent,
        icon: const Icon(Icons.self_improvement),
        label: Text(context.tr('meditate_now')),
      ),
    );
  }

  // ═══════════════ JOURNEY TAB ═══════════════════════════════════════════════
  Widget _buildJourneyTab() {
    if (_loadingStats && _loadingSessions) {
      return const Center(child: CircularProgressIndicator());
    }
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      // Task 30.9 (Requirement 12.7): clears the device's own bottom inset,
      // which on a top-level route is the only thing occluding the last card.
      padding: EdgeInsets.only(bottom: bottomContentInset(context)),
      child: Column(children: [
        _buildMotivationalBanner(),
        const SizedBox(height: 16),
        _buildStreakRow(),
        const SizedBox(height: 16),
        _buildQuickStats(),
        const SizedBox(height: 16),
        _buildWeeklyChart(),
        const SizedBox(height: 16),
        _buildMonthlyChart(),
        const SizedBox(height: 16),
        _buildRecentSessions(),
        const SizedBox(height: 80),
      ]),
    );
  }

  Widget _buildMotivationalBanner() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors.accentGradientStops,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: colors.shadowColor,
              blurRadius: 16,
              offset: const Offset(0, 8))
        ],
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: colors.onAccent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.emoji_events, color: colors.onAccent, size: 28),
        ),
        const SizedBox(width: 14),
        Expanded(
            child: Text(_motivationalMsg(context),
                style: TextStyle(
                    color: colors.onAccent,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.4))),
      ]),
    );
  }

  Widget _buildStreakRow() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [
        Expanded(
            child: _streakCard(context.tr('current_streak'), _currentStreak,
                Icons.local_fire_department, colors.warning)),
        const SizedBox(width: 12),
        Expanded(
            child: _streakCard(context.tr('longest_streak'), _longestStreak,
                Icons.emoji_events, colors.warning)),
        const SizedBox(width: 12),
        Expanded(
            child: _streakCard(context.tr('days_meditated'), _totalDays,
                Icons.calendar_today, colors.success)),
      ]),
    );
  }

  Widget _streakCard(String label, int value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(height: 8),
        Text('$value',
            style: TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 2),
        Text(label,
            style: TextStyle(fontSize: 10, color: _appTextSecondary(context)),
            textAlign: TextAlign.center),
      ]),
    );
  }

  Widget _buildQuickStats() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: [
        Row(children: [
          Expanded(
              child: _statCard(context.tr('total_time'), _fmtDur(_totalSeconds),
                  Icons.timer_outlined, colors.accentText)),
          const SizedBox(width: 12),
          Expanded(
              child: _statCard(context.tr('sessions'), '$_totalSessions',
                  Icons.self_improvement, colors.secondaryText)),
        ]),
      ]),
    );
  }

  Widget _statCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DesignTokens.of(context).colors.divider),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: color)),
          Text(title,
              style:
                  TextStyle(fontSize: 11, color: _appTextSecondary(context))),
        ])),
      ]),
    );
  }

  // ── Weekly bar chart (last 7 days from daily summary) ─────────────────────
  Widget _buildWeeklyChart() {
    final now = DateTime.now();
    final days = List.generate(
        7,
        (i) => DateTime(now.year, now.month, now.day)
            .subtract(Duration(days: 6 - i)));

    final Map<String, double> dm = {
      for (var d in days) DateFormat('yyyy-MM-dd').format(d): 0.0
    };

    for (final row in _daily) {
      final key = (row['meditation_date'] as String?)?.split('T').first ?? '';
      if (dm.containsKey(key)) {
        dm[key] = (dm[key]! + (_parseI(row['total_duration_seconds']) / 60));
      }
    }
    // Also pull from sessions if daily is empty
    if (_daily.isEmpty) {
      for (final s in _sessions) {
        final st = s['started_at'] as String? ?? s['start_time'] as String?;
        if (st == null) continue;
        try {
          final key = st.split('T').first;
          if (dm.containsKey(key))
            dm[key] = dm[key]! + (_parseI(s['duration_seconds']) / 60);
        } catch (_) {}
      }
    }

    final maxY = dm.values.isEmpty
        ? 10.0
        : (dm.values.reduce((a, b) => a > b ? a : b) * 1.25)
            .ceilToDouble()
            .clamp(10.0, double.infinity);

    return _chartCard(
      title: context.tr('last_7_days'),
      child: SizedBox(
        height: 180,
        child: BarChart(BarChartData(
          maxY: maxY,
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                  '${rod.toY.toInt()}m',
                  TextStyle(
                      // fl_chart paints its tooltip on a fixed dark plate.
                      color: DesignTokens.of(context).colors.onInverseSurface,
                      fontWeight: FontWeight.bold)),
            ),
          ),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      return i >= 0 && i < days.length
                          ? Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(DateFormat('E').format(days[i]),
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: _appTextSecondary(context))))
                          : const SizedBox();
                    })),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 36,
                    getTitlesWidget: (v, _) => Text('${v.toInt()}m',
                        style: TextStyle(
                            fontSize: 10, color: _appTextSecondary(context))))),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(
                  color: DesignTokens.of(context).colors.divider,
                  strokeWidth: 1)),
          borderData: FlBorderData(show: false),
          barGroups: List.generate(days.length, (i) {
            final key = DateFormat('yyyy-MM-dd').format(days[i]);
            final mins = dm[key] ?? 0;
            final isToday = DateFormat('yyyy-MM-dd').format(now) == key;
            return BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: mins,
                gradient: LinearGradient(
                  colors: isToday
                      ? DesignTokens.of(context).colors.accentGradientStops
                      : [
                          DesignTokens.of(context).colors.secondary,
                          DesignTokens.of(context)
                              .colors
                              .secondary
                              .withValues(alpha: 0.6)
                        ],
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                ),
                width: 22,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(6)),
              )
            ]);
          }),
        )),
      ),
    );
  }

  // ── Monthly chart (last 6 months from monthly summary) ───────────────────
  Widget _buildMonthlyChart() {
    if (_monthly.isEmpty) return const SizedBox();
    final last6 = _monthly.take(6).toList().reversed.toList();
    final maxY = last6
        .map((r) => _parseI(r['total_duration_seconds']) / 3600.0)
        .fold(0.0, (a, b) => a > b ? a : b);

    return _chartCard(
      title: context.tr('monthly_hours'),
      child: SizedBox(
        height: 160,
        child: BarChart(BarChartData(
          maxY: (maxY * 1.2).ceilToDouble().clamp(1.0, double.infinity),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= last6.length) return const SizedBox();
                      final monthNames = [
                        '',
                        'Jan',
                        'Feb',
                        'Mar',
                        'Apr',
                        'May',
                        'Jun',
                        'Jul',
                        'Aug',
                        'Sep',
                        'Oct',
                        'Nov',
                        'Dec'
                      ];
                      final m = _parseI(last6[i]['month']);
                      return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(monthNames[m],
                              style: TextStyle(
                                  fontSize: 10,
                                  color: _appTextSecondary(context))));
                    })),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 32,
                    getTitlesWidget: (v, _) => Text('${v.toInt()}h',
                        style: TextStyle(
                            fontSize: 10, color: _appTextSecondary(context))))),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(
                  color: DesignTokens.of(context).colors.divider,
                  strokeWidth: 1)),
          borderData: FlBorderData(show: false),
          barGroups: List.generate(
              last6.length,
              (i) => BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: _parseI(last6[i]['total_duration_seconds']) / 3600.0,
                      color: DesignTokens.of(context).colors.primary,
                      width: 28,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(6)),
                    )
                  ])),
        )),
      ),
    );
  }

  Widget _chartCard({required String title, required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DesignTokens.of(context).colors.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: _appTextPrimary(context))),
        const SizedBox(height: 12),
        child,
      ]),
    );
  }

  // ── Recent sessions list (last 10 only, lightweight) ──────────────────────
  Widget _buildRecentSessions() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Row(
          children: [
            // Expanded rather than Text + Spacer (Requirement 7.5): the
            // trailing chip keeps exactly the right edge the Spacer gave it,
            // and the title wraps instead of pushing the chip off the Row.
            Expanded(
                child: Text(context.tr('recent_sessions'),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold))),
            Semantics(
              label: context.tr('view_all'),
              button: true,
              child: GestureDetector(
                onTap: () => context.push('/meditation/sessions'),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(context.tr('view_all'),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.accentText)),
                    const SizedBox(width: 2),
                    Icon(Icons.arrow_forward_ios_rounded,
                        size: 11, color: colors.accentText),
                  ]),
                ),
              ),
            ),
          ],
        ),
      ),
      if (_loadingSessions)
        const Center(
            child: Padding(
                padding: EdgeInsets.all(20),
                child: CircularProgressIndicator()))
      else if (_sessions.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
              child: Column(children: [
            Icon(Icons.self_improvement,
                size: 56,
                color: _appTextSecondary(context).withValues(alpha: 0.4)),
            const SizedBox(height: 12),
            Text(context.tr('no_sessions_yet'),
                style: TextStyle(color: _appTextSecondary(context))),
          ])),
        )
      else
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: _sessions.length,
          itemBuilder: (_, i) => _sessionCard(_sessions[i]),
        ),
    ]);
  }

  Widget _sessionCard(Map<String, dynamic> s) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final dur = _parseI(s['duration_seconds']);
    final stRaw = s['started_at'] as String? ?? s['start_time'] as String?;
    final notes = s['notes'] as String? ?? s['remarks'] as String?;
    DateTime? dt;
    try {
      dt = stRaw != null ? DateTime.parse(stRaw) : null;
    } catch (_) {}

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DesignTokens.of(context).colors.divider),
      ),
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors.accentGradientStops),
            borderRadius: BorderRadius.circular(12),
          ),
          child:
              Icon(Icons.self_improvement, color: colors.onAccent, size: 26),
        ),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_fmtDurSecs(dur),
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: _appTextPrimary(context))),
          const SizedBox(height: 2),
          Text(
              dt != null
                  ? DateFormat('MMM dd, yyyy • hh:mm a').format(dt)
                  : '—',
              style:
                  TextStyle(fontSize: 12, color: _appTextSecondary(context))),
          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(notes,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceMuted)),
          ],
        ])),
        Icon(Icons.check_circle, color: colors.success, size: 20),
      ]),
    );
  }

  // ═══════════════ LEADERBOARD TAB ══════════════════════════════════════════
  Widget _buildLeaderboardTab() {
    return Column(children: [
      // ── Type selector ─────────────────────────────────────────────────────
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        color: _surface(context),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _lbChip(context.tr('leaderboard_all_time'), 'total_duration'),
            _lbChip(context.tr('leaderboard_sessions'), 'total_sessions'),
            _lbChip(context.tr('leaderboard_most_days'), 'total_days'),
            _lbChip(context.tr('leaderboard_this_week'), 'weekly'),
            _lbChip(context.tr('leaderboard_this_month'), 'monthly'),
          ]),
        ),
      ),
      // ── List ──────────────────────────────────────────────────────────────
      Expanded(
          child: _loadingLB
              ? const Center(child: CircularProgressIndicator())
              : _leaderboard.isEmpty
                  ? _emptyState(context.tr('no_leaderboard_data'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                      itemCount: _leaderboard.length,
                      itemBuilder: (_, i) => _lbCard(_leaderboard[i], i),
                    )),
    ]);
  }

  Widget _lbChip(String label, String type) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final sel = _lbType == type;
    return Semantics(
      label: label,
      button: true,
      selected: sel,
      child: GestureDetector(
        onTap: () {
          setState(() => _lbType = type);
          _loadLeaderboard();
        },
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            // The unselected chip used to branch on brightness between a
            // light saffron tint and the surface. It is now the parchment
            // panel in both palettes, which is what that tint WAS in
            // light, and it carries parchment's own label color.
            color: sel ? colors.accentFill : colors.parchment,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: sel ? colors.accentFill : colors.parchmentBorder),
          ),
          child: Text(label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: sel ? colors.onAccent : colors.onParchmentMuted,
              )),
        ),
      ),
    );
  }

  Widget _lbCard(Map<String, dynamic> entry, int index) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final rank = _parseI(entry['rank'] ?? (index + 1));
    final name = entry['user_name'] as String? ?? context.tr('anonymous');
    final secs = _parseI(entry['total_duration_seconds']);
    final sessions = _parseI(entry['total_sessions']);
    final days = _parseI(entry['total_meditation_days']);

    Color rankColor = _appTextSecondary(context);
    IconData? rankIcon;
    if (rank == 1) {
      // The podium is gold/silver/bronze by convention, so rank 1 and 3
      // take the brand's own gold and terracotta text roles rather than
      // raw medal hexes; rank 2 has no metallic token and reads as the
      // neutral it already was.
      rankColor = colors.secondaryText;
      rankIcon = Icons.emoji_events;
    } else if (rank == 2) {
      rankColor = colors.onSurfaceMuted;
      rankIcon = Icons.emoji_events;
    } else if (rank == 3) {
      rankColor = colors.accentText;
      rankIcon = Icons.emoji_events;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: rank <= 3
            ? rankColor.withValues(alpha: 0.06)
            : _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: rank <= 3
                ? rankColor.withValues(alpha: 0.4)
                : DesignTokens.of(context).colors.divider),
      ),
      child: Row(children: [
        // Rank badge
        SizedBox(
            width: 36,
            child: rankIcon != null
                ? Icon(rankIcon, color: rankColor, size: 28)
                : Text('#$rank',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: rankColor))),
        const SizedBox(width: 8),
        // Avatar — initials only, no profile picture for privacy
        CircleAvatar(
          radius: 22,
          backgroundColor: colors.primary.withValues(alpha: 0.10),
          child: Text(
            name.isNotEmpty ? name[0].toUpperCase() : '?',
            style: TextStyle(
                color: colors.accentText, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: _appTextPrimary(context))),
          const SizedBox(height: 2),
          Text(
              '$sessions ${context.tr('sessions_label')} • $days ${context.tr('days_label')}',
              style: TextStyle(
                  fontSize: 11, color: _appTextSecondary(context))),
        ])),
        // Duration badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(_fmtDur(secs),
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: colors.accentText)),
        ),
      ]),
    );
  }

  // ═══════════════ STATS TAB ════════════════════════════════════════════════
  Widget _buildStatsTab() {
    if (_loadingStats) return const Center(child: CircularProgressIndicator());
    if (_stats == null) return _emptyState(context.tr('no_sessions_yet'));

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionTitle(context.tr('lifetime')),
        _lifetimeGrid(),
        const SizedBox(height: 20),
        // ── Yearly breakdown ─────────────────────────────────────────────────
        if (_yearly.isNotEmpty) ...[
          _sectionTitle(context.tr('yearly_breakdown')),
          ..._yearly.map((y) => _yearCard(y)),
          const SizedBox(height: 20),
        ],
        // ── Monthly breakdown ────────────────────────────────────────────────
        if (_monthly.isNotEmpty) ...[
          _sectionTitle(context.tr('monthly_breakdown')),
          ..._monthly.take(6).map((m) => _monthCard(m)),
          const SizedBox(height: 20),
        ],
      ]),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(t,
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: _appTextPrimary(context))),
      );

  Widget _lifetimeGrid() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final lt = _stats?['lifetime'] as Map<String, dynamic>?;
    final List<Widget> tiles = [
        _miniStat(context.tr('total_time'), _fmtDur(_totalSeconds),
            Icons.timer_outlined, colors.accentText),
        _miniStat(context.tr('sessions'), '$_totalSessions',
            Icons.self_improvement, colors.secondaryText),
        _miniStat(context.tr('days_meditated'), '$_totalDays',
            Icons.calendar_today, colors.success),
        _miniStat(
            context.tr('current_streak'),
            '$_currentStreak ${context.tr('days_label')}',
            Icons.local_fire_department,
            colors.warning),
        _miniStat(
            context.tr('best_streak'),
            '$_longestStreak ${context.tr('days_label')}',
            Icons.emoji_events,
            colors.warning),
        _miniStat(context.tr('first_session'),
            _fmtDate(lt?['first_meditation_date']), Icons.flag,
            colors.onSurfaceMuted),
    ];
    // Task 30.9 (Requirement 7.5): a Column of IntrinsicHeight Rows rather
    // than a GridView with `childAspectRatio: 2.4`. A fixed aspect ratio ties
    // each tile's height to its width, so the stat value and its label were
    // clipped as the OS font size grew; here every row is as tall as its
    // taller tile and the two tiles in a row stay the same height. Spacing is
    // the grid's own 10lp cross/main spacing.
    return Column(
      children: [
        for (int i = 0; i < tiles.length; i += 2)
          Padding(
            padding:
                EdgeInsets.only(bottom: i + 2 < tiles.length ? 10 : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: 10),
                  Expanded(
                    child: i + 1 < tiles.length
                        ? tiles[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _miniStat(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DesignTokens.of(context).colors.divider),
      ),
      child: Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.bold, color: color)),
          Text(label,
              style:
                  TextStyle(fontSize: 10, color: _appTextSecondary(context))),
        ])),
      ]),
    );
  }

  Widget _yearCard(Map<String, dynamic> y) {
    final year = _parseI(y['year']);
    final secs = _parseI(y['total_duration_seconds']);
    final sess = _parseI(y['total_sessions']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: _surface(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DesignTokens.of(context).colors.divider)),
      child: Row(children: [
        Text('$year',
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: DesignTokens.of(context).colors.accentText)),
        const SizedBox(width: 16),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_fmtDur(secs),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          Text('$sess ${context.tr('sessions_label')}',
              style: TextStyle(
                  fontSize: 12, color: _appTextSecondary(context))),
        ])),
      ]),
    );
  }

  Widget _monthCard(Map<String, dynamic> m) {
    final bool isTe = LocalizationService().currentLocale.languageCode == 'te';
    final monthNamesEn = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final monthNamesTe = [
      '',
      'జన',
      'ఫిబ్ర',
      'మార్చి',
      'ఏప్రి',
      'మే',
      'జూన్',
      'జూలై',
      'ఆగ',
      'సెప్ట',
      'అక్టో',
      'నవం',
      'డిసెం'
    ];
    final monthNames = isTe ? monthNamesTe : monthNamesEn;
    final mon = _parseI(m['month']);
    final year = _parseI(m['year']);
    final secs = _parseI(m['total_duration_seconds']);
    final sess = _parseI(m['total_sessions']);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
          color: _surface(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DesignTokens.of(context).colors.divider)),
      child: Row(children: [
        SizedBox(
            width: 52,
            child: Text('${monthNames[mon]}\n$year',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: DesignTokens.of(context).colors.accentText),
                textAlign: TextAlign.center)),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_fmtDur(secs),
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          Text('$sess ${context.tr('sessions_label')}',
              style: TextStyle(
                  fontSize: 11, color: _appTextSecondary(context))),
        ])),
      ]),
    );
  }

  String _fmtDate(dynamic v) {
    if (v == null) return '—';
    try {
      return DateFormat('MMM dd, yyyy').format(DateTime.parse(v.toString()));
    } catch (_) {
      return '—';
    }
  }

  Widget _emptyState(String msg) => Center(
          child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.self_improvement,
              size: 64,
              color: _appTextSecondary(context).withValues(alpha: 0.35)),
          const SizedBox(height: 16),
          Text(msg,
              style: TextStyle(color: _appTextSecondary(context)),
              textAlign: TextAlign.center),
        ]),
      ));

  // ── Login gate ────────────────────────────────────────────────────────────
  Widget _buildLoginGate() => LoginGate(
        title: context.tr('meditation_journey'),
        featureHint: context.tr('journey_login_hint'),
        showBackButton: true,
      );
}
