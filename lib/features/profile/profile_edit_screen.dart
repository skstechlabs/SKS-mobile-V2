import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/auth_guard.dart';
import '../auth/auth_service.dart';
import 'profile_theme_helpers.dart';
import '../../core/widgets/bottom_chrome.dart';
import '../../core/widgets/app_bar_title.dart';

class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _apiService = ApiService();
  bool _isLoading = true;
  bool _isSaving = false;
  String _userEmail = '';
  String _userInitials = '';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    
    try {
      final user = AuthService().currentUser;
      if (user != null) {
        _nameController.text = user.displayName ?? '';
        _phoneController.text = user.phoneNumber ?? '';
        _userEmail = user.email ?? '';
        _emailController.text = _userEmail;
        
        // Generate initials for avatar
        final name = user.displayName ?? '';
        if (name.isNotEmpty) {
          final parts = name.trim().split(' ');
          if (parts.length >= 2) {
            _userInitials = '${parts[0][0]}${parts[1][0]}'.toUpperCase();
          } else {
            _userInitials = parts[0].substring(0, parts[0].length < 2 ? parts[0].length : 2).toUpperCase();
          }
        } else {
          _userInitials = 'U';
        }
      }
    } catch (e) {
      debugPrint('Error loading profile: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      // Only send name, not phone number or email
      final response = await _apiService.updateProfile({
        'name': _nameController.text.trim(),
      });

      if (mounted) {
        if (response['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Icon(Icons.check_circle,
                      color: DesignTokens.of(context).colors.success),
                  const SizedBox(width: 12),
                  Flexible(child: Text(context.tr('profile_updated'))),
                ],
              ),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
          context.pop();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Icon(Icons.error,
                      color: DesignTokens.of(context).colors.error),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(response['message'] ?? context.tr('failed_update_profile')),
                  ),
                ],
              ),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.wifi_off,
                    color: DesignTokens.of(context).colors.error),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(context.tr('network_error_check_connection')),
                ),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return AuthGuard(
      child: Scaffold(
        backgroundColor: profileMutedSurface(context),
        appBar: AppBar(
          elevation: 0,
          backgroundColor: profileBackground(context),
          toolbarHeight: appBarToolbarHeight(context),
          title: AppBarTitleText(
            context.tr('edit_profile'),
            style: TextStyle(
              color: profileTextPrimary(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: profileTextPrimary(context)),
            tooltip: context.tr('back'),
            onPressed: () => context.pop(),
          ),
          actions: [
            if (!_isLoading && !_isSaving)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                // Capped so a large-text Save button wraps its label instead of
                // taking the whole toolbar from the title or being cropped at
                // the screen edge.
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                  ),
                  child: TextButton.icon(
                    onPressed: _saveProfile,
                    icon: const Icon(Icons.check, size: 20),
                    label: Text(
                      context.tr('save'),
                      maxLines: 2,
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      textAlign: TextAlign.center,
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.accentText,
                      backgroundColor: colors.primary.withValues(alpha: 0.1),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: _isLoading
            ? Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
                ),
              )
            : SingleChildScrollView(
                padding:
                    EdgeInsets.only(bottom: bottomContentInset(context)),
                child: Column(
                  children: [
                    // Profile Header Section
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: profileSurface(context),
                        boxShadow: [
                          BoxShadow(
                            color: colors.shadowColor,
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
                      child: Column(
                        children: [
                          // Profile Avatar
                          Container(
                            width: 100,
                            height: 100,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: colors.accentGradientStops,
                              ),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: colors.accentFill
                                      .withValues(alpha: 0.3),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Text(
                                _userInitials,
                                style: TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.bold,
                                  color: colors.onAccent,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _nameController.text.isNotEmpty 
                                ? _nameController.text 
                                : context.tr('full_name'),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: profileTextPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (_userEmail.isNotEmpty)
                            Text(
                              _userEmail,
                              style: TextStyle(
                                fontSize: 14,
                                color: profileTextSecondary(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                    
                    const SizedBox(height: 24),
                    
                    // Form Section
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Personal Information Section
                            _buildSectionHeader(
                              context.tr('personal_information'),
                              Icons.person,
                            ),
                            const SizedBox(height: 16),
                            
                            // Name Field Card
                            _buildFieldCard(
                              child: TextFormField(
                                controller: _nameController,
                                decoration: InputDecoration(
                                  labelText: context.tr('full_name'),
                                  hintText: context.tr('enter_full_name'),
                                  prefixIcon: Icon(
                                    Icons.person_outline,
                                    color: colors.primary,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  errorBorder: InputBorder.none,
                                  focusedErrorBorder: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 16,
                                  ),
                                  floatingLabelStyle: TextStyle(
                                    color: colors.accentText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: TextStyle(
                                  fontSize: 16,
                                  color: colors.onSurface,
                                ),
                                validator: (value) {
                                  if (value == null || value.trim().isEmpty) {
                                    return context.tr('please_enter_name');
                                  }
                                  if (value.trim().length < 2) {
                                    return context.tr('name_min_2_chars');
                                  }
                                  return null;
                                },
                                enabled: !_isSaving,
                              ),
                            ),
                            
                            const SizedBox(height: 24),
                            
                            // Contact Information Section
                            _buildSectionHeader(
                              context.tr('contact_information'),
                              Icons.contact_phone,
                            ),
                            const SizedBox(height: 16),
                            
                            // Phone Field Card (Read-only)
                            _buildFieldCard(
                              isReadOnly: true,
                              child: TextFormField(
                                controller: _phoneController,
                                decoration: InputDecoration(
                                  labelText: context.tr('phone_number'),
                                  prefixIcon: Icon(
                                    Icons.phone_outlined,
                                    color: profileTextSecondary(context).withValues(alpha: 0.7),
                                  ),
                                  suffixIcon: Container(
                                    margin: const EdgeInsets.all(12),
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: profileTextSecondary(context).withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.lock_outline,
                                      size: 16,
                                      color: profileTextSecondary(context),
                                    ),
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 16,
                                  ),
                                ),
                                keyboardType: TextInputType.phone,
                                enabled: false,
                                style: TextStyle(
                                  fontSize: 16,
                                  color: profileTextSecondary(context),
                                ),
                              ),
                            ),
                            
                            // Phone info note
                            Padding(
                              padding: const EdgeInsets.only(left: 16, top: 8),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.info_outline,
                                    size: 14,
                                    color: profileTextSecondary(context).withValues(alpha: 0.7),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      context.tr('mobile_cannot_change'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: profileTextSecondary(context).withValues(alpha: 0.8),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            
                            const SizedBox(height: 16),
                            
                            // Email Field Card (Read-only if email exists)
                            if (_userEmail.isNotEmpty) ...[
                              _buildFieldCard(
                                isReadOnly: true,
                                child: TextFormField(
                                  controller: _emailController,
                                  decoration: InputDecoration(
                                    labelText: context.tr('email_address'),
                                    prefixIcon: Icon(
                                      Icons.email_outlined,
                                      color: profileTextSecondary(context).withValues(alpha: 0.7),
                                    ),
                                    suffixIcon: Container(
                                      margin: const EdgeInsets.all(12),
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: profileTextSecondary(context).withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        Icons.verified,
                                        size: 16,
                                        color: colors.success,
                                      ),
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 16,
                                    ),
                                  ),
                                  keyboardType: TextInputType.emailAddress,
                                  enabled: false,
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: profileTextSecondary(context),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(left: 16, top: 8),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.check_circle,
                                      size: 14,
                                      color: colors.success,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        context.tr('email_verified'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.success,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            
                            const SizedBox(height: 40),
                            
                            // Save Button
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _isSaving ? null : _saveProfile,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: colors.accentFill,
                                  foregroundColor: colors.onAccent,
                                  // 56 as a floor instead of the fixed
                                  // SizedBox height it replaces, so the
                                  // label grows the button rather than
                                  // being clipped by it.
                                  minimumSize: const Size(0, 56),
                                  disabledBackgroundColor: colors.accentFill.withValues(alpha: 0.5),
                                  elevation: 0,
                                  shadowColor: colors.shadowColor,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                child: _isSaving
                                    ? SizedBox(
                                        height: 24,
                                        width: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor: AlwaysStoppedAnimation<Color>(colors.onAccent),
                                        ),
                                      )
                                    : Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.check_circle_outline,
                                            color: colors.onAccent,
                                            size: 22,
                                          ),
                                          const SizedBox(width: 12),
                                          Flexible(
                                            child: Text(
                                              context.tr('save_changes'),
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.bold,
                                                color: colors.onAccent,
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                            
                            const SizedBox(height: 40),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
  
  Widget _buildSectionHeader(String title, IconData icon) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colors.primary.withValues(alpha: 0.2),
                colors.primary.withValues(alpha: 0.1),
              ],
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            size: 20,
            color: colors.primary,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: profileTextPrimary(context),
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }
  
  Widget _buildFieldCard({
    required Widget child,
    bool isReadOnly = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isReadOnly ? profileMutedSurface(context) : profileSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isReadOnly 
              ? profileMutedBorder(context) 
              : profileTextPrimary(context).withValues(alpha: 0.1),
          width: 1.5,
        ),
        boxShadow: isReadOnly
            ? null
            : [
                BoxShadow(
                  color: DesignTokens.of(context).colors.shadowColor,
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: child,
    );
  }
}
