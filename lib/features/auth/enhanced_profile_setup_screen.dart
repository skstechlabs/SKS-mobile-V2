import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/form/app_dropdown_field.dart';
import '../../core/widgets/form/app_form_field.dart';
import '../../core/widgets/press_scale.dart';
import 'auth_state.dart';
import 'auth_theme_helpers.dart';

const List<String> _countries = ['India', 'Others'];
const List<String> _languages = [
  'English',
  'తెలుగు (Telugu)'
];
const List<String> _referralSources = [
  'Friends-Family',
  'SKS YouTube Videos',
  'Facebook',
  'Instagram',
  'Gurudev Interview in PMC',
  'Gurudev Interview in Other Channels',
  'Other',
];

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

  // Step 2 controllers
  final _ageCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _professionCtrl = TextEditingController();
  String? _selectedLanguage;
  String? _selectedCountry;
  final _countryOtherCtrl = TextEditingController();

  // Step 3 controllers
  String? _selectedReferral;
  final _referralOtherCtrl = TextEditingController();
  final _referrerNameCtrl = TextEditingController();
  final _referrerMobileCtrl = TextEditingController();
  final _fullAddressCtrl = TextEditingController();
  final _commentsCtrl = TextEditingController();

  bool _isLoading = false;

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
    _selectedLanguage = 'English';
    _selectedCountry = 'India';
    final user = _authState.user;
    if (user != null) {
      _isGoogleUser = user.authProvider == 'google';
      final hasMobile = user.mobile.isNotEmpty &&
          RegExp(r'^\+?[0-9]{7,15}$').hasMatch(user.mobile);
      _mobileEditable = _isGoogleUser && !hasMobile;
      if (!_mobileEditable) _mobileCtrl.text = user.mobile;
      if (user.name.isNotEmpty) _nameCtrl.text = user.name;
    }
    if (widget.isEditMode) _loadProfile();
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _mobileCtrl,
      _ageCtrl,
      _cityCtrl,
      _professionCtrl,
      _countryOtherCtrl,
      _referralOtherCtrl,
      _referrerNameCtrl,
      _referrerMobileCtrl,
      _fullAddressCtrl,
      _commentsCtrl,
    ]) c.dispose();
    super.dispose();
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
          _selectedLanguage = d['preferred_language'] as String? ?? 'English';
          _selectedCountry = d['country'] as String? ?? 'India';
          _fullAddressCtrl.text = d['full_address'] as String? ?? '';
          _commentsCtrl.text = d['comments'] as String? ?? '';
          _selectedReferral = d['how_did_you_know'] as String?;
          _referrerNameCtrl.text = d['referrer_name'] as String? ?? '';
          _referrerMobileCtrl.text = d['referrer_mobile'] as String? ?? '';

          // Age — use direct age field first, fall back to calculating from DOB
          final ageVal = d['age'];
          if (ageVal != null && ageVal != 0) {
            _ageCtrl.text = ageVal.toString();
          } else if (d['date_of_birth'] != null) {
            try {
              final dob = DateTime.parse(d['date_of_birth'] as String);
              _ageCtrl.text = (DateTime.now().year - dob.year).toString();
            } catch (_) {}
          }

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
    if (_step > 0) setState(() => _step--);
  }

  bool _validateStep() {
    if (_step == 0) {
      if (_nameCtrl.text.trim().length < 2) {
        _snack('Please enter your full name');
        return false;
      }
      if (_selectedGender == null) {
        _snack('Please select your gender');
        return false;
      }
    }
    if (_step == 1) {
      if (_ageCtrl.text.trim().isEmpty) {
        _snack('Please enter your age');
        return false;
      }
      if (_cityCtrl.text.trim().isEmpty) {
        _snack('Please enter your city');
        return false;
      }
    }
    return true;
  }

  Future<void> _pickImage() async {
    final status = await Permission.photos.request();
    if (!status.isGranted) {
      _snack('Gallery permission required');
      return;
    }
    final img = await _imagePicker.pickImage(
        source: ImageSource.gallery, maxWidth: 800, imageQuality: 85);
    if (img != null) setState(() => _profileImage = File(img.path));
  }

  Future<void> _submit() async {
    if (!_validateStep()) return;
    setState(() => _isLoading = true);
    try {
      final country = _selectedCountry == 'Others'
          ? _countryOtherCtrl.text.trim()
          : _selectedCountry!;
      final result = widget.isEditMode
          ? await _apiService.updateProfile({
              'name': _nameCtrl.text.trim(),
              'gender': _selectedGender,
              'age': int.tryParse(_ageCtrl.text.trim()) ?? 0,
              'city': _cityCtrl.text.trim(),
              'profession': _professionCtrl.text.trim(),
              'preferred_language': _selectedLanguage,
              'country': country,
              'how_did_you_know': _selectedReferral ?? '',
              'referrer_name': _referrerNameCtrl.text.trim().isNotEmpty
                  ? _referrerNameCtrl.text.trim()
                  : null,
              'full_address': _fullAddressCtrl.text.trim().isNotEmpty
                  ? _fullAddressCtrl.text.trim()
                  : null,
              'comments': _commentsCtrl.text.trim().isNotEmpty
                  ? _commentsCtrl.text.trim()
                  : null,
            })
          : await _apiService.completeProfile(
              name: _nameCtrl.text.trim(),
              gender: _selectedGender ?? 'Other',
              age: int.tryParse(_ageCtrl.text.trim()) ?? 0,
              city: _cityCtrl.text.trim(),
              profession: _professionCtrl.text.trim().isNotEmpty
                  ? _professionCtrl.text.trim()
                  : 'Sadhak',
              preferredLanguage: _selectedLanguage ?? 'English',
              country: country,
              howDidYouKnow: _selectedReferral ?? 'Friends-Family',
              fullAddress: _fullAddressCtrl.text.trim().isNotEmpty
                  ? _fullAddressCtrl.text.trim()
                  : null,
              mobile: _mobileEditable && _mobileCtrl.text.trim().isNotEmpty
                  ? _mobileCtrl.text.trim()
                  : null,
            );
      setState(() => _isLoading = false);
      if (result['success'] == true && mounted) {
        if (result['user'] != null) {
          final u = _authState.user!.copyWith(
            name: (result['user'] as Map)['name'] as String?,
            isProfileComplete: true,
          );
          await _authState.updateProfile(u);
        }
        if (widget.isEditMode) {
          context.pop();
          _snack('Profile updated successfully');
        } else {
          context.go('/notification-permission');
        }
      } else {
        _snack(result['message'] ?? 'Failed to save profile');
      }
    } catch (e) {
      setState(() => _isLoading = false);
      _snack('Something went wrong. Please try again.');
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
          tooltip: 'Back',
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
        context.tr('step_location_profession'),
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

  // ── Step 1: Name, Gender, Photo ────────────────────────────────────────────
  Widget _buildStep1() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('tell_us_about_yourself'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: authTextPrimary(context))),
        const SizedBox(height: 4),
        Text('Your basic identity in the spiritual journey',
            style: TextStyle(fontSize: 13, color: authTextSecondary(context))),
        const SizedBox(height: 24),

        // Photo picker
        Center(
          child: Semantics(
            label: 'Add profile photo',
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
            label: 'Full Name *',
            hint: 'e.g. Ravi Kumar',
            controller: _nameCtrl,
            icon: Icons.person_outline_rounded),
        const SizedBox(height: 16),

        if (_mobileEditable) ...[
          _field(
              label: 'Mobile Number *',
              hint: 'Enter 10-digit mobile',
              controller: _mobileCtrl,
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone),
          const SizedBox(height: 16),
        ],

        // Gender
        Text('Gender *',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: authTextPrimary(context))),
        const SizedBox(height: 8),
        Row(
          children: ['Male', 'Female', 'Other'].map((g) {
            final sel = _selectedGender == g;
            return Expanded(
              child: Semantics(
                label: g,
                button: true,
                selected: sel,
                child: GestureDetector(
                  onTap: () => setState(() => _selectedGender = g),
                  child: Container(
                    margin: EdgeInsets.only(right: g != 'Other' ? 8 : 0),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: sel ? colors.accentFill : authSurface(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: sel ? colors.accentFill : colors.outline),
                    ),
                    child: Text(g,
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
        const SizedBox(height: 24),
      ],
    );
  }

  // ── Step 2: Age, City, Profession, Language, Country ──────────────────────
  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('step_location_profession'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: authTextPrimary(context))),
        const SizedBox(height: 4),
        Text(context.tr('location_profession_subtitle'),
            style: TextStyle(fontSize: 13, color: authTextSecondary(context))),
        const SizedBox(height: 24),
        _field(
            label: 'Age *',
            hint: 'e.g. 28',
            controller: _ageCtrl,
            icon: Icons.cake_outlined,
            keyboardType: TextInputType.number),
        const SizedBox(height: 16),
        _field(
            label: 'City *',
            hint: 'e.g. Hyderabad',
            controller: _cityCtrl,
            icon: Icons.location_city_outlined),
        const SizedBox(height: 16),
        _field(
            label: 'Profession',
            hint: 'e.g. Software Engineer',
            controller: _professionCtrl,
            icon: Icons.work_outline_rounded),
        const SizedBox(height: 16),
        _dropdown(
            label: 'Preferred Language *',
            value: _selectedLanguage,
            items: _languages,
            icon: Icons.language_outlined,
            onChanged: (v) => setState(() => _selectedLanguage = v)),
        const SizedBox(height: 16),
        _dropdown(
            label: 'Country *',
            value: _selectedCountry,
            items: _countries,
            icon: Icons.public_outlined,
            onChanged: (v) => setState(() => _selectedCountry = v)),
        if (_selectedCountry == 'Others') ...[
          const SizedBox(height: 12),
          _field(
              label: 'Specify Country',
              hint: 'Your country',
              controller: _countryOtherCtrl,
              icon: Icons.public_outlined),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  // ── Step 3: Referral, Address, Comments ───────────────────────────────────
  Widget _buildStep3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('A Few More Details',
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: authTextPrimary(context))),
        const SizedBox(height: 4),
        Text(context.tr('almost_done'),
            style: TextStyle(fontSize: 13, color: authTextSecondary(context))),
        const SizedBox(height: 24),
        _dropdown(
            label: 'How did you know about us?',
            value: _selectedReferral,
            items: _referralSources,
            icon: Icons.info_outline_rounded,
            onChanged: (v) => setState(() => _selectedReferral = v)),
        if (_selectedReferral == 'Other') ...[
          const SizedBox(height: 12),
          _field(
              label: 'Please specify',
              hint: 'How did you know?',
              controller: _referralOtherCtrl,
              icon: Icons.edit_outlined),
        ],
        const SizedBox(height: 16),
        _field(
            label: 'Referred by (Name)',
            hint: 'Optional',
            controller: _referrerNameCtrl,
            icon: Icons.person_add_outlined),
        const SizedBox(height: 16),
        _field(
            label: 'Referrer\'s Mobile',
            hint: 'Optional',
            controller: _referrerMobileCtrl,
            icon: Icons.phone_outlined,
            keyboardType: TextInputType.phone),
        const SizedBox(height: 16),
        _field(
            label: 'Full Address',
            hint: 'Optional',
            controller: _fullAddressCtrl,
            icon: Icons.home_outlined,
            maxLines: 2),
        const SizedBox(height: 16),
        _field(
            label: 'Any message for Gurudev',
            hint: 'Optional',
            controller: _commentsCtrl,
            icon: Icons.message_outlined,
            maxLines: 3),
        const SizedBox(height: 24),
      ],
    );
  }

  // ── Shared field widget ───────────────────────────────────────────────────
  //
  // Task 26.8 (Form_Component migration): renders `AppFormField` instead of
  // a raw `TextFormField`, keeping this helper's call-site signature
  // unchanged across all of its call sites in `_buildStep1`/`_buildStep2`/
  // `_buildStep3`.
  //
  // Design decision (controller vs. `FormBuilder`): `AppFormField` has no
  // `controller` parameter — it is a `FormBuilderTextField` registered under
  // `name`, driven by `initialValue`/`onChanged` rather than a
  // `TextEditingController` (see `app_form_field.dart`). Rather than wrap
  // this whole 3-step wizard in one `FormBuilder` and switch `_submit()`/
  // `_validateStep()` over to reading `FormBuilderState.value` (a much larger
  // change, and one that would still need to reconcile with non-Form_Component
  // state like `_selectedGender`/`_profileImage` that never went through a
  // `FormBuilder` field), the existing `TextEditingController`s are kept as
  // the single, unchanged source of truth `_submit()`/`_validateStep()` already
  // read from: `AppFormField.initialValue` seeds the field from the
  // controller's current text, and `onChanged` writes every keystroke straight
  // back into that same controller. `AppFormField`'s own field-level
  // `validator` is intentionally left unset — `_validateStep()`'s existing
  // checks remain the sole validation gate, so no validation *rule* changes
  // (Requirement 11.4/11.11), only the rendered input widget does.
  //
  // `initialValue` (and therefore an `AppFormField`'s displayed text) is only
  // honored once, at the field's first build — it will not pick up a later
  // out-of-band `controller.text` write the way the old controller-bound
  // `TextFormField` did. `_loadProfile()` (edit mode) is the one place that
  // writes to a controller after these fields may already have been built,
  // so `_profileLoadToken` (bumped there) is folded into each field's `Key`,
  // forcing a fresh mount — and therefore a fresh `initialValue` read — the
  // moment profile data finishes loading.
  Widget _field({
    required String label,
    required String hint,
    required TextEditingController controller,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
  }) {
    return AppFormField(
      key: ValueKey('profile_field_${_slug(label)}_$_profileLoadToken'),
      name: _slug(label),
      label: label,
      initialValue: controller.text,
      hintText: hint,
      keyboardType: keyboardType,
      maxLines: maxLines,
      onChanged: (value) => controller.text = value ?? '',
    );
  }

  // ── Shared dropdown widget ────────────────────────────────────────────────
  //
  // Task 26.8: renders `AppDropdownField<String>` instead of a raw
  // `DropdownButtonFormField<String>`, keeping this helper's call-site
  // signature unchanged. Unlike `_field()`, every call site already passes
  // the live selection (`value`) and the exact `setState` callback
  // (`onChanged`) the screen already used, so no controller/state bridging
  // is needed here beyond the same `_profileLoadToken`-keyed remount
  // `_field()` uses, for the same `_loadProfile()`-after-first-build reason.
  Widget _dropdown({
    required String label,
    required String? value,
    required List<String> items,
    required IconData icon,
    required ValueChanged<String?> onChanged,
  }) {
    return AppDropdownField<String>(
      key: ValueKey('profile_dropdown_${_slug(label)}_$_profileLoadToken'),
      name: _slug(label),
      label: label,
      items: items,
      initialValue: value,
      hintText: 'Select...',
      onChanged: onChanged,
    );
  }

  /// Derives a stable `FormBuilder` field `name` from a call site's visible
  /// [label] (e.g. `"Full Name *"` → `"full_name"`). These fields have no
  /// `FormBuilder` ancestor (see `_field()`'s design-decision note), so the
  /// resulting name is never read back out of a `FormBuilderState` — it only
  /// needs to be non-empty and distinct per field, which every call site's
  /// label already is.
  String _slug(String label) => label
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}
