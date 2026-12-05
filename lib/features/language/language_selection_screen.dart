import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/localization_service.dart';

// ── Theme-aware color helpers (Checkpoint 32, Requirement 14.7) ───────────
//
// This screen previously read the literal `AppTheme.cream`/
// `AppTheme.textPrimary`/`AppTheme.textSecondary`/`Colors.white`/
// `Colors.black` constants directly, so it stayed light-colored
// (near-unreadable against a dark background/surface) when the user
// switched to dark mode. `_appBackground`/`_appSurface` resolve the
// page's `AppTheme.cream` scaffold/app-bar background and `Colors.white`
// language-option-card background to `DesignTokens.of(context).colors
// .background`/`.surface` — in light mode these are byte-identical to
// the previous literals (`AppColorTokens.light.background` is
// `AppTheme.cream`; `AppColorTokens.light.surface` is `AppTheme
// .cardSurface`, i.e. exactly `Colors.white`), so light mode is
// unchanged. `_appTextPrimary`/`_appTextSecondary` mirror the identical
// pattern already used by `home_page.dart`/`all_songs_page.dart` for the
// `AppTheme.textPrimary`/`textSecondary` literals.
Color _appBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

Color _appSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

Color _appTextPrimary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

Color _appTextSecondary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : AppTheme.textSecondary;

class LanguageSelectionScreen extends StatefulWidget {
  final bool isFromSettings;

  const LanguageSelectionScreen({
    super.key,
    this.isFromSettings = false,
  });

  @override
  State<LanguageSelectionScreen> createState() =>
      _LanguageSelectionScreenState();
}

class _LanguageSelectionScreenState extends State<LanguageSelectionScreen>
    with SingleTickerProviderStateMixin {
  final LocalizationService _localizationService = LocalizationService();
  String? _selectedLanguage;
  bool _isChanging = false; // loading state during language change
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _selectedLanguage = _localizationService.currentLocale.languageCode;

    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeIn,
    ));

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    ));

    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _handleLanguageSelection() async {
    if (_selectedLanguage == null || _isChanging) return;

    setState(() => _isChanging = true);

    try {
      // Change language — this loads the JSON and syncs to backend
      await _localizationService.changeLanguage(_selectedLanguage!);
    } finally {
      if (mounted) setState(() => _isChanging = false);
    }

    if (!mounted) return;

    if (widget.isFromSettings) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _appBackground(context),
      appBar: widget.isFromSettings
          ? AppBar(
              backgroundColor: _appBackground(context),
              elevation: 0,
              leading: IconButton(
                icon: Icon(
                  Icons.arrow_back,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppTheme.textPrimaryDark
                      : Colors.black,
                ),
                tooltip: 'Back',
                onPressed: () => context.pop(),
              ),
              title: Text(
                context.tr('change_language'),
                style: TextStyle(
                  color: _appTextPrimary(context),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _slideAnimation,
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.isFromSettings) ...[
                    const SizedBox(height: 40),
                    // Guruji Logo
                    Center(
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.saffron.withValues(alpha: 0.2),
                              blurRadius: 20,
                              spreadRadius: 5,
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'assets/images/Guruji_logo.JPG',
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: AppTheme.beige,
                                ),
                                child: const Icon(
                                  Icons.person,
                                  size: 60,
                                  color: AppTheme.primary,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 40),
                  ],

                  // Title
                  Text(
                    context.tr('language_selection_title'),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: _appTextPrimary(context),
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 12),

                  // Subtitle
                  Text(
                    context.tr('language_selection_subtitle'),
                    style: TextStyle(
                      fontSize: 16,
                      color: _appTextSecondary(context),
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 48),

                  // Language Options
                  Expanded(
                    child: ListView(
                      children: [
                        _buildLanguageOption(
                          languageCode: 'en',
                          languageName: context.tr('english'),
                          icon: '🇬🇧',
                        ),
                        const SizedBox(height: 16),
                        _buildLanguageOption(
                          languageCode: 'te',
                          languageName: context.tr('telugu'),
                          icon: '🇮🇳',
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Continue Button
                  ElevatedButton(
                    onPressed: (_selectedLanguage != null && !_isChanging)
                        ? _handleLanguageSelection
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.saffron,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                      disabledBackgroundColor:
                          AppTheme.textSecondary.withValues(alpha: 0.3),
                    ),
                    child: _isChanging
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : Text(
                            context.tr('continue'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),

                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLanguageOption({
    required String languageCode,
    required String languageName,
    required String icon,
  }) {
    final isSelected = _selectedLanguage == languageCode;

    return InkWell(
      onTap: () {
        setState(() {
          _selectedLanguage = languageCode;
        });
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.saffron.withValues(alpha: 0.1)
              : _appSurface(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? AppTheme.saffron
                : _appTextSecondary(context).withValues(alpha: 0.2),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppTheme.saffron.withValues(alpha: 0.2),
                    blurRadius: 12,
                    spreadRadius: 2,
                  ),
                ]
              : [AppTheme.softShadow],
        ),
        child: Row(
          children: [
            // Flag Icon
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppTheme.saffron.withValues(alpha: 0.1)
                    : (Theme.of(context).brightness == Brightness.dark
                        ? _appSurface(context)
                        : AppTheme.beige.withValues(alpha: 0.3)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(
                  icon,
                  style: const TextStyle(fontSize: 28),
                ),
              ),
            ),

            const SizedBox(width: 16),

            // Language Name
            Expanded(
              child: Text(
                languageName,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? AppTheme.saffron
                      : _appTextPrimary(context),
                ),
              ),
            ),

            // Check Icon
            if (isSelected)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppTheme.saffron,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check,
                  color: Colors.white,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
