import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/widgets/login_gate.dart';
import '../auth/auth_state.dart';
import '../../core/services/localization_service.dart';

// Token lookups (dark-theme overhaul,
// `.agents/tasks/dark-theme-overhaul/design.md`). This page read
// `AppTheme.cream`/`textPrimary`/`textSecondary`/`Colors.white` literally,
// so it stayed light-colored on a dark canvas. The first fix wrapped the
// text roles in a `Theme.of(context).brightness` branch, which only moved
// the problem: a branch here and a fixed fill at the call site is the
// pairing the field report hit. All three are now PURE token lookups — one
// role in, one `AppColorTokens` field out, no brightness read in this file
// — so the light/dark pair lives where the contrast matrix measures it.
Color _appTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

Color _appTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

Color _surface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Full sessions list with year/month filters and infinite scroll pagination.
/// Security: server always scopes results to the authenticated user's UID.
class MeditationSessionsPage extends StatefulWidget {
  const MeditationSessionsPage({Key? key}) : super(key: key);

  @override
  State<MeditationSessionsPage> createState() => _MeditationSessionsPageState();
}

class _MeditationSessionsPageState extends State<MeditationSessionsPage> {
  final ApiService _api = ApiService();
  final ScrollController _scroll = ScrollController();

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

  // ── Filter state ───────────────────────────────────────────────────────────
  int? _selectedYear;
  int? _selectedMonth;

  // ── Pagination state ───────────────────────────────────────────────────────
  final List<Map<String, dynamic>> _sessions = [];
  int _currentPage = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = false; // first load / filter change
  bool _loadingMore = false; // pagination append
  bool _hasMore = false;

  static const int _pageSize = 10;

  // ── Year options (current year going back 5 years) ────────────────────────
  final int _currentYear = DateTime.now().year;
  List<int> get _yearOptions => List.generate(6, (i) => _currentYear - i);

  static const List<String> _monthNames = [
    '',
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  void initState() {
    super.initState();
    _selectedYear = _currentYear;
    _fetchPage(1, replace: true);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // ── Infinite scroll trigger ───────────────────────────────────────────────
  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200 &&
        !_loadingMore &&
        _hasMore) {
      _fetchPage(_currentPage + 1, replace: false);
    }
  }

  Future<void> _fetchPage(int page, {required bool replace}) async {
    if (replace) {
      setState(() {
        _loading = true;
      });
    } else {
      setState(() {
        _loadingMore = true;
      });
    }

    try {
      final r = await _api.getMeditationSessions(
        page: page,
        limit: _pageSize,
        year: _selectedYear,
        month: _selectedMonth,
      );

      if (!mounted) return;

      if (r['success'] == true) {
        final newSessions =
            List<Map<String, dynamic>>.from(r['sessions'] ?? []);
        final pagination = r['pagination'] as Map<String, dynamic>? ?? {};
        final total = (pagination['total'] as int?) ?? 0;
        final totalPages = (pagination['totalPages'] as int?) ?? 1;
        final hasMore = (pagination['hasMore'] as bool?) ?? false;

        setState(() {
          if (replace) _sessions.clear();
          _sessions.addAll(newSessions);
          _currentPage = page;
          _totalPages = totalPages;
          _total = total;
          _hasMore = hasMore;
          _loading = false;
          _loadingMore = false;
        });
      } else {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
    }
  }

  void _applyFilters() {
    _fetchPage(1, replace: true);
  }

  String _fmtDur(int secs) {
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoggedIn) {
      return LoginGate(
        title: context.tr('my_sessions'),
        featureHint: '📅 Browse all your meditation sessions with filters',
        showBackButton: true,
      );
    }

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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('my_sessions'),
                style: TextStyle(
                    color: DesignTokens.of(context).colors.accentText,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            if (_total > 0)
              Text('$_total sessions found',
                  style: TextStyle(
                      color: _appTextSecondary(context), fontSize: 12)),
          ],
        ),
      ),
      body: Column(
        children: [
          // ── Filter bar ─────────────────────────────────────────────────────
          _buildFilterBar(),
          // ── Sessions list ──────────────────────────────────────────────────
          Expanded(child: _buildList()),
        ],
      ),
    );
  }

  // ── Filter bar ─────────────────────────────────────────────────────────────
  Widget _buildFilterBar() {
    return Container(
      color: _surface(context),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          // Year dropdown
          Expanded(
              child: _dropdownField<int>(
            label: context.tr('year'),
            value: _selectedYear,
            items: [
              DropdownMenuItem<int>(
                  value: null, child: Text(context.tr('all_years'))),
              ..._yearOptions.map(
                  (y) => DropdownMenuItem<int>(value: y, child: Text('$y'))),
            ],
            onChanged: (v) {
              setState(() {
                _selectedYear = v;
                _selectedMonth = null;
              });
              _applyFilters();
            },
          )),
          const SizedBox(width: 10),
          // Month dropdown — only shown when a year is selected
          Expanded(
              child: _dropdownField<int>(
            label: context.tr('month'),
            value: _selectedMonth,
            enabled: _selectedYear != null,
            items: [
              DropdownMenuItem<int>(
                  value: null, child: Text(context.tr('all_months'))),
              ...List.generate(
                  12,
                  (i) => DropdownMenuItem<int>(
                        value: i + 1,
                        child: Text(_monthNames[i + 1]),
                      )),
            ],
            onChanged: _selectedYear == null
                ? null
                : (v) {
                    setState(() => _selectedMonth = v);
                    _applyFilters();
                  },
          )),
        ],
      ),
    );
  }

  Widget _dropdownField<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
    bool enabled = true,
  }) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        // The disabled state used to fall back to the light-only
        // `AppTheme.tagBg` saffron tint, then to a brightness branch around
        // it. `surfaceElevated` is the one role that reads as "a step off
        // the card, not interactive" in BOTH palettes.
        color: enabled ? _surface(context) : colors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        // `outline`, not `divider`: this border is the dropdown's only
        // affordance, so the user has to see it to operate the control.
        border: Border.all(color: enabled ? colors.outline : colors.divider),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: enabled ? onChanged : null,
          isExpanded: true,
          hint: Text(label,
              style: TextStyle(fontSize: 13, color: _appTextSecondary(context))),
          style: TextStyle(fontSize: 13, color: _appTextPrimary(context)),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
        ),
      ),
    );
  }

  // ── Sessions list ──────────────────────────────────────────────────────────
  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_sessions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.self_improvement,
                size: 64,
                color: _appTextSecondary(context).withValues(alpha: 0.35)),
            const SizedBox(height: 16),
            Text(context.tr('no_sessions_found'),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: _appTextPrimary(context))),
            const SizedBox(height: 8),
            Text(
              _selectedYear != null
                  ? 'No sessions in ${_selectedYear ?? ""}${_selectedMonth != null ? " · ${_monthNames[_selectedMonth!]}" : ""}'
                  : 'You haven\'t recorded any sessions yet.',
              style: TextStyle(color: _appTextSecondary(context)),
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _fetchPage(1, replace: true),
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
        itemCount: _sessions.length + (_hasMore ? 1 : 0),
        itemBuilder: (_, i) {
          if (i == _sessions.length) {
            // Loading spinner at the bottom while fetching next page
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return _sessionCard(_sessions[i]);
        },
      ),
    );
  }

  Widget _sessionCard(Map<String, dynamic> s) {
    final dur = (s['duration_seconds'] as num?)?.toInt() ?? 0;
    final stRaw = s['started_at'] as String?;
    final date = s['session_date'] as String?;
    final notes = s['notes'] as String?;
    DateTime? dt;
    try {
      dt = stRaw != null ? DateTime.parse(stRaw) : null;
    } catch (_) {}

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DesignTokens.of(context).colors.divider),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: DesignTokens.of(context).colors.accentGradientStops),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.self_improvement,
              color: DesignTokens.of(context).colors.onAccent, size: 24),
        ),
        title: Text(_fmtDur(dur),
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: _appTextPrimary(context))),
        subtitle: Text(
          dt != null
              ? DateFormat('MMM dd, yyyy • hh:mm a').format(dt)
              : (date ?? ''),
          style: TextStyle(fontSize: 12, color: _appTextSecondary(context)),
        ),
        trailing: notes != null && notes.isNotEmpty
            ? Tooltip(
                message: notes,
                child: Icon(Icons.edit_note_rounded,
                    color: DesignTokens.of(context).colors.primary, size: 20),
              )
            : Icon(Icons.check_circle_outline,
                color: DesignTokens.of(context).colors.success, size: 20),
        onTap: notes != null && notes.isNotEmpty
            ? () => _showNotes(dt, dur, notes)
            : null,
      ),
    );
  }

  void _showNotes(DateTime? dt, int dur, String notes) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: DesignTokens.of(context)
                            .colors
                            .accentGradientStops),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.self_improvement,
                      color: DesignTokens.of(context).colors.onAccent,
                      size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(_fmtDur(dur),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      if (dt != null)
                        Text(DateFormat('MMM dd, yyyy').format(dt),
                            style: TextStyle(
                                fontSize: 12,
                                color: _appTextSecondary(context))),
                    ])),
              ]),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),
              Row(children: [
                Icon(Icons.edit_note_rounded,
                    color: DesignTokens.of(context).colors.primary, size: 18),
                const SizedBox(width: 8),
                Flexible(
                    child: Text(context.tr('journal_entry'),
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color:
                                DesignTokens.of(context).colors.onSurface))),
              ]),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: DesignTokens.of(context).colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: DesignTokens.of(context).colors.divider),
                ),
                child: Text(notes,
                    style: const TextStyle(fontSize: 14, height: 1.5)),
              ),
            ]),
      ),
    );
  }
}
