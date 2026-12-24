import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/constants/countries.dart';
import '../../core/constants/country_dial_codes.dart';
import '../../core/constants/profile_options.dart';
import '../../core/constants/relations.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/utils/date_of_birth.dart';
import '../../core/widgets/form/app_dropdown_field.dart';
import '../../core/widgets/form/app_form_field.dart';
import '../../core/widgets/press_scale.dart';
import 'auth_state.dart';
import 'auth_theme_helpers.dart';

/// Field ids. Used as each field's `FormBuilder` name, as the key of
/// [_EnhancedProfileSetupScreenState._errors], and in widget `Key`s
/// (`profile_field_<id>`), so they must stay stable and language-neutral.
class _F {
  static const name = 'full_name';
  static const mobile = 'mobile';
  static const gender = 'gender';
  static const dob = 'date_of_birth';
  static const city = 'city';
  static const profession = 'profession';
  static const nativeLanguage = 'native_language';
  static const country = 'country';
  static const address = 'full_address';
  static const referral = 'how_did_you_know';
  static const referralOther = 'how_did_you_know_other';
  static const referrerName = 'referrer_name';
  static const referrerMobile = 'referrer_mobile';
  static const referrerRelation = 'referrer_relation';
  static const comments = 'comments';
}

final RegExp _mobileRe = RegExp(r'^\+?[0-9]{7,15}$');

class EnhancedProfileSetupScreen extends StatefulWidget {
  final bool isEditMode;
  const EnhancedProfileSetupScreen({super.key, this.isEditMode = false});

  @override
  State<EnhancedProfileSetupScreen> createState() =>
      _EnhancedProfileSetupScreenState();
}

class _EnhancedProfileSetupScreenState
    extends State<EnhancedProfileSetupScreen> {
  final _authState = AuthState();
  final _apiService = ApiService();
  final _imagePicker = ImagePicker();

  // Step tracking
  int _step = 0;
  static const int _totalSteps = 3;

  // Step 1 controllers
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  String? _selectedGender;
  File? _profileImage;
  bool _isGoogleUser = false;
  bool _mobileEditable = false;

  // Step 2: Address & Profession
  final _dobCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _professionCtrl = TextEditingController();
  final _fullAddressCtrl = TextEditingController();
  String? _selectedLanguage;
  String? _selectedCountry;

  // Step 3: A few more details
  String? _selectedReferral;
  final _referralOtherCtrl = TextEditingController();
  final _referrerNameCtrl = TextEditingController();
  final _referrerMobileCtrl = TextEditingController();
  String? _selectedRelation;
  final _commentsCtrl = TextEditingController();

  bool _isLoading = false;

  /// Validation errors shown under each field, keyed by [_F] id. Filled
  /// when the user taps Continue / Save; a field's error is cleared as
  /// soon as that field changes.
  final Map<String, String> _errors = {};

  // Task 26.8 (Form_Component migration): `AppFormField`/`AppDropdownField`
  // only honor their `initialValue` the first time a given field is built
  // (standard `FormField` semantics) — unlike the old `TextEditingController`-
  // bound `TextFormField`/`DropdownButtonFormField`, which picked up a
  // controller mutation on any rebuild. `_loadProfile()` (edit mode) still
  // writes into the *same* controllers as before so `_submit()`/`_validateStep()`
  // keep reading from one unchanged source of truth, but this token is bumped
  // alongside that write so every `AppFormField`/`AppDropdownField`'s `Key`
  // changes once profile data has loaded, forcing a fresh mount that actually
  // picks up the loaded text/selection — see `_field()`/`_dropdown()` below.
  int _profileLoadToken = 0;

  @override
  void initState() {
    super.initState();
    _selectedLanguage = 'Telugu';
    _selectedCountry = CountryConstants.defaultCountry;
    final user = _authState.user;
    if (user != null) {
      _isGoogleUser = user.authProvider == 'google';
      final hasMobile = user.mobile.isNotEmpty && _mobileRe.hasMatch(user.mobile);
      _mobileEditable = _isGoogleUser && !hasMobile;
      if (!_mobileEditable) _mobileCtrl.text = user.mobile;
      if (user.name.isNotEmpty) _nameCtrl.text = user.name;
    }
    // Labels, option names and error messages follow the app language.
    LocalizationService().addListener(_onLocaleChanged);
    if (widget.isEditMode) _loadProfile();
  }

  @override
  void dispose() {
    LocalizationService().removeListener(_onLocaleChanged);
    for (final c in [
      _nameCtrl,
      _mobileCtrl,
      _dobCtrl,
      _cityCtrl,
      _professionCtrl,
      _fullAddressCtrl,
      _referralOtherCtrl,
      _referrerNameCtrl,
      _referrerMobileCtrl,
      _commentsCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onLocaleChanged() {
    if (!mounted) return;
    // Re-validate the visible errors so they show in the new language.
    if (_errors.isNotEmpty) {
      final shown = _errors.keys.toSet();
      final fresh = _stepErrors(_step)
        ..removeWhere((k, _) => !shown.contains(k));
      _errors
        ..clear()
        ..addAll(fresh);
    }
    setState(() {});
  }

  Future<void> _loadProfile() async {
    try {
      final r = await _apiService.getProfile();
      if (r['success'] == true && mounted) {
        final d = r['user'] as Map<String, dynamic>;
        setState(() {
          _nameCtrl.text = d['name'] as String? ?? '';
          _selectedGender = d['gender'] as String?;
          _cityCtrl.text = d['city'] as String? ?? '';
          _professionCtrl.text = d['profession'] as String? ?? '';
          _fullAddressCtrl.text =
              (d['full_address'] as String?) ?? (d['address'] as String?) ?? '';
          _commentsCtrl.text = d['comments'] as String? ?? '';
          _referrerNameCtrl.text = d['referrer_name'] as String? ?? '';
          _referrerMobileCtrl.text = d['referrer_mobile'] as String? ?? '';
          _referralOtherCtrl.text = d['how_did_you_know_other'] as String? ?? '';

          // Older profiles stored 'English' / 'తెలుగు (Telugu)' as
          // preferred_language; map them onto the native-language list.
          _selectedLanguage = NativeLanguages.match(
                  d['native_language'] as String? ??
                      d['preferred_language'] as String?) ??
              _selectedLanguage;

          // Older profiles may hold free text from the old "Others" field.
          // A value that isn't in the list is left unselected so the user
          // picks it again, rather than being silently replaced.
          final storedCountry = (d['country'] as String?)?.trim();
          _selectedCountry = storedCountry == null || storedCountry.isEmpty
              ? CountryConstants.defaultCountry
              : CountryConstants.match(storedCountry);

          _selectedReferral = ReferralSources.match(d['how_did_you_know'] as String?);
          final rel = d['referrer_relation'] as String?;
          _selectedRelation = RelationConstants.isValid(rel) ? rel : null;

          _dobCtrl.text = DateOfBirth.fromApi(d['date_of_birth']) ?? '';

          _profileLoadToken++;
        });
      }
    } catch (_) {}
  }

  void _next() {
    if (_step < _totalSteps - 1) {
      if (!_validateStep()) return;
      setState(() => _step++);
    } else {
      _submit();
    }
  }

  void _back() {
    if (_step > 0) {
      setState(() {
        _errors.clear();
        _step--;
      });
    }
  }

  /// Every rule for the fields on [step], as field id -> message.
  Map<String, String> _stepErrors(int step) {
    final e = <String, String>{};
    String t(String k) => context.tr(k);
    switch (step) {
      case 0:
        if (_nameCtrl.text.trim().length < 2) {
          e[_F.name] = t('pf_err_name');
        }
        if (_mobileEditable) {
          final m = _mobileCtrl.text.replaceAll(RegExp(r'[\s-]'), '');
          if (m.isEmpty) {
            e[_F.mobile] = t('pf_err_mobile_required');
          } else if (!_mobileRe.hasMatch(m)) {
            e[_F.mobile] = t('pf_err_mobile_invalid');
          }
        }
        if (_selectedGender == null) e[_F.gender] = t('pf_err_gender');
        break;
      case 1:
        final dobError = DateOfBirth.validate(_dobCtrl.text);
        if (dobError != null) {
          e[_F.dob] = switch (dobError) {
            DobError.required => t('pf_err_dob_required'),
            DobError.format => t('pf_err_dob_format'),
            DobError.invalid => t('pf_err_dob_invalid'),
            DobError.future => t('pf_err_dob_future'),
            DobError.age => t('pf_err_dob_age'),
          };
        }
        if (_cityCtrl.text.trim().isEmpty) e[_F.city] = t('pf_err_city');
        if (_selectedLanguage == null) {
          e[_F.nativeLanguage] = t('pf_err_native_language');
        }
        if (_selectedCountry == null) e[_F.country] = t('pf_err_country');
        if (_fullAddressCtrl.text.trim().length > 1000) {
          e[_F.address] = t('pf_err_address_long');
        }
        break;
      case 2:
        if (_selectedReferral == ReferralSources.other &&
            _referralOtherCtrl.text.trim().isEmpty) {
          e[_F.referralOther] = t('pf_err_specify');
        }
        final rm = _referrerMobileCtrl.text.replaceAll(RegExp(r'[\s-]'), '');
        if (rm.isNotEmpty && !_mobileRe.hasMatch(rm)) {
          e[_F.referrerMobile] = t('pf_err_mobile_invalid');
        }
        if (_commentsCtrl.text.trim().length > 2000) {
          e[_F.comments] = t('pf_err_comments_long');
        }
        break;
    }
    return e;
  }

  /// Shows every failing rule under its own field. Returns true when the
  /// current step is valid.
  bool _validateStep() {
    final e = _stepErrors(_step);
    setState(() {
      _errors
        ..clear()
        ..addAll(e);
    });
    return e.isEmpty;
  }

  /// Validates every step before saving. If an earlier step has a problem
  /// (e.g. edit mode with an incomplete older profile), that step is shown
  /// with its errors.
  bool _validateAll() {
    for (var s = 0; s < _totalSteps; s++) {
      final e = _stepErrors(s);
      if (e.isNotEmpty) {
        setState(() {
          _step = s;
          _errors
            ..clear()
            ..addAll(e);
        });
        return false;
      }
    }
    return true;
  }

  /// Clears [id]'s error once the user edits that field.
  void _clearError(String id) {
    if (_errors.remove(id) != null) setState(() {});
  }

  Future<void> _pickImage() async {
    final status = await Permission.photos.request();
    if (!mounted) return;
    if (!status.isGranted) {
      _snack(context.tr('pf_gallery_permission'));
      return;
    }
    final img = await _imagePicker.pickImage(
        source: ImageSource.gallery, maxWidth: 800, imageQuality: 85);
    if (img != null) setState(() => _profileImage = File(img.path));
  }

  /// Dial code shown before the mobile field: '+91' for India, otherwise the
  /// selected country's code. Null (no prefix) when the country is unknown.
  String? _mobilePrefix() {
    final String? code = CountryDialCodes.forCountry(_selectedCountry);
    return code == null ? null : '$code  ';
  }

  String? _opt(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _submit() async {
    if (!_validateAll()) return;
    setState(() => _isLoading = true);
    try {
      final dob = _dobCtrl.text.trim();
      final referral = _selectedReferral;
      final referralOther =
          referral == ReferralSources.other ? _opt(_referralOtherCtrl) : null;
      final referrerMobile = _opt(_referrerMobileCtrl)?.replaceAll(RegExp(r'[\s-]'), '');
      final result = widget.isEditMode
          ? await _apiService.updateProfile({
              'name': _nameCtrl.text.trim(),
              'gender': _selectedGender,
              'date_of_birth': dob,
              'city': _cityCtrl.text.trim(),
              'profession': _professionCtrl.text.trim(),
              'native_language': _selectedLanguage,
              'preferred_language': _selectedLanguage,
              'country': _selectedCountry,
              'full_address': _opt(_fullAddressCtrl),
              'how_did_you_know': referral ?? '',
              'how_did_you_know_other': referralOther,
              'referrer_name': _opt(_referrerNameCtrl),
              'referrer_mobile': referrerMobile,
              'referrer_relation': _selectedRelation,
              'comments': _opt(_commentsCtrl),
            })
          : await _apiService.completeProfile(
              name: _nameCtrl.text.trim(),
              gender: _selectedGender ?? 'Other',
              dateOfBirth: dob,
              city: _cityCtrl.text.trim(),
              profession: _opt(_professionCtrl) ?? 'Sadhak',
              nativeLanguage: _selectedLanguage!,
              country: _selectedCountry!,
              fullAddress: _opt(_fullAddressCtrl),
              howDidYouKnow: referral ?? 'Friends-Family',
              howDidYouKnowOther: referralOther,
              referrerName: _opt(_referrerNameCtrl),
              referrerMobile: referrerMobile,
              referrerRelation: _selectedRelation,
              comments: _opt(_commentsCtrl),
              mobile: _mobileEditable && _mobileCtrl.text.trim().isNotEmpty
                  ? _mobileCtrl.text.replaceAll(RegExp(r'[\s-]'), '')
                  : null,
            );
      if (!mounted) return;
      setState(() => _isLoading = false);
      if (result['success'] == true) {
        if (result['user'] != null) {
          final u = _authState.user!.copyWith(
            name: (result['user'] as Map)['name'] as String?,
            isProfileComplete: true,
          );
          await _authState.updateProfile(u);
        }
        if (!mounted) return;
        if (widget.isEditMode) {
          context.pop();
          _snack(context.tr('profile_updated'));
        } else {
          context.go('/notification-permission');
        }
      } else {
        _snack(result['message'] ?? context.tr('failed_to_save_profile'));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _snack(context.tr('pf_err_generic'));
    }
  }

  void _snack(String msg) {
    // Takes the themed `snackBarTheme` plate rather than painting its own
    // saffron one, and carries its severity in a leading icon.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.info_outline,
              size: 20, color: DesignTokens.of(context).colors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(msg)),
        ],
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: authBackground(context),
      appBar: AppBar(
        backgroundColor: authBackground(context),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_rounded,
              color: authTextPrimary(context), size: 20),
          tooltip: context.tr('back'),
          onPressed: () => _step > 0 ? _back() : context.pop(),
        ),
        title: Text(
          widget.isEditMode
              ? context.tr('edit_profile')
              : context.tr('create_profile'),
          style: TextStyle(
              color: colors.accentText,
              fontSize: 20,
              fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          // ── Step progress bar ─────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              children: [
                Row(
                  children: List.generate(_totalSteps, (i) {
                    final done = i <= _step;
                    return Expanded(
                      child: Container(
                        margin:
                            EdgeInsets.only(right: i < _totalSteps - 1 ? 6 : 0),
                        height: 4,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: done ? colors.primary : authDivider(context),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Task 30.1 (Requirement 12.1): wrapped in Flexible
                    // with a visible ellipsis — at narrow phone widths
                    // (360–390lp) this step title previously overflowed
                    // the Row (pushed out by the "Step X of Y" label on
                    // the other side) without any truncation indicator.
                    Flexible(
                      child: Text(
                        _stepTitles[_step],
                        style: TextStyle(
                            fontSize: 12,
                            color: authTextSecondary(context),
                            fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Step ${_step + 1} of $_totalSteps',
                      style: TextStyle(
                          fontSize: 12, color: authTextSecondary(context)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // ── Step content ──────────────────────────────────────────────
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              physics: const BouncingScrollPhysics(),
              child: _buildStep(),
            ),
          ),

          // ── Bottom button ─────────────────────────────────────────────
          Padding(
            // The bottom gap is the device inset plus 12, not a hardcoded
            // 28: 28 was a stand-in for an inset that is 34 under an
            // iPhone home indicator and up to 52 under Android 3-button
            // navigation, which left the primary action inside the system
            // UI region.
            padding: EdgeInsets.fromLTRB(
                20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
            child: Semantics(
              label: _step == _totalSteps - 1
                  ? context.tr('save_profile')
                  : context.tr('continue'),
              button: true,
              enabled: !_isLoading,
              // Button-press feedback via `PressScale` (Requirement 8.1).
              // It's a `Listener`-based wrapper that never consumes the
              // gesture, so the `GestureDetector.onTap` below (this screen's
              // signup/profile-save critical path) still fires at exactly
              // the same time it always did — the animation plays
              // concurrently rather than delaying the underlying action
              // (Requirement 8.4).
              child: PressScale(
                child: GestureDetector(
                  onTap: _isLoading ? null : _next,
                  child: Container(
                    width: double.infinity,
                    // 52 is a floor, not a fixed height — this is a gradient
                    // Container rather than a Material button, so it cannot
                    // read the theme's `minimumSize`. At large OS font sizes
                    // the label grows the box instead of being clipped by it.
                    constraints: const BoxConstraints(minHeight: 52),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors.accentGradientStops,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                            color: colors.accentFill.withValues(alpha: 0.35),
                            blurRadius: 14,
                            offset: const Offset(0, 5)),
                      ],
                    ),
                    child: Center(
                      child: _isLoading
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  color: colors.onAccent, strokeWidth: 2.5))
                          : Text(
                              _step == _totalSteps - 1
                                  ? context.tr('save_profile')
                                  : context.tr('continue'),
                              style: TextStyle(
                                  color: colors.onAccent,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<String> get _stepTitles => [
        context.tr('step_personal_info'),
        context.tr('step_address_profession'),
        context.tr('step_additional_details'),
      ];

  Widget _buildStep() {
    switch (_step) {
      case 0:
        return _buildStep1();
      case 1:
        return _buildStep2();
      case 2:
        return _buildStep3();
      default:
        return const SizedBox.shrink();
    }
  }

  String _req(String key) => '${context.tr(key)} *';

  // ── Step 1: Name, Gender, Photo ────────────────────────────────────────────
  Widget _buildStep1() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final genderError = _errors[_F.gender];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('tell_us_about_yourself'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: authTextPrimary(context))),
        const SizedBox(height: 4),
        Text(context.tr('your_basic_identity'),
            style: TextStyle(fontSize: 13, color: authTextSecondary(context))),
        const SizedBox(height: 24),

        // Photo picker
        Center(
          child: Semantics(
            label: context.tr('tap_to_add_photo'),
            button: true,
            child: GestureDetector(
              onTap: _pickImage,
              child: Stack(
                children: [
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.parchment,
                      border:
                          Border.all(color: colors.parchmentBorder, width: 2),
                    ),
                    child: _profileImage != null
                        ? ClipOval(
                            child:
                                Image.file(_profileImage!, fit: BoxFit.cover))
                        : Icon(Icons.person_rounded,
                            size: 46, color: colors.primary),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                          color: colors.accentFill,
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: colors.surface, width: 2)),
                      child: Icon(Icons.camera_alt_rounded,
                          size: 14, color: colors.onAccent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
            child: Text(context.tr('tap_to_add_photo'),
                style: TextStyle(fontSize: 12, color: authTextSecondary(context)))),
        const SizedBox(height: 24),

        _field(
            id: _F.name,
            label: _req('full_name'),
            hint: '',
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words),
        const SizedBox(height: 16),

        if (_mobileEditable) ...[
          _field(
              id: _F.mobile,
              label: _req('mobile_number'),
              hint: context.tr('pf_mobile_hint'),
              controller: _mobileCtrl,
              // Shows the dial code of the selected country (+91 for India).
              // Display only: the server adds the same code when it saves
              // a number typed without one.
              prefixText: _mobilePrefix(),
              keyboardType: TextInputType.phone),
          const SizedBox(height: 16),
        ],

        // Gender
        Text(_req('gender'),
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: authTextPrimary(context))),
        const SizedBox(height: 8),
        Row(
          key: const ValueKey('profile_gender_row'),
          children: ['Male', 'Female', 'Other'].map((g) {
            final sel = _selectedGender == g;
            final label = context.tr(g.toLowerCase());
            return Expanded(
              child: Semantics(
                label: label,
                button: true,
                selected: sel,
                child: GestureDetector(
                  onTap: () {
                    setState(() => _selectedGender = g);
                    _clearError(_F.gender);
                  },
                  child: Container(
                    margin: EdgeInsets.only(right: g != 'Other' ? 8 : 0),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: sel ? colors.accentFill : authSurface(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: sel
                              ? colors.accentFill
                              : genderError != null
                                  ? Theme.of(context).colorScheme.error
                                  : colors.outline),
                    ),
                    child: Text(label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: sel
                                ? colors.onAccent
                                : authTextSecondary(context),
                            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 13)),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (genderError != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(genderError,
                key: const ValueKey('profile_error_gender'),
                style: TextStyle(
                    fontSize: 12, color: Theme.of(context).colorScheme.error)),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  // ── Step 2: Address & Profession ───────────────────────────────────────────
  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('step_address_profession'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: authTextPrimary(context))),
        const SizedBox(height: 4),
        Text(context.tr('location_profession_subtitle'),
            style: TextStyle(fontSize: 13, color: authTextSecondary(context))),
        const SizedBox(height: 24),
        _field(
            id: _F.dob,
            label: _req('date_of_birth'),
            hint: context.tr('pf_dob_hint'),
            controller: _dobCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [DobInputFormatter()],
            remountToken: _dobToken,
            suffixIcon: IconButton(
              key: const ValueKey('profile_dob_picker'),
              icon: const Icon(Icons.calendar_month_outlined),
              tooltip: context.tr('pf_pick_date'),
              onPressed: _pickDob,
            )),
        const SizedBox(height: 16),
        _dropdown(
            id: _F.nativeLanguage,
            label: _req('native_language'),
            value: _selectedLanguage,
            items: NativeLanguages.values,
            labelOf: NativeLanguages.label,
            onChanged: (v) => setState(() => _selectedLanguage = v)),
        const SizedBox(height: 16),
        _field(
            id: _F.profession,
            label: context.tr('pf_profession'),
            hint: context.tr('optional'),
            controller: _professionCtrl,
            textCapitalization: TextCapitalization.words),
        const SizedBox(height: 16),
        _field(
            id: _F.address,
            label: context.tr('pf_full_address'),
            hint: context.tr('pf_address_hint'),
            controller: _fullAddressCtrl,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences),
        const SizedBox(height: 16),
        _field(
            id: _F.city,
            label: _req('pf_city'),
            hint: '',
            controller: _cityCtrl,
            textCapitalization: TextCapitalization.words),
        const SizedBox(height: 16),
        _dropdown(
            id: _F.country,
            label: _req('country'),
            value: _selectedCountry,
            items: CountryConstants.pickerNames,
            labelOf: CountryConstants.label,
            searchTermsOf: CountryConstants.searchTerms,
            onChanged: (v) => setState(() => _selectedCountry = v)),
        const SizedBox(height: 24),
      ],
    );
  }

  /// Bumped when the date picker sets the DOB, so the DOB field remounts
  /// and shows the picked date (see [_field]).
  int _dobToken = 0;

  Future<void> _pickDob() async {
    FocusScope.of(context).unfocus();
    final first = DateOfBirth.firstAllowed;
    final last = DateOfBirth.lastAllowed;
    var initial = DateOfBirth.parse(_dobCtrl.text) ?? DateTime(last.year - 20);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      initialEntryMode: DatePickerEntryMode.calendar,
      initialDatePickerMode: DatePickerMode.year,
      helpText: context.tr('date_of_birth'),
      fieldHintText: context.tr('pf_dob_hint'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dobCtrl.text = DateOfBirth.format(picked);
      _errors.remove(_F.dob);
      _dobToken++;
    });
  }

  // ── Step 3: A few more details ─────────────────────────────────────────────
  Widget _buildStep3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('pf_few_more_details'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: authTextPrimary(context))),
        const SizedBox(height: 4),
        Text(context.tr('almost_done'),
            style: TextStyle(fontSize: 13, color: authTextSecondary(context))),
        const SizedBox(height: 24),
        _dropdown(
            id: _F.referral,
            label: context.tr('pf_how_did_you_know'),
            value: _selectedReferral,
            items: ReferralSources.values,
            labelOf: ReferralSources.label,
            onChanged: (v) {
              setState(() => _selectedReferral = v);
              if (v != ReferralSources.other) _clearError(_F.referralOther);
            }),
        if (_selectedReferral == ReferralSources.other) ...[
          const SizedBox(height: 12),
          _field(
              id: _F.referralOther,
              label: _req('please_specify'),
              hint: context.tr('pf_specify_hint'),
              controller: _referralOtherCtrl),
        ],
        const SizedBox(height: 16),
        _field(
            id: _F.referrerName,
            label: context.tr('pf_referred_by_name'),
            hint: context.tr('optional'),
            controller: _referrerNameCtrl,
            textCapitalization: TextCapitalization.words),
        const SizedBox(height: 16),
        _dropdown(
            id: _F.referrerRelation,
            label: context.tr('referred_relation'),
            value: _selectedRelation,
            items: RelationConstants.values,
            labelOf: RelationConstants.label,
            searchTermsOf: RelationConstants.searchTerms,
            onChanged: (v) => setState(() => _selectedRelation = v)),
        const SizedBox(height: 16),
        _field(
            id: _F.referrerMobile,
            label: context.tr('pf_referrer_mobile'),
            hint: context.tr('optional'),
            controller: _referrerMobileCtrl,
            keyboardType: TextInputType.phone),
        const SizedBox(height: 16),
        _field(
            id: _F.comments,
            label: context.tr('pf_message_gurudev'),
            hint: context.tr('optional'),
            controller: _commentsCtrl,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences),
        const SizedBox(height: 24),
      ],
    );
  }

  // ── Shared field widget ───────────────────────────────────────────────────
  //
  // Renders `AppFormField`. The `TextEditingController`s stay the single
  // source of truth `_stepErrors()`/`_submit()` read from:
  // `AppFormField.initialValue` seeds the field from the controller and
  // `onChanged` writes every keystroke back into it.
  //
  // Validation errors are shown on the field itself. The field's
  // `validator` reads this screen's `_errors` map and runs on every build
  // (`AutovalidateMode.always`), so an error appears under the field as
  // soon as Continue/Save finds it and disappears as soon as the user edits
  // that field (`_clearError`).
  //
  // `initialValue` is only read when a field first mounts, so the field's
  // `Key` includes `_profileLoadToken` (bumped once edit-mode data loads)
  // and an optional [remountToken] (the DOB date picker), which forces a
  // fresh mount that picks up the new controller text.
  Widget _field({
    required String id,
    required String label,
    required String hint,
    required TextEditingController controller,
    TextInputType keyboardType = TextInputType.text,
    TextCapitalization textCapitalization = TextCapitalization.none,
    int maxLines = 1,
    List<TextInputFormatter>? inputFormatters,
    Widget? suffixIcon,
    String? prefixText,
    int remountToken = 0,
  }) {
    return AppFormField(
      key: ValueKey('profile_field_${id}_${_profileLoadToken}_$remountToken'),
      name: id,
      label: label,
      initialValue: controller.text,
      hintText: hint,
      prefixText: prefixText,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      maxLines: maxLines,
      inputFormatters: inputFormatters,
      suffixIcon: suffixIcon,
      autovalidateMode: AutovalidateMode.always,
      validator: (_) => _errors[id],
      onChanged: (value) {
        controller.text = value ?? '';
        _clearError(id);
      },
    );
  }

  // ── Shared dropdown widget ────────────────────────────────────────────────
  //
  // Renders `AppDropdownField<String>`. Values are the canonical English
  // values saved to the backend; [labelOf] shows them in the app language.
  // Passing [searchTermsOf] makes the dropdown searchable: the open menu
  // has a search box and lists only options matching the typed text (in
  // English or Telugu). Errors are shown on the field the same way
  // `_field()` shows them.
  Widget _dropdown({
    required String id,
    required String label,
    required String? value,
    required List<String> items,
    required String Function(String) labelOf,
    required ValueChanged<String?> onChanged,
    List<String> Function(String)? searchTermsOf,
  }) {
    return AppDropdownField<String>(
      key: ValueKey('profile_dropdown_${id}_$_profileLoadToken'),
      name: id,
      label: label,
      items: items,
      initialValue: value,
      hintText: context.tr('pf_select'),
      itemLabelBuilder: labelOf,
      searchTermsBuilder: searchTermsOf,
      searchHintText: context.tr('pf_search'),
      noResultsText: context.tr('pf_no_matches'),
      autovalidateMode: AutovalidateMode.always,
      validator: (_) => _errors[id],
      onChanged: (v) {
        onChanged(v);
        _clearError(id);
      },
    );
  }
}
