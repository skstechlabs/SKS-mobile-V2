import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/utils/event_localization.dart';

class EventsPage extends StatefulWidget {
  const EventsPage({super.key});

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  final _apiService = ApiService();
  List<Map<String, dynamic>> _events = [];
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    // Load events on init
    _loadEvents(forceRefresh: true);
    // Rebuild so event text follows the selected language (en <-> te).
    LocalizationService().addListener(_onLocaleChanged);
  }

  @override
  void dispose() {
    LocalizationService().removeListener(_onLocaleChanged);
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reload events when page becomes visible (but not on first load)
    if (_hasLoadedOnce && mounted) {
      _loadEvents(forceRefresh: true);
    }
    _hasLoadedOnce = true;
  }

  Future<void> _loadEvents({bool forceRefresh = false}) async {
    if (!mounted) return;

    // Only show loading on initial load, not on refresh
    if (!forceRefresh) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final response = await _apiService.getEvents(forceRefresh: forceRefresh);

      if (response['success'] == true && mounted) {
        setState(() {
          _events = List<Map<String, dynamic>>.from(response['events'] ?? []);
          _isLoading = false;
        });
      } else if (mounted) {
        setState(() {
          _errorMessage = response['message'] ?? 'Failed to load events';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Network error. Please check your connection.';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _registerForEvent(int eventId) async {
    final response = await _apiService.registerForEvent(eventId);

    if (response['success'] == true && mounted) {
      // Takes the themed `snackBarTheme` plate and carries its severity in
      // a leading icon rather than painting its own green/red one.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: _snackContent(
              Icons.check_circle_outline,
              DesignTokens.of(context).colors.success,
              context.tr('successfully_registered')),
        ),
      );
      _loadEvents(forceRefresh: true); // Force refresh after registration
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: _snackContent(
              Icons.error_outline,
              DesignTokens.of(context).colors.error,
              response['message'] ?? context.tr('failed_to_register')),
        ),
      );
    }
  }

  /// A snackbar's content row: the themed plate plus a leading [icon]
  /// tinted with the matching status token.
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
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline,
                size: 64, color: colors.unselectedIconColor),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: TextStyle(fontSize: 16, color: colors.onSurfaceMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadEvents,
              child: Text(context.tr('retry')),
            ),
          ],
        ),
      );
    }

    if (_events.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.event_busy,
                size: 64, color: colors.unselectedIconColor),
            const SizedBox(height: 16),
            Text(
              context.tr('no_upcoming_events'),
              style: TextStyle(fontSize: 18, color: colors.onSurfaceMuted),
            ),
            const SizedBox(height: 8),
            Text(
              context.tr('check_back_later'),
              style: TextStyle(color: colors.onSurfaceMuted),
            ),
          ],
        ),
      );
    }

    // Performance: more than 20 events is plausible for this screen (an
    // unbounded `/api/events` response, not capped client-side like the
    // home page's 3-event preview), so the list is built lazily via
    // `ListView.builder` instead of eagerly mapping every event into a
    // `Column` up front (Requirement 15.4). The header (title + subtitle)
    // renders as item 0 so it scrolls away with the list exactly as it did
    // inside the original `Column`, with no visual change.
    return RefreshIndicator(
      color: colors.primary,
      onRefresh: () => _loadEvents(forceRefresh: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        itemCount: _events.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('events'),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: contentTextPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  context.tr('join_spiritual_gatherings'),
                  style:
                      TextStyle(fontSize: 13, color: contentTextSecondary(context)),
                ),
                const SizedBox(height: 20),
              ],
            );
          }
          return _buildEventCard(_events[index - 1]);
        },
      ),
    );
  }

  Widget _buildEventCard(Map<String, dynamic> event) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final eventId = event['id'] as int;
    final title = localizedEventField(event, 'title') ?? '';
    final description = localizedEventField(event, 'description');
    final eventDate = event['eventDate'] as String?;
    final eventTime = event['eventTime'] as String?;
    final location = localizedEventField(event, 'location');
    final imageUrl = event['imageUrl'] as String?;
    final registrationLink = event['registrationLink'] as String?;
    final isRegistered = event['isRegistered'] as bool? ?? false;

    // Format date to "22 Jul 2026"
    String displayDate = '';
    if (eventDate != null && eventDate.isNotEmpty) {
      try {
        final dt = DateTime.parse(eventDate).toLocal();
        const months = [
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
        displayDate = '${dt.day} ${months[dt.month - 1]} ${dt.year}';
      } catch (_) {
        displayDate = eventDate;
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: contentSurface(context),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [AppTheme.cardShadow],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Top image ────────────────────────────────────────────────
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: SizedBox(
              width: double.infinity,
              height: 180,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Saffron gradient — always visible even if image fails
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors.accentGradientStops,
                      ),
                    ),
                    child: Center(
                      child: Icon(Icons.event_rounded,
                          size: 52,
                          color: colors.onAccent.withValues(alpha: 0.5)),
                    ),
                  ),
                  // Network image on top — loads silently, shows when available
                  if (imageUrl != null && imageUrl.isNotEmpty)
                    Image.network(
                      imageUrl,
                      width: double.infinity,
                      height: 180,
                      fit: BoxFit.cover,
                      loadingBuilder: (_, child, progress) =>
                          progress == null ? child : const SizedBox.shrink(),
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),

          // ── Details ───────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: contentTextPrimary(context),
                    height: 1.3,
                  ),
                ),

                // Description
                if (description != null && description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: TextStyle(
                        fontSize: 13,
                        color: contentTextSecondary(context),
                        height: 1.5),
                  ),
                ],

                const SizedBox(height: 10),

                // Date + time + location row
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    if (displayDate.isNotEmpty)
                      _metaChip(Icons.calendar_today_rounded, displayDate,
                          colors.accentText),
                    if (eventTime != null && eventTime.isNotEmpty)
                      _metaChip(Icons.access_time_rounded, eventTime,
                          contentTextSecondary(context)),
                    if (location != null && location.isNotEmpty)
                      _metaChip(Icons.location_on_rounded, location,
                          contentTextSecondary(context)),
                  ],
                ),

                const SizedBox(height: 14),

                // Register button
                SizedBox(
                  width: double.infinity,
                  child: isRegistered
                      ? Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: colors.success.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: colors.success.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.check_circle,
                                  size: 16, color: colors.success),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  context.tr('already_registered'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Semantics(
                          label: context.tr('register_now'),
                          button: true,
                          child: GestureDetector(
                            onTap: () {
                              if (registrationLink != null &&
                                  registrationLink.isNotEmpty) {
                                // External link — open in browser
                                _launchUrl(registrationLink);
                              } else {
                                // In-app backend registration
                                _registerForEvent(eventId);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: colors.accentGradientStops,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: colors.accentFill
                                        .withValues(alpha: 0.28),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.how_to_reg_rounded,
                                      color: colors.onAccent, size: 17),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      context.tr('register_now'),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onAccent,
                                        letterSpacing: 0.3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaChip(IconData icon, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
                fontSize: 12, color: color, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  Future<void> _launchUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      if (!await canLaunchUrl(uri)) return;
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}
