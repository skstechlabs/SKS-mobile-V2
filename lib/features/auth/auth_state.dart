import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:convert';
import 'user_model.dart';
import '../../core/services/api_service.dart';
import '../../core/services/secure_storage_service.dart';

class AuthState extends ChangeNotifier {
  static final AuthState _instance = AuthState._internal();
  factory AuthState() => _instance;
  AuthState._internal();

  static const String _userKey = 'cached_user_data';
  static const String _authTokenKey = 'cached_auth_token';
  static const String _appVersionKey = 'cached_app_version';
  
  UserModel? _user;
  bool _isInitialized = false;

  UserModel? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get isInitialized => _isInitialized;
  String? get uid => _user?.uid;
  String? get mobile => _user?.mobile;
  bool get isProfileComplete => _user?.isProfileComplete ?? false;
  bool get isBlocked => _user?.isBlocked ?? false;

  /// Initialize auth state from cache.
  /// Safe to call multiple times — re-reads from SharedPreferences if user
  /// is not yet loaded (handles hot-restart and post-logout re-init).
  Future<void> initialize() async {
    // Skip if already initialized with a valid user
    if (_isInitialized && _user != null) return;

    try {
      debugPrint('🔐 Initializing AuthState from cache...');
      final prefs = await SharedPreferences.getInstance();

      // ── Version-based flag reset ───────────────────────────────────────────
      // On app update: reset only volatile UI flags (notification permission).
      // NEVER remove cached_user_data here — that would log the user out.
      try {
        final info = await PackageInfo.fromPlatform();
        final currentVersion = '${info.version}+${info.buildNumber}';
        final cachedVersion = prefs.getString(_appVersionKey);
        if (cachedVersion != currentVersion) {
          debugPrint('🔄 App version changed ($cachedVersion → $currentVersion)');
          // Reset permission flags so OS state is re-checked after update.
          // User session (cached_user_data) is intentionally preserved.
          await prefs.remove('notification_permission_granted');
          // Note: notification_permission_seen is preserved so the user
          // isn't shown the permission screen again after an update.
          await prefs.setString(_appVersionKey, currentVersion);
        }
      } catch (e) {
        debugPrint('⚠️ Could not check app version: $e');
      }

      // Load cached user data
      final userJson = prefs.getString(_userKey);
      if (userJson != null && userJson.isNotEmpty) {
        try {
          final userData = json.decode(userJson) as Map<String, dynamic>;
          final parsed = UserModel.fromJson(userData);
          if (parsed.uid.isNotEmpty) {
            // ── JWT sanity check ───────────────────────────────────────────
            // Verify the JWT also exists in secure storage. If it's gone
            // (reinstall, KeyStore reset) but the user object is still in
            // SharedPrefs, we'd show "logged in" but all API calls would fail.
            // In that case, discard the user cache so they're prompted to login.
            final storage = SecureStorageService();
            storage.initialize();
            final jwt = await storage.getAccessToken();
            final hasJwt = jwt != null && jwt.isNotEmpty;
            // For Google users, Firebase token is the auth source — no JWT needed
            final isGoogleUser = parsed.authProvider == 'google';

            if (hasJwt || isGoogleUser) {
              _user = parsed;
              debugPrint('✅ Loaded cached user: ${_user!.uid}');
            } else {
              debugPrint('⚠️ JWT missing for phone user — clearing stale session');
              await prefs.remove(_userKey);
              await prefs.remove(_authTokenKey);
            }
          } else {
            debugPrint('⚠️ Cached user has empty uid — discarding stale cache');
            await prefs.remove(_userKey);
          }
        } catch (e) {
          debugPrint('❌ Error parsing cached user data: $e');
          await prefs.remove(_userKey);
        }
      } else {
        debugPrint('ℹ️ No cached user data found');
      }

      _isInitialized = true;
      notifyListeners();
    } catch (e) {
      debugPrint('❌ Error initializing AuthState: $e');
      _isInitialized = true;
    }
  }

  /// Set user and persist to cache
  Future<void> setUser(UserModel user) async {
    _user = user;
    await _persistUser();
    notifyListeners();
  }

  /// Update profile and persist to cache
  Future<void> updateProfile(UserModel updated) async {
    _user = updated;
    await _persistUser();
    notifyListeners();
  }

  /// Persist user data to SharedPreferences
  Future<void> _persistUser() async {
    try {
      if (_user == null) return;
      
      final prefs = await SharedPreferences.getInstance();
      final userJson = json.encode(_user!.toJson());
      await prefs.setString(_userKey, userJson);
      debugPrint('✅ User data cached successfully');
    } catch (e) {
      debugPrint('❌ Error caching user data: $e');
    }
  }

  /// Keep for backward compat
  void loginWithMobile(String mobile) {
    _user = UserModel(uid: '', mobile: mobile, authProvider: 'phone');
    _persistUser();
    notifyListeners();
  }

  /// Logout and clear cache
  Future<void> logout() async {
    _user = null;
    
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_userKey);
      await prefs.remove(_authTokenKey);
      debugPrint('✅ User cache cleared');
    } catch (e) {
      debugPrint('❌ Error clearing user cache: $e');
    }

    // Clear JWT tokens so they can't be reused after logout
    try {
      final storage = SecureStorageService();
      storage.initialize();
      await storage.clearAll();
      debugPrint('✅ JWT tokens cleared on logout');
    } catch (e) {
      debugPrint('⚠️ Error clearing JWT tokens: $e');
    }
    
    notifyListeners();
  }

  /// Clear all cached data (for testing or troubleshooting)
  Future<void> clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_userKey);
      await prefs.remove(_authTokenKey);
      debugPrint('✅ All auth cache cleared');
    } catch (e) {
      debugPrint('❌ Error clearing cache: $e');
    }
  }

  /// Canonical user ids look like SKS-261221-00001. Older builds cached the Firebase uid
  /// or a previous SKS id (SKS01A000047).
  static final RegExp _canonicalUidPattern = RegExp(r'^SKS-\d{6}-\d{5}$');

  static bool isCanonicalUid(String uid) => _canonicalUidPattern.hasMatch(uid);

  /// Replace a cached legacy uid with the canonical one from the server.
  ///
  /// Returns true when the cached user already has the canonical uid (or was updated to it).
  /// Returns false when the server could not be reached, so callers can retry later; the
  /// cached user is left as it was.
  Future<bool> ensureCanonicalUid() async {
    if (_user == null) return true;
    if (isCanonicalUid(_user!.uid)) return true;

    try {
      final response = await ApiService().verifyToken();
      final userData = response['user'];
      if (response['success'] == true && userData is Map<String, dynamic>) {
        final fresh = UserModel.fromJson(userData);
        if (isCanonicalUid(fresh.uid)) {
          debugPrint('🔄 Cached uid ${_user!.uid} replaced with ${fresh.uid}');
          _user = fresh;
          await _persistUser();
          notifyListeners();
          return true;
        }
      }
    } catch (e) {
      debugPrint('⚠️ ensureCanonicalUid failed (offline?): $e');
    }
    return false;
  }

  /// Refresh block status from the server.
  /// Called every time the user opens the Classes/Learnings screen.
  /// Updates [isBlocked] and [user.blockReason] in-place without a full logout.
  ///
  /// Throttled to once per 5 minutes — repeated tab taps don't fire extra
  /// network calls, keeping the Classes tab snappy.
  static DateTime? _lastBlockCheck;

  Future<void> refreshBlockStatus() async {
    if (_user == null) return;

    // Throttle: skip if checked within the last 5 minutes
    final now = DateTime.now();
    if (_lastBlockCheck != null &&
        now.difference(_lastBlockCheck!).inMinutes < 5) {
      return;
    }
    _lastBlockCheck = now;

    try {
      final response = await ApiService().verifyToken();
      if (response['success'] == true) {
        final userData = response['user'] as Map<String, dynamic>?;
        if (userData != null) {
          final isBlocked = userData['is_blocked'] == true ||
              userData['isBlocked'] == true;
          final blockReason = (userData['block_reason'] as String?) ??
              (userData['blockReason'] as String?);

          if (_user!.isBlocked != isBlocked ||
              _user!.blockReason != blockReason) {
            _user = _user!.copyWith(
              isBlocked: isBlocked,
              blockReason: blockReason,
            );
            await _persistUser();
            notifyListeners();
            debugPrint(
                '🔄 Block status refreshed: isBlocked=$isBlocked reason=$blockReason');
          }
        }
      }
    } catch (e) {
      // Silently ignore — offline or token expired; cached value is used.
      debugPrint('⚠️ refreshBlockStatus failed (offline?): $e');
    }
  }
}
