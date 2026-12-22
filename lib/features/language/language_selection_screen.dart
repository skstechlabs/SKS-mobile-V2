import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/localization_service.dart';

// ── Token lookups ─────────────────────────────────────────────────────────
//
// This screen read the literal `AppTheme.cream`/`textPrimary`/
// `textSecondary`/`Colors.white`/`Colors.black` constants directly, so it
// stayed light-colored on a dark canvas. The first fix wrapped the text
// roles in a `Theme.of(context).brightness` branch, which only moved the
// problem: a branch here and a fixed fill at the call site is the pairing
// the field report hit. All four are now PURE token lookups — one role in,
// one `AppColorTokens` field out, no brightness read in this file — so the
// light/dark pair lives where the contrast matrix can measure it.
Color _appBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

Color _appSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

Color _appTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

Color _appTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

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
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: _appBackground(context),
      appBar: widget.isFromSettings
          ? AppBar(
              backgroundColor: _appBackground(context),
              elevation: 0,
              leading: IconButton(
                icon: Icon(
                  Icons.arrow_back,
                  color: _appTextPrimary(context),
                ),
                tooltip: context.tr('back'),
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
                              color: colors.primary.withValues(alpha: 0.2),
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
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colors.surfaceElevated,
                                ),
                                child: Icon(
                                  Icons.person,
                                  size: 60,
                                  color: colors.primary,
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
                          symbol: 'A',
                        ),
                        const SizedBox(height: 16),
                        _buildLanguageOption(
                          languageCode: 'te',
                          languageName: context.tr('telugu'),
                          symbol: 'అ',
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
                      backgroundColor: colors.accentFill,
                      foregroundColor: colors.onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                      disabledBackgroundColor:
                          colors.onSurfaceMuted.withValues(alpha: 0.3),
                    ),
                    child: _isChanging
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: colors.onAccent,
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

                  // Appearance, on the first-run surface only. Theme is a
                  // user preference in exactly the way language is — both
                  // live in `SharedPreferences`, neither needs a session —
                  // but `/settings/theme`'s only other entry point is
                  // Profile, which renders a `LoginGate` while signed out.
                  // Without this a signed-out user could not override the
                  // OS theme in either direction. In settings mode the row
                  // is omitted: the user arrived here from Profile, which
                  // already lists Appearance directly above Language.
                  if (!widget.isFromSettings) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => context.push('/settings/theme'),
                      icon: Icon(
                        Icons.brightness_6_outlined,
                        size: 20,
                        color: colors.accentText,
                      ),
                      label: Text(
                        context.tr('appearance'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.accentText,
                        ),
                      ),
                    ),
                  ],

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
    required String symbol,
  }) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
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
              ? colors.primary.withValues(alpha: 0.1)
              : _appSurface(context),
          borderRadius: BorderRadius.circular(16),
          // `outline` on the unselected card: that border is the option's
          // only affordance, so the user has to see it to pick one.
          border: Border.all(
            color: isSelected ? colors.primary : colors.outline,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.2),
                    blurRadius: 12,
                    spreadRadius: 2,
                  ),
                ]
              : [AppTheme.softShadow],
        ),
        child: Row(
          children: [
            // Language symbol badge. Decorative: the language name beside it
            // is what assistive tech reads, so the glyph is excluded.
            ExcludeSemantics(
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: isSelected
                      ? colors.primary.withValues(alpha: 0.1)
                      : colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    symbol,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                      color: isSelected
                          ? colors.accentText
                          : _appTextPrimary(context),
                    ),
                  ),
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
                      ? colors.accentText
                      : _appTextPrimary(context),
                ),
              ),
            ),

            // Check Icon
            if (isSelected)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.accentFill,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check,
                  color: colors.onAccent,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
