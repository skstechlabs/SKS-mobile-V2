import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/onesignal_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/form/app_form_field.dart';
import '../../core/widgets/form/app_otp_field.dart';
import '../../core/services/otp_sms_retriever.dart';
import '../../core/widgets/press_scale.dart';
import '../chat/services/chat_service.dart';
import '../onboarding/onboarding_screen.dart';
import 'auth_service.dart';
import 'auth_state.dart';
import 'auth_theme_helpers.dart';
import 'user_model.dart';

/// Login screen — OTP (phone) + Google Sign-In on the same page.
/// Session is permanent (no expiry) — only invalidated on explicit logout.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  late AnimationController _slideController;
  late AnimationController _fadeController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _fadeAnimation;

  final AuthService _authService = AuthService();
  final AuthState _authState = AuthState();
  final ApiService _apiService = ApiService();
  final OneSignalService _oneSignal = OneSignalService();

  // Phone number input
  final TextEditingController _phoneController = TextEditingController();
  final FocusNode _phoneFocus = FocusNode();

  // OTP input (4 digits)
  final TextEditingController _otpController = TextEditingController();
  final FocusNode _otpFocus = FocusNode();

  // Task 26.8 (Form_Component migration): `AppOtpField` wraps `Pinput`,
  // which has no external-`TextEditingController` hookup of its own (see
  // `app_otp_field.dart`). `_otpController` is kept as the unchanged value
  // `_verifyOtp()` already reads from — `AppOtpField.onChanged`/`onCompleted`
  // write every digit straight back into it — but clearing it
  // programmatically (e.g. on resend) no longer clears the rendered pin
  // boxes on its own, since they are no longer bound to it. Bumping this
  // token and folding it into `AppOtpField`'s `Key` forces a fresh mount
  // (and therefore a visually empty field) everywhere `_otpController.clear()`
  // is already called below.
  int _otpResetToken = 0;

  // Android SMS autofill (direct feature request) — a fresh retriever is
  // created every time a new OTP is sent/resent (alongside
  // `_otpResetToken`, which also remounts the `AppOtpField` at the same
  // moments via its `Key`), so listening restarts cleanly for each new
  // code rather than reusing one that may have already fired, been
  // dismissed, or been disposed by a previous `AppOtpField` instance. See
  // `otp_sms_retriever.dart` for why this is Android-only.
  OtpSmsRetriever? _smsRetriever;

  bool _isLoading = false;
  bool _loginInProgress = false;

  // OTP flow state
  _OtpStep _otpStep = _OtpStep.idle;
  String _otpSentToMobile = '';

  // Resend countdown
  int _resendCooldown = 0;
  Timer? _resendTimer;
  bool _isResending = false;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 700),
      vsync: this,
    );
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
        CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic));
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _fadeController, curve: Curves.easeIn));
    _slideController.forward();
    _fadeController.forward();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _slideController.dispose();
    _fadeController.dispose();
    _phoneController.dispose();
    _phoneFocus.dispose();
    _otpController.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  // ── Resend countdown timer ─────────────────────────────────────────────────
  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendCooldown = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _resendCooldown--);
      if (_resendCooldown <= 0) timer.cancel();
    });
  }

  // ── OTP Flow: Send OTP ─────────────────────────────────────────────────────
  Future<void> _sendOtp() async {
    final raw = _phoneController.text.trim();
    if (raw.isEmpty) {
      _showSnackBar('Please enter your mobile number');
      return;
    }

    // Normalize to E.164 — prefix +91 for Indian numbers by default
    String mobile = raw.replaceAll(RegExp(r'\s+'), '');
    if (!mobile.startsWith('+')) mobile = '+91$mobile';

    if (!RegExp(r'^\+\d{7,15}$').hasMatch(mobile)) {
      _showSnackBar('Enter a valid 10-digit mobile number');
      return;
    }

    setState(() => _isLoading = true);

    final result = await _apiService.sendOtp(mobile);

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result['success'] == true) {
      setState(() {
        _otpSentToMobile = mobile;
        _otpStep = _OtpStep.otpSent;
        _otpController.clear();
        _otpResetToken++;
        _smsRetriever = OtpSmsRetriever();
      });
      _startResendTimer();
      _showSnackBar('OTP sent to $mobile');
      // Auto-focus OTP field
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) _otpFocus.requestFocus();
      });
    } else {
      final errCode = result['error_code'] as String? ?? '';
      if (errCode == 'OTP_RATE_LIMIT') {
        // OTP was already sent — show OTP input so they can still enter it
        setState(() {
          _otpSentToMobile = mobile;
          _otpStep = _OtpStep.otpSent;
          _otpController.clear();
          _otpResetToken++;
          _smsRetriever = OtpSmsRetriever();
        });
        _startResendTimer();
        _showSnackBar('OTP already sent. Please check your SMS.');
      } else {
        _showSnackBar(result['message'] as String? ??
            'Failed to send OTP. Please try again.');
      }
    }
  }

  // ── OTP Flow: Verify OTP entered by user ───────────────────────────────────
  Future<void> _verifyOtp() async {
    final otp = _otpController.text.trim();
    if (otp.length < 4) {
      _showSnackBar('Please enter the OTP sent to your mobile');
      return;
    }

    if (_loginInProgress || !mounted) return;
    _loginInProgress = true;
    setState(() => _isLoading = true);

    // Step 1: verify the OTP code with MSG91 via backend
    final verifyResult = await _apiService.verifyOtpCode(
      mobile: _otpSentToMobile,
      otp: otp,
    );

    if (!mounted) {
      _loginInProgress = false;
      return;
    }

    if (verifyResult['success'] != true) {
      _resetLoading();
      _showSnackBar(verifyResult['message'] as String? ??
          'Invalid OTP. Please try again.');
      return;
    }

    // Step 2: OTP verified — login with mobile directly (no access_token needed)
    // The verify-code endpoint already confirmed the OTP is correct.
    await _completePhoneLogin(_otpSentToMobile);
  }

  // ── OTP Flow: Complete login after OTP verified ────────────────────────────
  Future<void> _completePhoneLogin(String mobile) async {
    final loginResult = await _apiService.loginWithPhoneMobile(
      mobile: mobile,
      devicePlatform: defaultTargetPlatform.name.toLowerCase(),
    );
    _loginInProgress = false;
    if (!mounted) return;
    await _handleLoginResult(loginResult, authProvider: 'phone');
  }

  // ── OTP Flow: Resend OTP ───────────────────────────────────────────────────
  Future<void> _resendOtp() async {
    if (_isResending || _resendCooldown > 0) return;
    setState(() => _isResending = true);

    final result = await _apiService.resendOtp(_otpSentToMobile);

    if (!mounted) return;
    setState(() => _isResending = false);

    if (result['success'] == true) {
      setState(() {
        _otpController.clear();
        _otpResetToken++;
        _smsRetriever = OtpSmsRetriever();
      });
      _startResendTimer();
      _showSnackBar('OTP resent to $_otpSentToMobile');
    } else {
      _showSnackBar(result['message'] as String? ??
          'Failed to resend OTP. Please try again.');
    }
  }

  // ── Google Sign-In ─────────────────────────────────────────────────────────
  Future<void> _signInWithGoogle() async {
    if (_loginInProgress || !mounted) return;
    _loginInProgress = true;
    setState(() => _isLoading = true);

    try {
      final result = await _authService.signInWithGoogle();
      _loginInProgress = false;
      if (!mounted) return;

      if (result['success'] != true) {
        setState(() => _isLoading = false);
        if (result['pending'] == true) return;
        final msg = result['message'] as String? ?? 'Google sign-in failed.';
        if (!msg.contains('cancelled')) _showSnackBar(msg);
        return;
      }

      final freshIdToken = result['idToken'] as String?;
      final mobile = (result['mobile'] as String?)?.isNotEmpty == true
          ? result['mobile'] as String
          : (result['email'] as String? ?? '');

      Map<String, dynamic>? loginResult;
      for (int attempt = 1; attempt <= 3; attempt++) {
        loginResult = await _apiService.loginWithGoogle(
          mobile: mobile,
          email: result['email'] as String?,
          name: result['name'] as String?,
          photo: result['photo'] as String?,
          idToken: attempt == 1 ? freshIdToken : null,
        );
        if (loginResult['success'] == true) break;
        final errCode = loginResult['error_code'] as String? ?? '';
        if (errCode == 'TOKEN_EXPIRED' ||
            errCode == 'TOKEN_INVALID' ||
            errCode == 'NETWORK_ERROR' ||
            errCode == 'DNS_RESOLUTION_FAILED') break;
        if (attempt < 3)
          await Future.delayed(Duration(milliseconds: 600 * attempt));
      }

      if (!mounted) return;
      await _handleLoginResult(loginResult!, authProvider: 'google');
    } catch (e) {
      _loginInProgress = false;
      debugPrint('Google sign-in error: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        _showSnackBar('Google sign-in failed. Please try again.');
      }
    }
  }

  // ── Handle backend login response ──────────────────────────────────────────
  Future<void> _handleLoginResult(
    Map<String, dynamic> loginResult, {
    required String authProvider,
  }) async {
    if (!mounted) return;

    if (loginResult['success'] != true) {
      setState(() => _isLoading = false);
      _showSnackBar(loginResult['message'] as String? ??
          'Login failed. Please try again.');
      return;
    }

    final user =
        UserModel.fromJson(loginResult['user'] as Map<String, dynamic>);
    await _authState.setUser(user);

    // ── Step 1: Call OneSignal.login(uid) on the SDK (device-side link) ──────
    // This links the device subscription to the SKS UID as external_id in
    // OneSignal. Must be called for BOTH Google and OTP users.
    try {
      await _oneSignal.setExternalUserId(user.uid);
      await _oneSignal.setTags({
        'auth_provider': authProvider,
        if (user.email.isNotEmpty) 'email': user.email,
        if (user.mobile.isNotEmpty) 'mobile': user.mobile,
      });
    } catch (e) {
      debugPrint('❌ OneSignal.login error: $e');
    }

    // ── Step 2: Register device with backend (server-side link) ──────────────
    // Sends the OneSignal subscription ID to the OTP service backend which:
    //   a) Saves it to the users table (onesignal_id column)
    //   b) Calls OneSignal API to link subscription → external_id server-side
    // This is critical for OTP users whose subscription may not yet have
    // an external_id set (if OneSignal.login() was called before push
    // permission was granted, the token may not be live yet).
    // Fire-and-forget — never block navigation on this.
    _oneSignal.registerDeviceWithBackend(user.uid, _apiService).catchError((e) {
      debugPrint('⚠️ registerDeviceWithBackend failed (non-fatal): $e');
    });

    // CometChat — mirrors the OneSignal registration above. A CometChat
    // login failure must never block navigation to home (Requirement 2).
    try {
      await ChatService().login(user.uid);
      debugPrint('✅ ChatService.login(${user.uid}) called');
    } catch (e) {
      debugPrint('❌ CometChat login failed (non-fatal): $e');
    }

    if (!mounted) return;

    final isNewUser = loginResult['is_new_user'] == true;
    if (isNewUser || !user.isProfileComplete) {
      final isLanguageSelected = await LocalizationService.isLanguageSelected();
      if (!mounted) return;
      context.go(isLanguageSelected ? '/profile-setup' : '/language-selection');
    } else {
      if (!mounted) return;
      final done = await hasCompletedOnboarding();
      if (!mounted) return;
      context.go(done ? '/' : '/onboarding');
    }
  }

  void _resetLoading() {
    _loginInProgress = false;
    if (mounted) setState(() => _isLoading = false);
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    // Takes the themed `snackBarTheme` plate rather than painting its own
    // saffron one, and carries its severity in a leading icon.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline,
                size: 20, color: DesignTokens.of(context).colors.primary),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: BoxDecoration(
          gradient: authBackgroundGradient(context),
        ),
        child: SafeArea(
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: SlideTransition(
              position: _slideAnimation,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: Column(
                          children: [
                            const SizedBox(height: 48),

                            // ── Logo ─────────────────────────────────────────
                            Container(
                              width: 100,
                              height: 100,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [AppTheme.glowShadow],
                              ),
                              child: ClipOval(
                                child: Image.asset(
                                  'assets/images/Guruji_logo.JPG',
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    color: colors.surfaceElevated,
                                    child: Icon(Icons.person,
                                        size: 50, color: colors.primary),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 24),

                            Text(
                              context.tr('welcome'),
                              style: Theme.of(context)
                                  .textTheme
                                  .displayMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.accentText,
                                  ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              context.tr('login_subtitle'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: authTextSecondary(context)),
                              textAlign: TextAlign.center,
                            ),

                            const SizedBox(height: 36),

                            // ── OTP Section ───────────────────────────────────
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 300),
                              child: _otpStep == _OtpStep.idle
                                  ? _buildPhoneInputStep()
                                  : _buildOtpInputStep(),
                            ),

                            // ── Divider + Google Sign-In ──────────────────────
                            // Gated on `_otpStep` so exactly one auth method
                            // is active/visible at a time: while an OTP is
                            // being entered, the alternate Google method is
                            // removed from the tree entirely (not merely
                            // hidden), and it reappears once the user
                            // returns to the phone step.
                            AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOut,
                              alignment: Alignment.topCenter,
                              child: _otpStep == _OtpStep.idle
                                  ? Column(
                                      children: [
                                        const SizedBox(height: 20),
                                        Row(
                                          children: [
                                            const Expanded(child: Divider()),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12),
                                              child: Text(
                                                'or',
                                                style: TextStyle(
                                                    color: authTextSecondary(
                                                        context)),
                                              ),
                                            ),
                                            const Expanded(child: Divider()),
                                          ],
                                        ),
                                        const SizedBox(height: 20),
                                        _buildGoogleButton(),
                                      ],
                                    )
                                  : const SizedBox.shrink(),
                            ),

                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),

                    // ── Skip ──────────────────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: TextButton(
                        onPressed: _isLoading
                            ? null
                            : () => context.go('/notification-permission'),
                        child: Text(
                          context.tr('skip_for_now'),
                          style: TextStyle(
                              color: authTextSecondary(context), fontSize: 15),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Step 1: Phone number input ─────────────────────────────────────────────
  Widget _buildPhoneInputStep() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Column(
      key: const ValueKey('phone_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sign in with Mobile OTP',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: authTextPrimary(context),
          ),
        ),
        const SizedBox(height: 10),

        // Phone input — migrated onto the shared `AppFormField` (Form_
        // Component family), replacing the previous hand-built two-
        // `Container` ('+91' prefix + raw `TextFormField`) layout.
        // `initialValue` re-seeds the field from `_phoneController` since
        // `AppFormField` has no `controller` param and only seeds its
        // displayed text from `initialValue` once, at State creation —
        // needed so a previously-typed number survives a phone -> OTP ->
        // back-to-phone round trip (the phone step is fully disposed/
        // recreated via its `ValueKey`). `inputFormatters`/`onSubmitted`
        // carry over today's digit-only/10-digit-max/Done-submits-OTP
        // behavior verbatim.
        AppFormField(
          name: 'mobile',
          label: 'Mobile Number',
          prefixText: '+91  ',
          hintText: '9876543210',
          initialValue: _phoneController.text,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          focusNode: _phoneFocus,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          onChanged: (v) => _phoneController.text = v ?? '',
          onSubmitted: (_) {
            if (!_isLoading) _sendOtp();
          },
        ),

        const SizedBox(height: 12),

        // Send OTP button — `PressScale` adds press feedback via a
        // `Listener` that never consumes the gesture, so `onPressed` below
        // (this screen's auth critical-path action) still fires at exactly
        // the same time it always did; the animation plays concurrently
        // rather than delaying it (Requirement 8.1, 8.4).
        PressScale(
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _sendOtp,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accentFill,
                foregroundColor: colors.onAccent,
                disabledBackgroundColor:
                    colors.accentFill.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _isLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: colors.onAccent, strokeWidth: 2.5),
                    )
                  : Text(
                      'Send OTP',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.onAccent),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Step 2: OTP input ──────────────────────────────────────────────────────
  Widget _buildOtpInputStep() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Column(
      key: const ValueKey('otp_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header with back button
        Row(
          children: [
            Semantics(
              label: 'Go back',
              button: true,
              enabled: !_isLoading,
              child: GestureDetector(
                onTap: _isLoading
                    ? null
                    : () {
                        _resendTimer?.cancel();
                        setState(() {
                          _otpStep = _OtpStep.idle;
                          _otpController.clear();
                          _otpResetToken++;
                          _resendCooldown = 0;
                        });
                      },
                child: Icon(Icons.arrow_back_ios,
                    size: 18, color: colors.onSurface),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter OTP',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: authTextPrimary(context),
                    ),
                  ),
                  Text(
                    'Sent to $_otpSentToMobile',
                    style:
                        TextStyle(fontSize: 12, color: authTextSecondary(context)),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        // OTP field (numeric, 4 digits) — Task 26.8 (Form_Component
        // migration): `AppOtpField` wraps `pinput` (Requirement 11.7) and
        // has no `controller` parameter of its own, so `_otpController` is
        // kept, unchanged, as the value `_verifyOtp()` already reads —
        // `onChanged`/`onCompleted` just mirror every digit into it (see
        // `_otpResetToken`'s field-level doc comment for why clearing it
        // elsewhere also bumps that token). `_verifyOtp()` itself, and the
        // explicit "Verify OTP" button below, are both unchanged — this
        // field intentionally does not auto-trigger verification from
        // `onCompleted`, so verification still only happens exactly when it
        // did before (an explicit tap, since `Pinput`'s `onCompleted` has no
        // equivalent to the old field's keyboard-"done" `onFieldSubmitted`
        // hook, which `AppOtpField` does not expose).
        AppOtpField(
          key: ValueKey('otp_field_$_otpResetToken'),
          name: 'otp',
          label: 'OTP Code',
          length: 4,
          focusNode: _otpFocus,
          smsRetriever: _smsRetriever,
          onChanged: (value) => _otpController.text = value ?? '',
          onCompleted: (value) => _otpController.text = value,
        ),

        const SizedBox(height: 14),

        // Verify OTP button — same `PressScale` press-feedback pattern as
        // the Send OTP button above (Requirement 8.1, 8.4).
        PressScale(
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _verifyOtp,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accentFill,
                foregroundColor: colors.onAccent,
                disabledBackgroundColor:
                    colors.accentFill.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _isLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: colors.onAccent, strokeWidth: 2.5),
                    )
                  : Text(
                      'Verify OTP',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.onAccent),
                    ),
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Resend row — button disabled while timer is running.
        // A Wrap rather than a Row (Requirement 7.5): both labels keep their
        // natural width, so the line is unchanged while they fit, and the
        // resend action drops onto a second line instead of overflowing once
        // the OS font size makes them too wide together.
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              "Didn't receive OTP? ",
              style: TextStyle(fontSize: 13, color: authTextSecondary(context)),
            ),
            Semantics(
              label: 'Resend OTP',
              button: true,
              enabled: !(_resendCooldown > 0 || _isResending || _isLoading),
              child: GestureDetector(
                onTap: (_resendCooldown > 0 || _isResending || _isLoading)
                    ? null
                    : _resendOtp,
                child: Text(
                  _isResending
                      ? 'Resending...'
                      : _resendCooldown > 0
                          ? 'Resend in ${_resendCooldown}s'
                          : 'Resend OTP',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: (_resendCooldown > 0 || _isResending || _isLoading)
                        ? authTextSecondary(context)
                        : colors.accentText,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── Google button ──────────────────────────────────────────────────────────
  Widget _buildGoogleButton() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: _isLoading ? null : _signInWithGoogle,
        style: OutlinedButton.styleFrom(
          foregroundColor: authTextPrimary(context),
          disabledForegroundColor: authTextSecondary(context),
          side: BorderSide(
            color: _isLoading
                ? authDivider(context).withValues(alpha: 0.5)
                : authDivider(context),
          ),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_isLoading)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            else
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: authDivider(context)),
                ),
                child: const Center(
                  child: Text('G',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          // token-exempt: Google brand mark on the sign-in button
                          color: Colors.red)),
                ),
              ),
            const SizedBox(width: 10),
            // Task 30.1 (Requirement 12.1): wrapped in Flexible so the
            // label gives up width instead of overflowing the button's Row
            // at narrow phone widths (360–390lp). The `maxLines: 1` +
            // ellipsis that used to sit here is gone: a button label must
            // not be clipped at any OS font size, so it now wraps onto a
            // second line and the button's 52lp theme minimum grows with it.
            Flexible(
              child: Text(
                'Continue with Google',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _isLoading
                      ? authTextSecondary(context)
                      : authTextPrimary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _OtpStep { idle, otpSent }
