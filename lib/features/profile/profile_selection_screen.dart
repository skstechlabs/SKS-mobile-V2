import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/onesignal_service.dart';
import 'profile_model.dart';
import 'profile_theme_helpers.dart';
import '../../core/services/localization_service.dart';

class ProfileSelectionScreen extends StatefulWidget {
  const ProfileSelectionScreen({super.key});

  @override
  State<ProfileSelectionScreen> createState() => _ProfileSelectionScreenState();
}

class _ProfileSelectionScreenState extends State<ProfileSelectionScreen> {
  final ApiService _apiService = ApiService();
  final OneSignalService _oneSignal = OneSignalService();
  
  bool _isLoading = true;
  List<ProfileModel> _profiles = [];
  int _maxProfiles = 5;

  @override
  void initState() {
    super.initState();
    _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    setState(() => _isLoading = true);

    try {
      // Load config
      final configResult = await _apiService.getProfilesConfig();
      debugPrint('📊 Config result: $configResult');
      
      if (configResult['success'] == true) {
        final config = configResult['config'] as Map<String, dynamic>;
        _maxProfiles = config['max_profiles_per_account'] as int? ?? 5;
        debugPrint('✅ Max profiles: $_maxProfiles');
      }

      // Load profiles - Note: Backend returns single user profile, not list
      final result = await _apiService.getProfile();
      debugPrint('📊 Profile result: $result');
      
      if (result['success'] == true && mounted) {
        // Backend returns single user profile, not a list
        // For now, create a single profile from user data
        final userData = result['user'] as Map<String, dynamic>;
        debugPrint('📊 User data: $userData');
        
        try {
          // Create a ProfileModel from user data
          final profile = ProfileModel(
            id: 0, // Temporary ID since backend doesn't provide it
            profileUid: userData['uid'] as String,
            profileName: userData['name'] as String? ?? 'User',
            profileAvatar: userData['photo'] as String?,
            isPrimary: true,
            isActive: true,
            dateOfBirth: userData['date_of_birth'] as String?,
            gender: userData['gender'] as String?,
            createdAt: DateTime.parse(userData['created_at'] as String),
          );
          
          setState(() {
            _profiles = [profile];
          });
          debugPrint('✅ Loaded profile: ${profile.profileName}');
          
          // Since we only have one profile, auto-select it and navigate
          await _checkAndNavigate();
        } catch (parseError, stackTrace) {
          debugPrint('❌ Error parsing profile: $parseError');
          debugPrint('Stack trace: $stackTrace');
          if (mounted) {
            _showError('Error parsing profile data: $parseError');
          }
        }
      } else if (mounted) {
        debugPrint('❌ API returned error: ${result['message']}');
        _showError(result['message'] ?? 'Failed to load profile');
      }
    } catch (e, stackTrace) {
      debugPrint('❌ Error loading profile: $e');
      debugPrint('Stack trace: $stackTrace');
      if (mounted) {
        _showError('Error loading profile: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _selectProfile(ProfileModel profile) async {
    try {
      // Show loading
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      // Switch profile
      final result = await _apiService.switchProfile(profile.profileUid);
      
      if (mounted) {
        Navigator.pop(context); // Close loading dialog
      }
      
      if (result['success'] == true && mounted) {
        // Profile switched successfully
        debugPrint('✅ Profile switched to: ${profile.profileName}');
        
        // Check if we need to show permissions screen
        await _checkAndNavigate();
      } else if (mounted) {
        _showError(result['message'] ?? 'Failed to switch profile');
      }
    } catch (e) {
      debugPrint('❌ Error switching profile: $e');
      if (mounted) {
        Navigator.pop(context); // Close loading dialog
        _showError('Error switching profile');
      }
    }
  }

  Future<void> _checkAndNavigate() async {
    if (kIsWeb) {
      // Web doesn't need permissions
      if (mounted) {
        context.go('/');
      }
      return;
    }

    // Check if any permission is missing
    final notification = await _oneSignal.hasPermission();
    final camera = await Permission.camera.isGranted;
    final microphone = await Permission.microphone.isGranted;
    final location = await Permission.location.isGranted;

    // If any permission is missing, go to permissions screen
    if (!notification || !camera || !microphone || !location) {
      if (mounted) {
        context.go('/notification-permission');
      }
    } else {
      // All permissions granted, go to home
      if (mounted) {
        context.go('/');
      }
    }
  }

  void _showError(String message) {
    if (mounted) {
      // Takes the themed `snackBarTheme` plate and carries its severity in
      // a leading icon rather than painting its own red one.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline,
                  size: 20, color: DesignTokens.of(context).colors.error),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      );
    }
  }

  void _showAddProfileDialog() {
    final nameController = TextEditingController();
    
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(context.tr('add_new_profile')),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            labelText: context.tr('profile_name'),
            hintText: context.tr('enter_profile_name'),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () async {
              final name = nameController.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  SnackBar(content: Text(context.tr('please_enter_profile_name'))),
                );
                return;
              }
              
              Navigator.pop(dialogContext);
              
              try {
                final result = await _apiService.createProfile(profileName: name);
                
                if (result['success'] == true && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle_outline,
                              size: 20,
                              color:
                                  DesignTokens.of(context).colors.success),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(context.tr('profile_created_successfully'))),
                        ],
                      ),
                    ),
                  );
                  _loadProfiles();
                } else if (mounted) {
                  _showError(result['message'] ?? 'Failed to create profile');
                }
              } catch (e) {
                if (mounted) {
                  _showError('Error creating profile');
                }
              }
            },
            child: Text(context.tr('create')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: profileBackgroundGradient(context),
        ),
        child: SafeArea(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    const SizedBox(height: 40),
                    
                    // Title
                    Text(
                      'Who\'s Meditating?',
                      style: Theme.of(context).textTheme.displayMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colors.accentText,
                            fontSize: 28,
                          ),
                      textAlign: TextAlign.center,
                    ),
                    
                    const SizedBox(height: 8),
                    
                    Text(
                      'Select your profile to continue',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: profileTextSecondary(context),
                          ),
                      textAlign: TextAlign.center,
                    ),
                    
                    const SizedBox(height: 40),
                    
                    // Profiles grid.
                    //
                    // Task 30.9 (Requirement 7.5): a scrolling Column of
                    // IntrinsicHeight Rows rather than a GridView with
                    // `childAspectRatio: 0.85`. The aspect ratio tied each
                    // tile's height to its width (189lp on a 390lp screen
                    // against 187lp of content), so a profile name wrapping
                    // to a second line at a larger OS font size was clipped.
                    // Each row is now as tall as its taller tile, the two
                    // tiles in a row stay the same height, and the grid keeps
                    // its own 20lp spacing. There are at most
                    // `_maxProfiles + 1` tiles, so building them eagerly
                    // costs nothing.
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Builder(builder: (context) {
                          final List<Widget> tiles = [
                            for (final profile in _profiles)
                              _buildProfileCard(profile),
                            if (_profiles.length < _maxProfiles)
                              _buildAddProfileCard(),
                          ];
                          return Column(
                            children: [
                              for (int i = 0; i < tiles.length; i += 2)
                                Padding(
                                  padding: EdgeInsets.only(
                                      bottom: i + 2 < tiles.length ? 20 : 0),
                                  child: IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(child: tiles[i]),
                                        const SizedBox(width: 20),
                                        Expanded(
                                          child: i + 1 < tiles.length
                                              ? tiles[i + 1]
                                              : const SizedBox.shrink(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                        }),
                      ),
                    ),
                    
                    const SizedBox(height: 20),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildProfileCard(ProfileModel profile) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Semantics(
      label: 'Select profile ${profile.profileName}',
      button: true,
      child: GestureDetector(
      onTap: () => _selectProfile(profile),
      child: Container(
        decoration: BoxDecoration(
          color: profileSurface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: profile.isPrimary
                ? colors.primary
                : profileDivider(context),
            width: profile.isPrimary ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Avatar
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: colors.accentGradientStops,
                ),
                boxShadow: [
                  BoxShadow(
                    color: colors.accentFill.withValues(alpha: 0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  profile.avatarInitials,
                  style: TextStyle(
                    color: colors.onAccent,
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            
            const SizedBox(height: 16),
            
            // Name
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                profile.profileName,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            
            const SizedBox(height: 8),
            
            // Badge
            if (profile.isPrimary)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Primary',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.accentText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildAddProfileCard() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Semantics(
      label: context.tr('add_new_profile'),
      button: true,
      child: GestureDetector(
      onTap: _showAddProfileDialog,
      child: Container(
        decoration: BoxDecoration(
          color: profileSurface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: colors.primary,
            width: 2,
            style: BorderStyle.solid,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primary.withValues(alpha: 0.1),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.5),
                  width: 2,
                ),
              ),
              child: Icon(
                Icons.add,
                size: 45,
                color: colors.primary,
              ),
            ),
            
            const SizedBox(height: 16),
            
            Text(
              'Add Profile',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colors.accentText,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
