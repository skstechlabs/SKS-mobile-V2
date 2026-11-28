import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/api_service.dart';
import '../../core/services/onesignal_service.dart';
import '../../core/services/localization_service.dart';
import '../chat/services/chat_service.dart';
import '../onboarding/onboarding_screen.dart';
import 'auth_service.dart';
import 'auth_state.dart';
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

  // OTP input (6 digits)
  final TextEditingController _otpController = TextEditingController();
  final FocusNode _otpFocus = FocusNode();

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
    ).animate(CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic));
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _fadeController, curve: Curves.easeIn));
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
        });
        _startResendTimer();
        _showSnackBar('OTP already sent. Please check your SMS.');
      } else {
        _showSnackBar(result['message'] as String? ?? 'Failed to send OTP. Please try again.');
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
      _showSnackBar(verifyResult['message'] as String? ?? 'Invalid OTP. Please try again.');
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
      _otpController.clear();
      _startResendTimer();
      _showSnackBar('OTP resent to $_otpSentToMobile');
    } else {
      _showSnackBar(result['message'] as String? ?? 'Failed to resend OTP. Please try again.');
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
        if (errCode == 'TOKEN_EXPIRED' || errCode == 'TOKEN_INVALID' ||
            errCode == 'NETWORK_ERROR' || errCode == 'DNS_RESOLUTION_FAILED') break;
        if (attempt < 3) await Future.delayed(Duration(milliseconds: 600 * attempt));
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
      _showSnackBar(loginResult['message'] as String? ?? 'Login failed. Please try again.');
      return;
    }

    final user = UserModel.fromJson(loginResult['user'] as Map<String, dynamic>);
    await _authState.setUser(user);

    try {
      await _oneSignal.setExternalUserId(user.uid);
      await _oneSignal.setTags({
        'auth_provider': authProvider,
        if (user.email.isNotEmpty) 'email': user.email,
        if (user.mobile.isNotEmpty) 'mobile': user.mobile,
      });
    } catch (e) {
      debugPrint('❌ OneSignal registration error: $e');
    }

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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppTheme.white, AppTheme.beige.withValues(alpha: 0.2)],
          ),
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
                                    color: AppTheme.beige,
                                    child: const Icon(Icons.person,
                                        size: 50, color: AppTheme.primary),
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
                                    color: AppTheme.primary,
                                  ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              context.tr('login_subtitle'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: AppTheme.textSecondary),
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

                            const SizedBox(height: 20),

                            // ── Divider ───────────────────────────────────────
                            Row(
                              children: [
                                const Expanded(child: Divider()),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  child: Text(
                                    'or',
                                    style: TextStyle(
                                        color: AppTheme.textSecondary),
                                  ),
                                ),
                                const Expanded(child: Divider()),
                              ],
                            ),

                            const SizedBox(height: 20),

                            // ── Google Sign-In ────────────────────────────────
                            _buildGoogleButton(),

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
                          style: const TextStyle(
                              color: AppTheme.textSecondary, fontSize: 15),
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
    return Column(
      key: const ValueKey('phone_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sign in with Mobile OTP',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 10),

        // Phone input with +91 prefix
        Row(
          children: [
            Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border.all(color: AppTheme.softGray),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                ),
                color: AppTheme.beige.withValues(alpha: 0.3),
              ),
              alignment: Alignment.center,
              child: const Text(
                '+91',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            Expanded(
              child: TextFormField(
                controller: _phoneController,
                focusNode: _phoneFocus,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: InputDecoration(
                  hintText: '9876543210',
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 16),
                  border: OutlineInputBorder(
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(12),
                      bottomRight: Radius.circular(12),
                    ),
                    borderSide: BorderSide(color: AppTheme.softGray),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(12),
                      bottomRight: Radius.circular(12),
                    ),
                    borderSide: BorderSide(color: AppTheme.softGray),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(12),
                      bottomRight: Radius.circular(12),
                    ),
                    borderSide:
                        BorderSide(color: AppTheme.primary, width: 1.5),
                  ),
                ),
                onFieldSubmitted: (_) {
                  if (!_isLoading) _sendOtp();
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Send OTP button
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isLoading ? null : _sendOtp,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              disabledBackgroundColor:
                  AppTheme.primary.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2.5),
                  )
                : const Text(
                    'Send OTP',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                  ),
          ),
        ),
      ],
    );
  }

  // ── Step 2: OTP input ──────────────────────────────────────────────────────
  Widget _buildOtpInputStep() {
    return Column(
      key: const ValueKey('otp_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header with back button
        Row(
          children: [
            GestureDetector(
              onTap: _isLoading
                  ? null
                  : () {
                      _resendTimer?.cancel();
                      setState(() {
                        _otpStep = _OtpStep.idle;
                        _otpController.clear();
                        _resendCooldown = 0;
                      });
                    },
              child: const Icon(Icons.arrow_back_ios,
                  size: 18, color: Colors.black87),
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
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  Text(
                    'Sent to $_otpSentToMobile',
                    style: TextStyle(
                        fontSize: 12, color: AppTheme.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        // OTP text field (numeric, 4–6 digits)
        TextFormField(
          controller: _otpController,
          focusNode: _otpFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            letterSpacing: 8,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '------',
            hintStyle: TextStyle(
              fontSize: 24,
              letterSpacing: 8,
              color: AppTheme.softGray,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.softGray),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.softGray),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppTheme.primary, width: 1.5),
            ),
          ),
          onFieldSubmitted: (_) {
            if (!_isLoading) _verifyOtp();
          },
        ),

        const SizedBox(height: 14),

        // Verify OTP button
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isLoading ? null : _verifyOtp,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              disabledBackgroundColor:
                  AppTheme.primary.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2.5),
                  )
                : const Text(
                    'Verify OTP',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                  ),
          ),
        ),

        const SizedBox(height: 14),

        // Resend row — button disabled while timer is running
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              "Didn't receive OTP? ",
              style:
                  TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
            GestureDetector(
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
                      ? AppTheme.textSecondary
                      : AppTheme.primary,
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
      height: 52,
      child: OutlinedButton(
        onPressed: _isLoading ? null : _signInWithGoogle,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.textPrimary,
          disabledForegroundColor: AppTheme.textSecondary,
          side: BorderSide(
            color: _isLoading
                ? AppTheme.softGray.withValues(alpha: 0.5)
                : AppTheme.softGray,
          ),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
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
                  border: Border.all(color: AppTheme.softGray),
                ),
                child: const Center(
                  child: Text('G',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.red)),
                ),
              ),
            const SizedBox(width: 10),
            Text(
              'Continue with Google',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _isLoading
                    ? AppTheme.textSecondary
                    : AppTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _OtpStep { idle, otpSent }
