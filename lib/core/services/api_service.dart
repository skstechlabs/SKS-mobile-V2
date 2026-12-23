import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_env.dart';
import 'connectivity_service.dart';
import 'data_cache_service.dart';
import 'secure_storage_service.dart';

// Type alias for MediaType to avoid conflicts
typedef DioMediaType = MediaType;

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  Dio? _dio;
  bool _initialized = false;

  /// Returns the initialized Dio instance, auto-initializing if needed.
  /// This prevents NullPointerException if any API call is made before
  /// explicit initialize() call (e.g. on warm restart).
  Dio get _client {
    if (_dio == null) {
      debugPrint('⚠️ ApiService._client accessed before initialize() — auto-initializing');
      initialize();
    }
    return _dio!;
  }
  
  /// Helper to invalidate cache after reminder mutations
  void _invalidateRemindersCache() {
    DataCacheService().invalidate('reminders');
    debugPrint('🗑️ Reminders cache invalidated');
  }

  void initialize() {
    // Guard against re-initialization (e.g. warm restart where the singleton
    // survives but Flutter engine is recreated). Using a nullable _dio instead
    // of late final avoids LateInitializationError on second call.
    if (_initialized && _dio != null) {
      debugPrint('ℹ️ ApiService already initialized — skipping');
      return;
    }
    // Use base URL as-is, don't modify it
    String baseUrl = AppEnv.apiBaseUrl.isNotEmpty 
        ? AppEnv.apiBaseUrl 
        : 'https://app.sivakundalini.org'; // Default to production server
    
    debugPrint('🔧 API Service Initializing...');
    debugPrint('📍 Base URL: $baseUrl');
    debugPrint('🌐 Environment API_BASE_URL: ${AppEnv.apiBaseUrl}');
    
    _dio = Dio(BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 30),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        // NOTE: Do NOT add 'Connection' header — browsers treat it as
        // a forbidden header and block the request with an XHR error.
      },
    ));

    // ══════════════════════════════════════════════════════════════════
    // SSL CERTIFICATE HANDLING & DNS CONFIGURATION
    // ══════════════════════════════════════════════════════════════════
    // Configure HTTP client with proper DNS and SSL settings
    // Only for mobile/desktop platforms (not web)
    // ══════════════════════════════════════════════════════════════════
    if (!kIsWeb) {
      const serverIp   = '49.50.115.146';  // app.sivakundalini.org resolved IP
      const serverHost = 'app.sivakundalini.org';

      (_dio!.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final client = HttpClient();
        client.connectionTimeout = const Duration(seconds: 15);
        client.idleTimeout       = const Duration(seconds: 120);
        client.maxConnectionsPerHost = 8;

        // SSL: accept our domains + debug mode
        client.badCertificateCallback = (X509Certificate cert, String host, int port) {
          if (host == serverIp ||
              host.contains('sivakundalini.org') ||
              host.contains('r2.dev')) return true;
          if (kDebugMode) return true;
          return false;
        };

        return client;
      };

      // ── DNS bypass interceptor ─────────────────────────────────────────
      // Android emulators can take 8–30s on DNS because they probe IPv6
      // first (our server has no AAAA record) then fall back to IPv4.
      // This interceptor rewrites the URL to use the known IP directly
      // and sets the Host header so TLS SNI still validates.
      _dio!.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.host == serverHost) {
            options.headers['Host'] = serverHost;
            // `uri` already merges the path's inline query with
            // `queryParameters`; carry the merged set once so Dio does not
            // append `queryParameters` a second time (`?a=1&a=1` made the
            // backend see an array, e.g. quotes `toLowerCase` 500).
            final Map<String, List<String>> mergedQuery =
                options.uri.queryParametersAll;
            options.baseUrl = options.baseUrl
                .replaceAll(serverHost, serverIp);
            final String rewritten = options.uri
                .toString()
                .replaceAll(serverHost, serverIp)
                .replaceFirst(options.baseUrl.replaceAll(serverHost, serverIp), '');
            final int queryStart = rewritten.indexOf('?');
            if (queryStart >= 0) {
              options.queryParameters = mergedQuery;
              options.path = rewritten.substring(0, queryStart);
            } else {
              options.path = rewritten;
            }
          }
          handler.next(options);
        },
      ));
    }

    // Add interceptor for logging
    _dio!.interceptors.add(LogInterceptor(
      requestBody: true,
      responseBody: true,
      error: true,
      logPrint: (obj) => debugPrint(obj.toString()),
    ));

    // Add retry interceptor for network failures with exponential backoff
    _dio!.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) async {
          // Check if we should retry
          if (_shouldRetry(error)) {
            // Get retry count from request options
            final retryCount = error.requestOptions.extra['retryCount'] as int? ?? 0;
            
            // Max 2 retries
            if (retryCount < 2) {
              try {
                // Exponential backoff: 1s, 2s
                final delaySeconds = (retryCount + 1);
                debugPrint('🔄 Retrying request (attempt ${retryCount + 1}/2): ${error.requestOptions.path}');
                debugPrint('⏳ Waiting ${delaySeconds}s before retry...');
                
                await Future.delayed(Duration(seconds: delaySeconds));
                
                // Increment retry count
                error.requestOptions.extra['retryCount'] = retryCount + 1;
                
                // Retry the request
                final response = await _dio!.fetch(error.requestOptions);
                return handler.resolve(response);
              } catch (e) {
                debugPrint('❌ Retry failed: $e');
                return handler.next(error);
              }
            } else {
              debugPrint('❌ Max retries reached for: ${error.requestOptions.path}');
            }
          }
          
          // Special handling for DNS resolution failures (mobile only)
          // On web, DNS is handled by the browser — don't interfere
          if (!kIsWeb &&
              error.type == DioExceptionType.unknown && 
              error.message != null && 
              error.message!.contains('Failed host lookup')) {
            debugPrint('🌐 DNS resolution failed for domain, attempting IP fallback...');
            
            // Try IP fallback only once
            final ipFallbackAttempted = error.requestOptions.extra['ipFallback'] as bool? ?? false;
            if (!ipFallbackAttempted && !kDebugMode) {
              try {
                // Mark that we've attempted IP fallback
                error.requestOptions.extra['ipFallback'] = true;
                
                // Replace domain with IP in the URL
                final originalUrl = error.requestOptions.uri.toString();
                final fallbackUrl = originalUrl.replaceAll('app.sivakundalini.org', '49.50.115.146');
                
                debugPrint('📍 Original URL: $originalUrl');
                debugPrint('📍 Fallback URL: $fallbackUrl');
                
                // Update request with new URL
                error.requestOptions.path = fallbackUrl;
                error.requestOptions.baseUrl = '';
                
                // Host header is only safe on mobile — browsers block it as forbidden
                if (!kIsWeb) {
                  error.requestOptions.headers['Host'] = 'app.sivakundalini.org';
                }
                
                debugPrint('🔄 Retrying with IP address...');
                final response = await _dio!.fetch(error.requestOptions);
                debugPrint('✅ IP fallback succeeded!');
                return handler.resolve(response);
              } catch (e) {
                debugPrint('❌ IP fallback also failed: $e');
              }
            }
          }
          
          return handler.next(error);
        },
      ),
    );
    _initialized = true;
    debugPrint('✅ ApiService initialized with base URL: $baseUrl');
  }

  bool _shouldRetry(DioException error) {
    // Don't retry connection errors on web - they're usually CORS issues
    if (kIsWeb && error.type == DioExceptionType.connectionError) {
      return false;
    }
    
    // Only retry on timeout or connection errors
    return error.type == DioExceptionType.connectionTimeout ||
           error.type == DioExceptionType.sendTimeout ||
           error.type == DioExceptionType.receiveTimeout ||
           error.type == DioExceptionType.connectionError;
  }

  /// Cleans a raw token value so it can safely go into an Authorization header.
  /// Returns null when there is nothing usable to send.
  @visibleForTesting
  static String? sanitizeBearerToken(String? raw) {
    if (raw == null) return null;
    var token = raw.replaceAll('\r', '').replaceAll('\n', '').trim();
    token = token
        .replaceFirst(RegExp(r'^bearer(\s+|$)', caseSensitive: false), '')
        .trim();
    if (token.length >= 2 && token.startsWith('"') && token.endsWith('"')) {
      token = token.substring(1, token.length - 1).trim();
    }
    if (token.isEmpty) return null;
    return token;
  }

  /// Authorization header map for a raw token, or null when the token is unusable.
  @visibleForTesting
  static Map<String, String>? authHeaders(String? raw) {
    final token = sanitizeBearerToken(raw);
    if (token == null) return null;
    return {'Authorization': 'Bearer $token'};
  }

  Future<String?> _getIdToken() async {
    final isOnline = ConnectivityService().isOnline;

    // ── Strategy: JWT first when offline, Firebase first when online ──────────
    // Firebase getIdToken() requires network when the cached token is expired.
    // When offline, skip Firebase entirely and go straight to the stored JWT.
    if (!isOnline) {
      debugPrint('📵 Offline — skipping Firebase token, trying stored JWT');
      return await _getStoredJwt();
    }

    // ── Online path: try Firebase first (Google sign-in users) ───────────────
    try {
      // Guard: check Firebase is initialized before calling FirebaseAuth
      if (Firebase.apps.isEmpty) {
        debugPrint('⚠️ Firebase not initialized yet — skipping Firebase token');
        return await _getStoredJwt();
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        // Try cached token first — works without network if not expired
        try {
          final cachedToken = await user.getIdToken(false)
              .timeout(const Duration(seconds: 5));
          if (cachedToken != null && cachedToken.isNotEmpty) {
            return cachedToken;
          }
        } catch (e) {
          debugPrint('⚠️ Cached Firebase token failed: $e, trying force refresh');
        }
        // Force refresh — needs network, but we're online here
        try {
          final freshToken = await user.getIdToken(true)
              .timeout(const Duration(seconds: 8));
          if (freshToken != null && freshToken.isNotEmpty) {
            return freshToken;
          }
        } catch (e) {
          debugPrint('❌ Firebase getIdToken force refresh failed: $e');
        }
      }
    } catch (e) {
      debugPrint('⚠️ _getIdToken Firebase error: $e');
    }

    // ── Fallback: stored JWT (phone users or when Firebase session expired) ───
    return await _getStoredJwt();
  }

  /// Read the stored JWT access token, refreshing it if expired.
  /// Returns the token even if expired when offline — the server will
  /// validate it and may still accept it within a grace period.
  Future<String?> _getStoredJwt() async {
    try {
      final storage = SecureStorageService();
      storage.initialize();

      final jwt = await storage.getAccessToken();

      if (jwt != null && jwt.isNotEmpty) {
        final isExpired = await storage.isTokenExpired();
        if (!isExpired) {
          debugPrint('ℹ️ Using stored JWT access token (valid)');
          return jwt;
        }

        // Token expired locally — try to refresh if online
        if (ConnectivityService().isOnline) {
          final refreshToken = await storage.getRefreshToken();
          if (refreshToken != null && refreshToken.isNotEmpty) {
            debugPrint('🔄 JWT access token expired, refreshing...');
            final refreshed = await _refreshJwtToken(refreshToken);
            if (refreshed != null) {
              debugPrint('✅ JWT token refreshed successfully');
              return refreshed;
            }
          }
        }

        // Can't refresh — use the expired token as a last resort
        debugPrint('⚠️ Using expired JWT as last resort (offline or refresh failed)');
        return jwt;
      }

      // No JWT found. This is expected and valid for: a Google session that
      // never received a JWT pair, or any session (phone or Google) while
      // offline/between token refreshes. Returning null fails *this one* API
      // call — it must never touch AuthState/SharedPreferences/SecureStorageService.
      // Session invalidation is only ever AuthState.logout()'s job.
      debugPrint('ℹ️ JWT missing from secure storage — this call will return "Not authenticated"');

    } catch (e) {
      debugPrint('⚠️ JWT fallback token retrieval failed: $e');
    }

    debugPrint('❌ _getIdToken: no valid token available');
    return null;
  }

  /// Refresh JWT access token using a stored refresh token.
  /// Returns the new access token on success, null on failure.
  Future<String?> _refreshJwtToken(String refreshToken) async {
    try {
      final response = await _client.post(
        '/api/auth/refresh',
        data: {'refresh_token': refreshToken},
      );
      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        final newAccessToken = data['accessToken'] as String?;
        final newRefreshToken = data['refreshToken'] as String?;
        final expiresIn = data['expiresIn'] as int? ?? 3600;
        if (newAccessToken != null && newRefreshToken != null) {
          final storage = SecureStorageService();
          storage.initialize();
          await storage.saveTokenPair(
            accessToken: newAccessToken,
            refreshToken: newRefreshToken,
            expiresIn: expiresIn,
          );
          return newAccessToken;
        }
      }
    } catch (e) {
      debugPrint('❌ JWT token refresh failed: $e');
    }
    return null;
  }

  /// Force-refresh the Firebase ID token. Use ONLY for the login call where
  /// we need a guaranteed-fresh token for the backend to verify.
  Future<String?> _getFreshIdToken() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;
      try {
        // forceRefresh=true — hits Firebase network to get a brand-new token.
        // Safe to call once per login; not on every API request.
        return await user.getIdToken(true);
      } catch (e) {
        debugPrint('⚠️ getIdToken(forceRefresh=true) failed, trying cached: $e');
        try {
          return await user.getIdToken(false);
        } catch (e2) {
          debugPrint('❌ getIdToken failed entirely: $e2');
          return null;
        }
      }
    } catch (e) {
      // Firebase not initialized or other error
      debugPrint('⚠️ _getFreshIdToken error (Firebase may not be ready): $e');
      return null;
    }
  }

  // ── 1a. POST /api/auth/login/google ───────────────────────────────────────
  // Google Sign-In: sends Firebase ID token for server-side verification.
  // [idToken] can be passed directly from signInWithGoogle to avoid a second
  // getIdToken() call. If null, a fresh token is fetched automatically.
  Future<Map<String, dynamic>> loginWithGoogle({
    required String mobile,
    String? email,
    String? name,
    String? photo,
    String? idToken, // pre-fetched fresh token from signInWithGoogle
  }) async {
    try {
      // Use the provided token, or fetch a fresh one
      final token = idToken ?? await _getFreshIdToken();
      if (token == null) {
        return {'success': false, 'message': 'Firebase authentication failed. Please try again.'};
      }

      final response = await _client.post(
        '/api/auth/login/google',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
        data: {
          'mobile': mobile,
          if (email != null) 'email': email,
          if (name != null) 'name': name,
          if (photo != null) 'photo': photo,
        },
      );

      final data = response.data as Map<String, dynamic>;
      // Persist the JWT token pair so phone-route fallback works on future API calls
      await _saveTokenPairFromResponse(data);
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 1b. POST /api/auth/login/phone ────────────────────────────────────────
  // MSG91 OTP: sends the MSG91 access_token — no Firebase token needed.
  // Backend verifies with MSG91 and creates/returns the user.
  // device_id is a stable UUID stored in secure storage per device.
  Future<Map<String, dynamic>> loginWithPhone(
    String msg91AccessToken, {
    String? deviceId,
    String? devicePlatform,
    String? deviceModel,
    String? appVersion,
  }) async {
    try {
      final storage = SecureStorageService();
      storage.initialize();
      String effectiveDeviceId = deviceId ?? await storage.getDeviceId() ?? '';
      if (effectiveDeviceId.isEmpty) {
        effectiveDeviceId = DateTime.now().millisecondsSinceEpoch.toString();
        await storage.saveDeviceId(effectiveDeviceId);
      }

      final response = await _client.post(
        '/api/auth/login/phone',
        data: {
          'access_token':    msg91AccessToken,
          'device_id':       effectiveDeviceId,
          if (devicePlatform != null) 'device_platform': devicePlatform,
          if (deviceModel    != null) 'device_model':    deviceModel,
          if (appVersion     != null) 'app_version':     appVersion,
        },
      );
      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        final sessionToken = data['sessionToken'] as String? ?? data['accessToken'] as String? ?? '';
        if (sessionToken.isNotEmpty) {
          storage.initialize();
          // Only persist a refresh token when the backend sent a distinct one.
          // Reusing the access token as its own refresh token makes
          // _getStoredJwt() attempt a refresh with a non-refresh token.
          final responseRefreshToken = data['refreshToken'] as String? ?? '';
          await storage.saveTokenPair(
            accessToken:  sessionToken,
            refreshToken: responseRefreshToken != sessionToken ? responseRefreshToken : '',
            expiresIn:    0,
          );
          final backendDeviceId = data['deviceId'] as String?;
          if (backendDeviceId != null && backendDeviceId.isNotEmpty) {
            await storage.saveDeviceId(backendDeviceId);
          }
        }
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 1b-alt. POST /api/auth/login/phone with mobile directly ───────────────
  // Used after /api/otp/verify-code confirms the OTP is correct.
  // Sends mobile number directly — backend skips MSG91 widget verification.
  Future<Map<String, dynamic>> loginWithPhoneMobile({
    required String mobile,
    String? deviceId,
    String? devicePlatform,
    String? deviceModel,
    String? appVersion,
  }) async {
    try {
      final storage = SecureStorageService();
      storage.initialize();
      String effectiveDeviceId = deviceId ?? await storage.getDeviceId() ?? '';
      if (effectiveDeviceId.isEmpty) {
        effectiveDeviceId = DateTime.now().millisecondsSinceEpoch.toString();
        await storage.saveDeviceId(effectiveDeviceId);
      }

      final response = await _client.post(
        '/api/auth/login/phone',
        data: {
          'mobile':          mobile,         // ← direct mobile, skips MSG91 widget verify
          'device_id':       effectiveDeviceId,
          if (devicePlatform != null) 'device_platform': devicePlatform,
          if (deviceModel    != null) 'device_model':    deviceModel,
          if (appVersion     != null) 'app_version':     appVersion,
        },
      );
      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        final sessionToken = data['sessionToken'] as String? ?? data['accessToken'] as String? ?? '';
        if (sessionToken.isNotEmpty) {
          storage.initialize();
          // Only persist a refresh token when the backend sent a distinct one.
          // Reusing the access token as its own refresh token makes
          // _getStoredJwt() attempt a refresh with a non-refresh token.
          final responseRefreshToken = data['refreshToken'] as String? ?? '';
          await storage.saveTokenPair(
            accessToken:  sessionToken,
            refreshToken: responseRefreshToken != sessionToken ? responseRefreshToken : '',
            expiresIn:    0,
          );
          final backendDeviceId = data['deviceId'] as String?;
          if (backendDeviceId != null && backendDeviceId.isNotEmpty) {
            await storage.saveDeviceId(backendDeviceId);
          }
        }
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  /// Extract and persist JWT tokens from a login response.
  /// Both Google and phone login responses include `accessToken`, `refreshToken`,
  /// `expiresIn` when successful. Silently ignores missing or malformed tokens.
  Future<void> _saveTokenPairFromResponse(Map<String, dynamic> data) async {
    if (data['success'] != true) return;
    try {
      final accessToken = data['accessToken'] as String?;
      final refreshToken = data['refreshToken'] as String?;
      final expiresIn = data['expiresIn'] as int? ?? 3600;
      if (accessToken != null &&
          accessToken.isNotEmpty &&
          refreshToken != null &&
          refreshToken.isNotEmpty) {
        final storage = SecureStorageService();
        storage.initialize();
        await storage.saveTokenPair(
          accessToken: accessToken,
          refreshToken: refreshToken,
          expiresIn: expiresIn,
        );
        debugPrint('✅ JWT token pair saved for future authenticated calls');
      }
    } catch (e) {
      debugPrint('⚠️ Could not save JWT token pair: $e');
    }
  }

  // ── 1c. login() — legacy wrapper kept so other callers don't break ─────────
  Future<Map<String, dynamic>> login({
    required String authProvider,
    required String mobile,
    String? email,
    String? name,
    String? photo,
  }) async {
    if (authProvider == 'google') {
      return loginWithGoogle(mobile: mobile, email: email, name: name, photo: photo);
    }
    // For phone, this path shouldn't normally be called — use loginWithPhone() directly.
    return {'success': false, 'message': 'Use loginWithPhone() for phone auth'};
  }

  // ── 2. POST /api/user/profile ──────────────────────────────────────────────
  //
  // `dateOfBirth` (DD/MM/YYYY) is the primary input; the backend derives
  // `age` from it. `age` is still accepted for callers that have no DOB.
  // `nativeLanguage` is sent as both `native_language` and
  // `preferred_language` so an older backend build also accepts it.
  Future<Map<String, dynamic>> completeProfile({
    required String name,
    required String gender,
    int? age,
    required String city,
    required String profession,
    required String nativeLanguage,
    required String country,
    String? dateOfBirth,
    String? address,
    String? state,
    String? pincode,
    String? howDidYouKnow,
    String? howDidYouKnowOther,
    String? referrerName,
    String? referrerMobile,
    String? referrerRelation,
    String? fullAddress,
    String? comments,
    String? mobile, // For Google users adding their phone number
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/user/profile',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {
          'name': name,
          'gender': gender,
          if (age != null) 'age': age,
          'city': city,
          'profession': profession,
          'native_language': nativeLanguage,
          'preferred_language': nativeLanguage,
          'country': country,
          if (dateOfBirth != null) 'date_of_birth': dateOfBirth,
          if (address != null) 'address': address,
          if (state != null) 'state': state,
          if (pincode != null) 'pincode': pincode,
          if (howDidYouKnow != null) 'how_did_you_know': howDidYouKnow,
          if (howDidYouKnowOther != null) 'how_did_you_know_other': howDidYouKnowOther,
          if (referrerName != null) 'referrer_name': referrerName,
          if (referrerMobile != null) 'referrer_mobile': referrerMobile,
          if (referrerRelation != null) 'referrer_relation': referrerRelation,
          if (fullAddress != null) 'full_address': fullAddress,
          if (comments != null) 'comments': comments,
          if (mobile != null && mobile.isNotEmpty) 'mobile': mobile,
        },
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 3. GET /api/user/profile ───────────────────────────────────────────────
  Future<Map<String, dynamic>> getProfile() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/user/profile',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 4. PATCH /api/user/profile ─────────────────────────────────────────────
  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> updates) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.patch(
        '/api/user/profile',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: updates,
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 4b. PUT /api/auth/update-device-token ─────────────────────────────────
  // Register the OneSignal subscription ID + device info with the OTP backend.
  // This saves the subscription ID to the DB and triggers server-side
  // OneSignal external_id linking so push notifications reach OTP users.
  // Safe to call for both OTP and Google users — Google users already have
  // OneSignal.login() called in _handleLoginResult, but calling this as well
  // ensures the subscription is linked even if the SDK call was delayed.
  Future<Map<String, dynamic>> updateDeviceToken({
    required String uid,
    String? onesignalId,
    String? fcmToken,
    String? devicePlatform,
    String? deviceModel,
    String? appVersion,
  }) async {
    if (onesignalId == null && fcmToken == null) {
      debugPrint('⚠️ updateDeviceToken: no onesignalId or fcmToken provided — skipping');
      return {'success': false, 'message': 'No token provided'};
    }
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }
      final response = await _client.put(
        '/api/auth/update-device-token',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {
          'uid': uid,
          if (onesignalId != null) 'onesignal_id': onesignalId,
          if (fcmToken != null) 'fcm_token': fcmToken,
          if (devicePlatform != null) 'device_platform': devicePlatform,
          if (deviceModel != null) 'device_model': deviceModel,
          if (appVersion != null) 'app_version': appVersion,
        },
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 5. POST /api/user/permissions ──────────────────────────────────────────
  Future<Map<String, dynamic>> savePermissions({
    required bool camera,
    required bool microphone,
    required bool notifications,
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/user/permissions',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {
          'camera': camera,
          'microphone': microphone,
          'notifications': notifications,
        },
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 6. POST /api/auth/logout ───────────────────────────────────────────────
  Future<Map<String, dynamic>> logout() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/auth/logout',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 7. GET /api/auth/verify ────────────────────────────────────────────────
  Future<Map<String, dynamic>> verifyToken() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/auth/verify',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 8. GET /api/reminders ──────────────────────────────────────────────────
  Future<Map<String, dynamic>> getReminders({bool forceRefresh = false}) async {
    // Check cache first (unless force refresh)
    if (!forceRefresh) {
      final cached = DataCacheService().get<Map<String, dynamic>>('reminders');
      if (cached != null) {
        debugPrint('📦 Using cached reminders');
        return cached;
      }
    }

    try {
      final headers = authHeaders(await _getIdToken());
      if (headers == null) {
        return {'success': false, 'message': 'Not authenticated', 'error_code': 'NO_TOKEN'};
      }

      final response = await _client.get(
        '/api/reminders',
        options: Options(headers: headers),
      );

      final data = response.data as Map<String, dynamic>;
      
      // Cache the successful response
      if (data['success'] == true) {
        DataCacheService().set('reminders', data, ttl: const Duration(minutes: 5));
      }

      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 9. POST /api/reminders ─────────────────────────────────────────────────
  Future<Map<String, dynamic>> createReminder({
    required String title,
    String? message,
    required String reminderTime,
    required List<int> daysOfWeek,
    bool? isActive,
  }) async {
    try {
      final headers = authHeaders(await _getIdToken());
      if (headers == null) {
        return {'success': false, 'message': 'Not authenticated', 'error_code': 'NO_TOKEN'};
      }

      final response = await _client.post(
        '/api/reminders',
        options: Options(headers: headers),
        data: {
          'title': title,
          if (message != null) 'message': message,
          'reminder_time': reminderTime,
          'days_of_week': daysOfWeek,
          if (isActive != null) 'is_active': isActive,
        },
      );

      final data = response.data as Map<String, dynamic>;
      
      // Invalidate reminders cache after mutation
      if (data['success'] == true) {
        _invalidateRemindersCache();
      }

      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 10. PUT /api/reminders/:id ─────────────────────────────────────────────
  Future<Map<String, dynamic>> updateReminder({
    required int id,
    String? title,
    String? message,
    String? reminderTime,
    List<int>? daysOfWeek,
    bool? isActive,
  }) async {
    try {
      final headers = authHeaders(await _getIdToken());
      if (headers == null) {
        return {'success': false, 'message': 'Not authenticated', 'error_code': 'NO_TOKEN'};
      }

      final response = await _client.put(
        '/api/reminders/$id',
        options: Options(headers: headers),
        data: {
          if (title != null) 'title': title,
          if (message != null) 'message': message,
          if (reminderTime != null) 'reminder_time': reminderTime,
          if (daysOfWeek != null) 'days_of_week': daysOfWeek,
          if (isActive != null) 'is_active': isActive,
        },
      );

      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        _invalidateRemindersCache();
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 11. DELETE /api/reminders/:id ──────────────────────────────────────────
  Future<Map<String, dynamic>> deleteReminder(int id) async {
    try {
      final headers = authHeaders(await _getIdToken());
      if (headers == null) {
        return {'success': false, 'message': 'Not authenticated', 'error_code': 'NO_TOKEN'};
      }

      final response = await _client.delete(
        '/api/reminders/$id',
        options: Options(headers: headers),
      );

      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        _invalidateRemindersCache();
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 12. PATCH /api/reminders/:id/toggle ────────────────────────────────────
  Future<Map<String, dynamic>> toggleReminder(int id) async {
    try {
      final headers = authHeaders(await _getIdToken());
      if (headers == null) {
        return {'success': false, 'message': 'Not authenticated', 'error_code': 'NO_TOKEN'};
      }

      final response = await _client.patch(
        '/api/reminders/$id/toggle',
        options: Options(headers: headers),
      );

      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        _invalidateRemindersCache();
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 13. GET /api/events ────────────────────────────────────────────────────
  // ── Spiritual Calendar Events ───────────────────────────────────────────────
  Future<Map<String, dynamic>> getSpiritualCalendarEvents({
    String lang = 'en',
    int days = 60,
  }) async {
    final cacheKey = 'spiritual_calendar_${lang}_$days';
    final cached = DataCacheService().get<Map<String, dynamic>>(cacheKey);
    if (cached != null) return cached;

    if (ConnectivityService().isOffline) {
      return {'success': false, 'events': []};
    }

    try {
      final response = await _client.get(
        '/api/spiritual-calendar',
        queryParameters: {'lang': lang, 'days': days},
      );
      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        DataCacheService().set(cacheKey, data, ttl: const Duration(hours: 6));
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  Future<Map<String, dynamic>> getEvents({bool forceRefresh = false}) async {
    // Check cache first (unless force refresh)
    if (!forceRefresh) {
      final cached = DataCacheService().get<Map<String, dynamic>>(CacheKeys.events);
      if (cached != null) {
        debugPrint('📦 Using cached events');
        return cached;
      }
    }

    // Offline: no cache and no network → return empty gracefully
    if (ConnectivityService().isOffline) {
      debugPrint('📵 Offline — returning empty events');
      return {'success': false, 'message': 'No internet connection', 'events': []};
    }

    try {
      final response = await _client.get('/api/events');

      final data = response.data as Map<String, dynamic>;
      
      // Cache the successful response
      if (data['success'] == true) {
        DataCacheService().set(CacheKeys.events, data, ttl: const Duration(minutes: 5));
      }

      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 14. POST /api/events/:id/register ──────────────────────────────────────
  Future<Map<String, dynamic>> registerForEvent(int eventId) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/events/$eventId/register',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 15. GET /api/gatherings ────────────────────────────────────────────────
  Future<Map<String, dynamic>> getGatherings({bool forceRefresh = false}) async {
    // Check cache first (unless force refresh)
    if (!forceRefresh) {
      final cached = DataCacheService().get<Map<String, dynamic>>(CacheKeys.gatherings);
      if (cached != null) {
        debugPrint('📦 Using cached gatherings');
        return cached;
      }
    }

    if (ConnectivityService().isOffline) {
      debugPrint('📵 Offline — returning empty gatherings');
      return {'success': false, 'message': 'No internet connection', 'gatherings': []};
    }

    try {
      final response = await _client.get(
        '/api/gatherings',
        options: Options(
          headers: forceRefresh ? {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
          } : null,
        ),
      );

      final data = response.data as Map<String, dynamic>;
      
      // Cache the successful response
      if (data['success'] == true) {
        DataCacheService().set(CacheKeys.gatherings, data, ttl: const Duration(minutes: 5));
      }

      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 16. POST /api/meditation/sessions - Record meditation session ──────────
  Future<Map<String, dynamic>> recordMeditationSession({
    required String startTime,
    required String endTime,
    required int durationSeconds,
    String? notes,
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated. Please login again.'};
      }

      debugPrint('📡 Recording meditation session...');
      debugPrint('   Start: $startTime');
      debugPrint('   End: $endTime');
      debugPrint('   Duration: $durationSeconds seconds');

      final response = await _client.post(
        '/api/meditation/sessions',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {
          // sks-meditation-service accepts both naming conventions
          'started_at':        startTime,
          'start_time':        startTime,
          'ended_at':          endTime,
          'end_time':          endTime,
          'duration_seconds':  durationSeconds,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
          if (notes != null && notes.isNotEmpty) 'remarks': notes,
        },
      );

      debugPrint('✅ Meditation session response: ${response.data}');
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      debugPrint('❌ Meditation session error: ${e.message}');
      debugPrint('   Response: ${e.response?.data}');
      return _handleError(e);
    } catch (e) {
      debugPrint('❌ Unexpected error recording meditation: $e');
      return {'success': false, 'message': 'Failed to record meditation session. Please try again.'};
    }
  }

  // ── 17. GET /api/meditation/sessions - Get meditation sessions ─────────────
  Future<Map<String, dynamic>> getMeditationSessions({
    int page = 1,
    int limit = 10,     // default 10 — server hard-caps at 20
    int? year,
    int? month,
    String? startDate,
    String? endDate,
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/meditation/sessions',
        queryParameters: {
          'page':  page.toString(),
          'limit': limit.toString(),
          if (year  != null) 'year':       year.toString(),
          if (month != null) 'month':      month.toString(),
          if (startDate != null) 'start_date': startDate,
          if (endDate   != null) 'end_date':   endDate,
        },
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 18. GET /api/meditation/stats - Get meditation statistics ──────────────
  // Returns lifetime + daily + weekly + monthly + yearly + streak
  Future<Map<String, dynamic>> getMeditationStats({
    String period = 'week', // kept for backward compat, service returns all periods
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/meditation/stats',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 19. GET /api/meditation/streak - Get meditation streak ─────────────────
  Future<Map<String, dynamic>> getMeditationStreak() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/meditation/streak',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 20. DELETE /api/meditation/sessions/:id - Delete session ───────────────
  Future<Map<String, dynamic>> deleteMeditationSession(int sessionId) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.delete(
        '/api/meditation/sessions/$sessionId',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 21. GET /api/meditation/leaderboard ────────────────────────────────────
  // type: total_duration | total_sessions | total_days | weekly | monthly | yearly
  Future<Map<String, dynamic>> getMeditationLeaderboard({
    String type = 'total_duration',
    int limit = 50,
    int? year,
    int? month,
    String? weekStart,
    bool myRank = false,
  }) async {
    try {
      final idToken = await _getIdToken();
      final headers = idToken != null ? {'Authorization': 'Bearer $idToken'} : <String, String>{};

      final response = await _client.get(
        '/api/meditation/leaderboard',
        queryParameters: {
          'type':    type,
          'limit':   limit.toString(),
          if (year       != null) 'year':       year.toString(),
          if (month      != null) 'month':      month.toString(),
          if (weekStart  != null) 'week_start': weekStart,
          if (myRank && idToken != null) 'my_rank': 'true',
        },
        options: Options(headers: headers.isNotEmpty ? headers : null),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── Generic GET method for authenticated requests ──────────────────────────
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    // Fast fail when offline — avoids waiting 10s for a timeout
    if (ConnectivityService().isOffline) {
      debugPrint('📵 Offline — skipping GET $path');
      return {'success': false, 'message': 'No internet connection'};
    }

    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        path,
        queryParameters: queryParameters,
        options: Options(
          headers: {'Authorization': 'Bearer $idToken'},
          responseType: ResponseType.json, // Ensure JSON response
        ),
      );

      // Handle response data type
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      } else if (response.data is String) {
        // Try to parse string as JSON
        try {
          final decoded = json.decode(response.data as String);
          if (decoded is Map<String, dynamic>) {
            return decoded;
          }
        } catch (e) {
          debugPrint('Failed to parse response as JSON: $e');
        }
      }
      
      // Fallback: wrap response in a map
      return {
        'success': false,
        'message': 'Invalid response format',
        'data': response.data,
      };
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── Generic POST method for authenticated requests ─────────────────────────
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> data,
  ) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        path,
        data: data,
        options: Options(
          headers: {'Authorization': 'Bearer $idToken'},
          responseType: ResponseType.json, // Ensure JSON response
        ),
      );

      // Handle response data type
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      } else if (response.data is String) {
        // Try to parse string as JSON
        try {
          final decoded = json.decode(response.data as String);
          if (decoded is Map<String, dynamic>) {
            return decoded;
          }
        } catch (e) {
          debugPrint('Failed to parse response as JSON: $e');
        }
      }
      
      // Fallback: wrap response in a map
      return {
        'success': false,
        'message': 'Invalid response format',
        'data': response.data,
      };
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  Map<String, dynamic> _handleError(DioException e) {
    debugPrint('*** DioException ***:');
    debugPrint('uri: ${e.requestOptions.uri}');
    debugPrint('DioException [${e.type}]: ${e.message}');
    if (e.error != null) {
      debugPrint('Error: ${e.error}');
    }
    
    if (e.response != null) {
      debugPrint('Response status: ${e.response!.statusCode}');
      debugPrint('Response data: ${e.response!.data}');
      
      final data = e.response!.data;
      if (data is Map<String, dynamic>) {
        return {
          'success': false,
          'message': data['message'] ?? 'Request failed',
          'error_code': data['error_code'],
        };
      }
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        debugPrint('❌ Connection timeout');
        return {
          'success': false,
          'message': 'Connection timeout. Please check your internet and try again.',
          'error_code': 'CONNECTION_TIMEOUT'
        };
      case DioExceptionType.sendTimeout:
        debugPrint('❌ Send timeout');
        return {
          'success': false,
          'message': 'Request timeout. Please try again.',
          'error_code': 'SEND_TIMEOUT'
        };
      case DioExceptionType.receiveTimeout:
        debugPrint('❌ Receive timeout');
        return {
          'success': false,
          'message': 'Server response timeout. Please try again.',
          'error_code': 'RECEIVE_TIMEOUT'
        };
      case DioExceptionType.connectionError:
        debugPrint('❌ Connection error');
        // Check if it's a DNS error
        if (e.message != null && e.message!.contains('Failed host lookup')) {
          return {
            'success': false,
            'message': 'Cannot connect to server. Please check:\n'
                      '1. Your internet connection is active\n'
                      '2. Try switching between WiFi and mobile data\n'
                      '3. Disable Private DNS in Android settings if enabled\n'
                      '4. Restart your device if the problem persists',
            'error_code': 'DNS_RESOLUTION_FAILED'
          };
        }
        return {
          'success': false,
          'message': 'Network error. Please check your internet connection.',
          'error_code': 'NETWORK_ERROR'
        };
      case DioExceptionType.badCertificate:
        debugPrint('❌ Bad certificate');
        return {
          'success': false,
          'message': 'SSL certificate error. Please try again.',
          'error_code': 'SSL_ERROR'
        };
      case DioExceptionType.badResponse:
        debugPrint('❌ Bad response: ${e.response?.statusCode}');
        return {
          'success': false,
          'message': 'Server error (${e.response?.statusCode}). Please try again later.',
          'error_code': 'SERVER_ERROR'
        };
      case DioExceptionType.cancel:
        debugPrint('❌ Request cancelled');
        return {
          'success': false,
          'message': 'Request cancelled.',
          'error_code': 'CANCELLED'
        };
      case DioExceptionType.unknown:
      default:
        debugPrint('❌ Unknown error: ${e.message}');
        // Check for DNS errors that come through as "unknown" type
        if (e.message != null && e.message!.contains('Failed host lookup')) {
          return {
            'success': false,
            'message': 'Cannot resolve server address. Please check:\n'
                      '1. Your internet connection is active\n'
                      '2. Try switching between WiFi and mobile data\n'
                      '3. Disable Private DNS in Android settings\n'
                      '4. Restart your device',
            'error_code': 'DNS_RESOLUTION_FAILED'
          };
        }
        return {
          'success': false,
          'message': 'Something went wrong. Please try again.',
          'error_code': 'UNKNOWN_ERROR'
        };
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MULTI-PROFILE SYSTEM APIs
  // ══════════════════════════════════════════════════════════════════════════

  // ── 21. GET /api/profiles/config - Get system configuration ───────────────
  Future<Map<String, dynamic>> getProfilesConfig() async {
    try {
      final response = await _client.get('/api/profiles/config');
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 22. GET /api/profiles - Get all profiles for current account ──────────
  Future<Map<String, dynamic>> getProfiles() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/profiles',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 23. POST /api/profiles - Create new profile ───────────────────────────
  Future<Map<String, dynamic>> createProfile({
    required String profileName,
    String? profileAvatar,
    String? dateOfBirth,
    String? gender,
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/profiles',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {
          'profileName': profileName,
          if (profileAvatar != null) 'profileAvatar': profileAvatar,
          if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
          if (gender != null) 'gender': gender,
        },
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 24. PUT /api/profiles/:profileUid - Update profile ────────────────────
  Future<Map<String, dynamic>> updateProfileById({
    required String profileUid,
    String? profileName,
    String? profileAvatar,
    String? dateOfBirth,
    String? gender,
  }) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.put(
        '/api/profiles/$profileUid',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {
          if (profileName != null) 'profileName': profileName,
          if (profileAvatar != null) 'profileAvatar': profileAvatar,
          if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
          if (gender != null) 'gender': gender,
        },
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 25. DELETE /api/profiles/:profileUid - Delete profile ─────────────────
  Future<Map<String, dynamic>> deleteProfile(String profileUid) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.delete(
        '/api/profiles/$profileUid',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 26. POST /api/profiles/:profileUid/switch - Switch profile ────────────
  Future<Map<String, dynamic>> switchProfile(String profileUid) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/profiles/$profileUid/switch',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 27. GET /api/profiles/sessions - Get active sessions ──────────────────
  Future<Map<String, dynamic>> getProfileSessions() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.get(
        '/api/profiles/sessions',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 28. DELETE /api/profiles/sessions/:sessionId - Logout session ─────────
  Future<Map<String, dynamic>> logoutSession(int sessionId) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.delete(
        '/api/profiles/sessions/$sessionId',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 29. POST /api/user/upload-profile-photo - Upload profile photo ────────
  Future<Map<String, dynamic>> uploadProfilePhoto(File imageFile) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      // Read file as bytes
      final bytes = await imageFile.readAsBytes();
      final filename = imageFile.path.split('/').last;

      // Create form data
      final formData = FormData.fromMap({
        'photo': MultipartFile.fromBytes(
          bytes,
          filename: filename,
          contentType: DioMediaType('image', filename.split('.').last),
        ),
      });

      final response = await _client.post(
        '/api/user/upload-profile-photo',
        data: formData,
        options: Options(
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'multipart/form-data',
          },
        ),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 30. DELETE /api/user/profile-photo - Delete profile photo ─────────────
  Future<Map<String, dynamic>> deleteProfilePhoto() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.delete(
        '/api/user/profile-photo',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 31. GET /api/quotes - Get all quotes ──────────────────────────────────
  Future<Map<String, dynamic>> getQuotes({bool forceRefresh = false}) async {
    // Check cache first (unless force refresh)
    if (!forceRefresh) {
      final cached = DataCacheService().get<Map<String, dynamic>>(CacheKeys.quotes);
      if (cached != null) {
        debugPrint('📦 Using cached quotes');
        return cached;
      }
    }

    try {
      final response = await _client.get(
        '/api/quotes',
        options: Options(
          headers: forceRefresh ? {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
          } : null,
        ),
      );

      final data = response.data as Map<String, dynamic>;
      
      // Cache the successful response
      if (data['success'] == true) {
        DataCacheService().set(CacheKeys.quotes, data, ttl: const Duration(minutes: 5));
      }

      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 32. POST /api/otp/send — Send OTP to mobile number ────────────────────
  Future<Map<String, dynamic>> sendOtp(String mobile) async {
    try {
      final response = await _client.post(
        '/api/otp/send',
        data: {'mobile': mobile},
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 33. POST /api/otp/resend — Resend OTP ──────────────────────────────────
  Future<Map<String, dynamic>> resendOtp(String mobile, {String retryType = 'text'}) async {
    try {
      final response = await _client.post(
        '/api/otp/resend',
        data: {'mobile': mobile, 'retry_type': retryType},
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 34. POST /api/otp/verify-code — Verify OTP code entered by user ────────
  // Sends mobile + otp to backend which verifies with MSG91 and returns access_token
  Future<Map<String, dynamic>> verifyOtpCode({
    required String mobile,
    required String otp,
  }) async {
    try {
      final response = await _client.post(
        '/api/otp/verify-code',
        data: {'mobile': mobile, 'otp': otp},
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 34. POST /api/otp/verify - Verify MSG91 access token ──────────────────
  // Called after the MSG91 OTP widget returns an access_token.
  // Backend verifies with MSG91 and returns { success, mobile }.
  Future<Map<String, dynamic>> verifyMsg91Token(String accessToken) async {
    try {
      final response = await _client.post(
        '/api/otp/verify',
        data: {'access_token': accessToken},
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 33. GET /api/notifications/push-status - Check push subscription ───────
  // Call this after login to verify the device is properly registered in OneSignal.
  Future<Map<String, dynamic>> checkPushStatus() async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }
      final response = await _client.get(
        '/api/notifications/push-status',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MULTI-LANGUAGE VIDEO SYSTEM APIs (V2)
  // ══════════════════════════════════════════════════════════════════════════

  // ── 34. POST /api/classes-v2/user/language - Set user's language preference ─
  Future<Map<String, dynamic>> setUserLanguage(String languageCode) async {
    try {
      final idToken = await _getIdToken();
      if (idToken == null) {
        return {'success': false, 'message': 'Not authenticated'};
      }

      final response = await _client.post(
        '/api/classes-v2/user/language',
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
        data: {'language': languageCode},
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }

  // ── 36. GET /api/kalpataru/experiences ────────────────────────────────────
  /// Returns a list of Kalpataru experience image URLs from the CDN folder.
  /// The backend reads the `sadhaks/kalpatharu_experience/` folder from R2 and returns
  /// the filenames so the client constructs the full CDN URLs dynamically.
  Future<Map<String, dynamic>> getKalpataruExperiences({
    bool forceRefresh = false,
  }) async {
    const cacheKey = 'kalpataru_experiences';
    if (!forceRefresh) {
      final cached =
          DataCacheService().get<Map<String, dynamic>>(cacheKey);
      if (cached != null) return cached;
    }

    if (ConnectivityService().isOffline) {
      return {
        'success': false,
        'message': 'No internet connection',
        'images': <String>[],
      };
    }

    try {
      final response = await _client.get('/api/kalpataru/experiences');
      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true) {
        DataCacheService()
            .set(cacheKey, data, ttl: const Duration(minutes: 10));
      }
      return data;
    } on DioException catch (e) {
      return _handleError(e);
    }
  }
}
