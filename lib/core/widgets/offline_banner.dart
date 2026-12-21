import 'package:flutter/material.dart';
import '../services/connectivity_service.dart';
import '../theme/design_tokens.dart';
import '../services/localization_service.dart';

/// Wraps [child] and shows a persistent offline banner at the top when offline.
/// The banner has a "Retry" button that re-checks connectivity.
class OfflineBanner extends StatefulWidget {
  final Widget child;

  const OfflineBanner({super.key, required this.child});

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  final ConnectivityService _connectivity = ConnectivityService();
  bool _isRetrying = false;

  @override
  void initState() {
    super.initState();
    _connectivity.addListener(_onConnectivityChanged);
  }

  @override
  void dispose() {
    _connectivity.removeListener(_onConnectivityChanged);
    super.dispose();
  }

  void _onConnectivityChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _retry() async {
    setState(() => _isRetrying = true);
    await _connectivity.recheck();
    if (mounted) setState(() => _isRetrying = false);
  }

  @override
  Widget build(BuildContext context) {
    // The banner is a PLATE, not a status-colored bar: it is deliberately
    // the opposite polarity of the page (the way a Material snackbar is),
    // so a transient connectivity message reads as an overlay rather than
    // as page content. `inverseSurface`/`onInverseSurface` is the bound
    // pair for exactly that role — routing it to a page surface would make
    // it cream-on-cream in light mode and invisible.
    final AppColorTokens colors = DesignTokens.of(context).colors;
    // Use a Stack-based approach so the banner overlays the content
    // without disrupting the layout tree (no nested Expanded issues).
    return Stack(
      children: [
        widget.child,
        if (_connectivity.isOffline)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Material(
              // token-exempt: no fill at all — the banner Container paints
              color: Colors.transparent,
              child: Container(
                width: double.infinity,
                color: colors.inverseSurface,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      Icon(Icons.wifi_off,
                          color: colors.onInverseSurface, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          context.tr('offline_features_notice'),
                          style: TextStyle(
                            color: colors.onInverseSurface,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Semantics(
                        label: context.tr('retry_connection'),
                        button: true,
                        child: GestureDetector(
                          onTap: _isRetrying ? null : _retry,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              // A filled accent chip inside the plate, so
                              // it takes the accent pair rather than
                              // anything from the status group.
                              color: colors.accentFill,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: _isRetrying
                                ? SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      color: colors.onAccent,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    context.tr('retry'),
                                    style: TextStyle(
                                      color: colors.onAccent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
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
    );
  }
}

/// A simple widget that shows an "offline" full-page message with a retry button.
/// Use this for screens that REQUIRE internet (classes, events, etc.).
class OfflineScreen extends StatefulWidget {
  final String message;
  final VoidCallback? onRetry;

  const OfflineScreen({
    super.key,
    this.message = 'This feature requires an internet connection.',
    this.onRetry,
  });

  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  bool _isRetrying = false;

  Future<void> _retry() async {
    setState(() => _isRetrying = true);
    final isOnline = await ConnectivityService().recheck();
    if (mounted) {
      setState(() => _isRetrying = false);
      if (isOnline && widget.onRetry != null) {
        widget.onRetry!();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 72,
              color: colors.unselectedIconColor,
            ),
            const SizedBox(height: 24),
            Text(
              context.tr('you_are_offline'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.onBackground,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceMuted,
                    height: 1.5,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _isRetrying ? null : _retry,
              icon: _isRetrying
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: colors.onAccent,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.refresh),
              label: Text(_isRetrying ? 'Checking...' : 'Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accentFill,
                foregroundColor: colors.onAccent,
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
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
}
