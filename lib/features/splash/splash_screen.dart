import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/sks_loader.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/api_service.dart';
import '../auth/auth_service.dart';
import '../auth/auth_state.dart';
import '../auth/user_model.dart';
import '../../core/services/image_preloader_service.dart';
import '../../core/services/asset_cache_service.dart';
import '../../core/services/asset_sync_service.dart';
import '../chat/services/chat_service.dart';
import '../../core/services/startup_futures.dart';
import '../../core/utils/startup_trace.dart';
import 'dart:developer' as developer;

// Checkpoint 32 (Requirement 14.7) — partially migrated to Design_Tokens,
// with TWO deliberately fixed background colours.
//
// `SplashScreen` is the app's brand launch screen, and it is the screen that
// takes over from the native (Android/iOS) splash. It now reads
// `DesignTokens.of(context)` for spacing, typography and the indicator/accent
// colour — the blanket "fixed-palette exception, does not read
// DesignTokens.of(context)" this comment used to declare no longer applies.
//
// What stays fixed is only the background: `#FFFFFF` in light and `#1A1512`
// in dark, hardcoded rather than taken from `colors.background`, because they
// must byte-match `flutter_native_splash.yaml`'s `color`/`color_dark`. Any
// other value (including the old white->beige->white gradient) shows as a
// colour jump the instant the native splash is removed, since no flat native
// splash colour can match a gradient.
//
// Geometry contract with the native splash: `Guruji_logo.JPG` at 150 logical
// px, screen-centred — `drawable-mdpi/splash.png` is 150x150 drawn with
// `android:gravity="center"`, and iOS `LaunchImage.png` is 150x150 with
// `contentMode="center"`. Hence the `Stack` below: the logo sits at
// `Alignment.center` and the loader/word/brand block is positioned BELOW its
// bottom edge, because a `Column` would push the logo off centre and make it
// jump at hand-off. The logo also gets no entry scale/fade for the same
// reason; only the block below it fades in.
//
// Accepted compromise: Android 12+ uses
// `windowSplashScreenAnimatedIcon` (`android/app/src/main/res/values-v31/
// styles.xml`), where the OS scales the drawable into its own circular icon
// mask. Exact size parity is not achievable from Flutter there, so on Android
// 12+ the logo stays centred but may shift apparent size slightly at
// hand-off. Legacy Android and iOS match exactly at 150.

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  bool _isLoading = true;

  // Guards against `_navigate` being invoked twice: once by the 15s
  // timeout's fallback path, and again later when `_performInitialization`
  // (which keeps running in the background after losing that race) finally
  // resolves and tries to navigate on its own.
  bool _hasNavigated = false;

  // Owns the 15s initialization-timeout Timer so it can be cancelled as
  // soon as `_initializeApp` settles (by either race branch) instead of
  // lingering for the full 15s doing nothing — and cancelled on dispose if
  // the widget is torn down before initialization settles.
  Timer? _initTimeoutTimer;

  @override
  void initState() {
    super.initState();
    // Only the block BELOW the logo fades in, over ~200ms. The logo itself is
    // not animated at all: the native splash hands over an already-visible,
    // centred, 150px logo, so any entry scale/fade on it reads as a jump.
    _controller = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );

    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeIn);

    _controller.forward();
    _initializeApp();
  }

  @override
  void dispose() {
    _initTimeoutTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SINGLE entry point for all navigation decisions.
  // This is the ONLY place that decides where to go after launch.
  // The login screen only shows the login UI — no auto-login logic there.
  //
  // SESSION PERSISTENCE RULE:
  // If AuthState has a cached user → the user IS logged in. Go home.
  // Never call the backend during splash just to "verify" — a network
  // hiccup would incorrectly log the user out. Trust the local cache.
  // The backend is only consulted on the very first login, not on every restart.
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _initializeApp() async {
    // Generous timeout — 15s is enough for slow devices + DNS.
    // On timeout: trust local cache if available, else go to login.
    //
    // Built from a cancellable Timer (rather than a bare `Future.delayed`)
    // so it can be cancelled the moment `_initializeApp` settles, instead of
    // continuing to tick down in the background for the rest of its 15s even
    // though the race was already decided. `Future.any` never cancels the
    // "losing" futures itself, so without this the timer would linger as a
    // dangling resource for up to 15s after initialization already finished.
    final timeoutCompleter = Completer<void>();
    _initTimeoutTimer = Timer(const Duration(seconds: 15), () {
      developer.log('⏰ Splash initialization timeout');
      if (!timeoutCompleter.isCompleted) {
        timeoutCompleter.completeError(
            TimeoutException('Splash initialization timed out'));
      }
    });

    try {
      developer.log('🚀 Splash: initializing...');
      await Future.any([
        _performInitialization(),
        timeoutCompleter.future,
      ]);
    } catch (e, st) {
      developer.log('❌ Splash error: $e\n$st');
      // On any error: check if we have a cached user before giving up.
      // This prevents a bad network from logging the user out.
      await _navigateWithCacheFallback();
    } finally {
      _initTimeoutTimer?.cancel();
    }
  }

  /// Last-resort navigation: use cached user if available, else login screen.
  Future<void> _navigateWithCacheFallback() async {
    try {
      final authState = AuthState();
      if (!authState.isInitialized) {
        await authState.initialize().timeout(const Duration(seconds: 2));
      }
      if (authState.user != null) {
        developer.log('🔒 Fallback: cached user found → going home');
        _navigate('/');
        return;
      }
    } catch (_) {}
    developer.log('🔒 Fallback: no cached user → going to login');
    _navigate('/login');
  }

  Future<void> _performInitialization() async {
    try {
      developer.log('📍 Step 1: Waiting for first frame...');
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      developer.log('✅ First frame rendered');

      // Hand off from the native (Android/iOS) branded splash to this
      // screen now that it has actually painted — removing it any earlier
      // (e.g. in main.dart right after runApp()) risks a blank frame if
      // this screen hasn't rendered yet; any later risks the native splash
      // visibly outliving this screen's own loading indicator.
      FlutterNativeSplash.remove();
      // Closes the frozen-native-splash window: everything between
      // StartupTrace.start() in main() and this mark is time the user spent
      // looking at a motionless logo.
      StartupTrace.mark('FlutterNativeSplash.remove', StartupTrace.elapsedMs);

      // Wait for localization with timeout
      developer.log('📍 Step 2: Checking localization...');
      final localizationTimeout = DateTime.now().add(const Duration(seconds: 3));
      while (!LocalizationService().isInitialized) {
        if (DateTime.now().isAfter(localizationTimeout)) {
          developer.log('⏰ Localization timeout - continuing anyway');
          break;
        }
        await Future.delayed(const Duration(milliseconds: 50));
        if (!mounted) return;
      }
      developer.log('✅ Localization ready');

      // Preload images in background — never blocks navigation
      _preloadImages();

      // ── Step 1: First-time language selection ────────────────────────────
      developer.log('📍 Step 3: Checking language selection...');
      final isLanguageSelected = await LocalizationService.isLanguageSelected();
      developer.log('🌐 Language selected: $isLanguageSelected');
      if (!isLanguageSelected) {
        developer.log('📱 First launch — navigating to language selection');
        _navigate('/language-selection');
        return;
      }

      // ── Step 2: Check local cache FIRST ──────────────────────────────────
      // This is the primary session check. If we have a cached user we are
      // logged in — no network call needed. This is what makes cold-restart
      // seamless even on slow/no network.
      developer.log('📍 Step 4: Checking cached user...');
      // AuthState().initialize() is kicked off in main() without being
      // awaited (it costs ~160ms and nothing in the first frame needs it), so
      // wait for that in-flight call instead of starting a second one. The
      // isInitialized fallback below still covers an entry point that never
      // ran it (tests), and initialize() is idempotent either way.
      await StartupFutures.auth;
      final authState = AuthState();
      if (!authState.isInitialized) {
        developer.log('🔄 Initializing AuthState...');
        await authState.initialize();
      }

      if (authState.user != null) {
        developer.log('✅ Cached user found: ${authState.user!.uid}');
        await _handleAuthenticatedUser(authState.user!);
        return;
      }
      developer.log('❌ No cached user found — checking Firebase...');

      // ── Step 3: No cached user — try Firebase silent restore ─────────────
      // This path only runs on first login after install, or after explicit logout.
      await _tryFirebaseRestore();
    } catch (e, st) {
      developer.log('❌ Error in _performInitialization: $e\n$st');
      // Final safety net: check cache before giving up
      await _navigateWithCacheFallback();
    }
  }

  /// Handle a user we know is authenticated (from local cache).
  /// Never makes a network call — pure local navigation decision.
  Future<void> _handleAuthenticatedUser(UserModel user) async {
    // Re-link OneSignal (no network, just registers the ID locally)
    if (!kIsWeb) {
      try {
        OneSignal.login(user.uid);
        if (OneSignal.Notifications.permission) {
          OneSignal.User.pushSubscription.optIn();
        }
        developer.log('✅ OneSignal re-linked for cached user ${user.uid}');
      } catch (e) {
        developer.log('⚠️ OneSignal re-link failed: $e');
      }
      // Fire-and-forget: CometChat's init is now deferred past the first
      // frame, and login() waits for it internally and returns false rather
      // than throwing — so awaiting it here would put a CometChat round-trip
      // (websocket handshake, no timeout in its chain) in front of the
      // navigation decision.
      ChatService().login(user.uid).then((bool ok) {
        developer.log(ok
            ? '✅ ChatService re-linked for cached user ${user.uid}'
            : '⚠️ ChatService login (cached restore) returned false');
      }).catchError((Object e) {
        developer.log('⚠️ ChatService login (cached restore) failed: $e');
      });
    }

    String destination;
    if (!user.isProfileComplete) {
      destination = '/profile-setup';
    } else {
      final hasPermission = await _checkNotificationPermission();
      destination = hasPermission ? '/' : '/notification-permission';
    }
    developer.log('🎯 Cached user → navigating to $destination');
    _navigate(destination);
  }

  /// Try to restore a Firebase session and complete backend login silently.
  /// This only runs when there is NO cached user (fresh install / after logout).
  Future<void> _tryFirebaseRestore() async {
    // Firebase.initializeApp() is kicked off in main() without being awaited,
    // and AuthService().currentUser below is a *synchronous* getter that
    // touches FirebaseAuth.instance — so this branch (and only this branch;
    // the cached-user path never reads Firebase) must wait for that future.
    await StartupFutures.firebase;

    User? firebaseUser;

    // Check Firebase's own cached session
    try {
      firebaseUser = AuthService().currentUser;
      developer.log('Firebase currentUser: ${firebaseUser?.email ?? "null"}');
    } catch (e) {
      developer.log('⚠️ Firebase not ready: $e');
    }

    // Web: check redirect result
    if (kIsWeb && firebaseUser == null) {
      try {
        final redirectResult = await AuthService()
            .getRedirectResult()
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
        if (redirectResult != null && redirectResult['success'] == true) {
          developer.log('🌐 Web redirect result — going to login to complete');
          _navigate('/login');
          return;
        }
      } catch (e) {
        developer.log('⚠️ Redirect check failed: $e');
      }
    }

    // Mobile: try lightweight Google silent sign-in
    if (!kIsWeb && firebaseUser == null) {
      try {
        developer.log('📍 Attempting lightweight Google sign-in...');
        firebaseUser = await AuthService()
            .attemptSilentSignIn()
            .timeout(const Duration(seconds: 5), onTimeout: () {
              developer.log('⏰ Silent sign-in timeout');
              return null;
            });
        developer.log(firebaseUser != null
            ? '✅ Silent sign-in: ${firebaseUser.email}'
            : '❌ Silent sign-in: no session');
      } catch (e) {
        developer.log('⚠️ Silent sign-in failed: $e');
      }
    }

    if (firebaseUser == null) {
      developer.log('👤 No Firebase session → login screen');
      _navigate('/login');
      return;
    }

    // Firebase has a session — must be Google for silent backend login
    final isGoogle =
        firebaseUser.providerData.any((p) => p.providerId == 'google.com');
    if (!isGoogle) {
      developer.log('📱 Non-Google Firebase session → login screen');
      _navigate('/login');
      return;
    }

    // Complete backend login silently
    await _completeSilentGoogleLogin(firebaseUser);
  }

  /// Silently completes the backend login for a Firebase Google user.
  /// Only called when there is NO cached user (fresh install / after logout).
  ///
  /// If the backend call fails (timeout, server error, no network), we do NOT
  /// send the user to the login screen — we simply save what we know from
  /// Firebase locally and navigate home. The next API call with a valid
  /// Firebase token will re-establish the full session transparently.
  Future<void> _completeSilentGoogleLogin(User firebaseUser) async {
    try {
      // Fetch Firebase token — try cached first, then force-refresh
      String? idToken;
      for (int i = 0; i < 2; i++) {
        try {
          idToken = await firebaseUser
              .getIdToken(i > 0) // false on first attempt, true on retry
              .timeout(const Duration(seconds: 5));
          if (idToken != null && idToken.isNotEmpty) break;
        } catch (e) {
          developer.log('⚠️ Token attempt $i failed: $e');
        }
        if (i == 0) await Future.delayed(const Duration(milliseconds: 300));
      }

      if (idToken == null || idToken.isEmpty) {
        developer.log('❌ Could not get Firebase token — going to login');
        _navigate('/login');
        return;
      }

      final email = firebaseUser.email ?? '';
      if (email.isEmpty) {
        developer.log('❌ No email on Firebase user — going to login');
        _navigate('/login');
        return;
      }

      // Attempt backend login with a generous timeout
      Map<String, dynamic>? result;
      try {
        result = await ApiService().loginWithGoogle(
          mobile: firebaseUser.phoneNumber ?? email,
          email: email,
          name: firebaseUser.displayName,
          photo: firebaseUser.photoURL,
          idToken: idToken,
        ).timeout(const Duration(seconds: 10));
      } catch (e) {
        developer.log('⚠️ Backend login failed/timed out: $e');
        // Backend unavailable — build a minimal user from Firebase data
        // so the user can still use the app. Session will be fully restored
        // on the next successful API call.
        result = null;
      }

      UserModel user;
      if (result != null && result['success'] == true) {
        user = UserModel.fromJson(result['user'] as Map<String, dynamic>);
        developer.log('✅ Backend login success for ${user.uid}');
      } else {
        // Backend rejected OR unavailable — create user from Firebase data.
        // This ensures the user is never stuck on the login screen just because
        // of a transient server/network issue.
        developer.log('⚠️ Backend unavailable — using Firebase identity as fallback');
        user = UserModel(
          uid: firebaseUser.uid,
          mobile: firebaseUser.phoneNumber ?? '',
          email: email,
          name: firebaseUser.displayName ?? '',
          photo: firebaseUser.photoURL ?? '',
          authProvider: 'google',
          isProfileComplete: false, // will be confirmed on next API call
        );
      }

      await AuthState().setUser(user);

      if (!kIsWeb) {
        try {
          OneSignal.login(user.uid);
          if (OneSignal.Notifications.permission) {
            OneSignal.User.pushSubscription.optIn();
          }
        } catch (e) {
          developer.log('⚠️ OneSignal login failed: $e');
        }
        // Fire-and-forget, for the same reason as the cached-user path above.
        ChatService().login(user.uid).catchError((Object e) {
          developer.log('⚠️ ChatService login (silent Google restore) failed: $e');
          return false;
        });
      }

      String destination;
      if (!user.isProfileComplete) {
        // If profile completeness is unknown (fallback user), go to home and
        // let the profile screen handle the incomplete state.
        destination = (result != null && result['success'] == true)
            ? '/profile-setup'
            : '/';
      } else {
        final hasPermission = await _checkNotificationPermission();
        destination = hasPermission ? '/' : '/notification-permission';
      }

      developer.log('✅ Silent login complete → $destination');
      _navigate(destination);
    } catch (e) {
      developer.log('❌ Silent login error: $e');
      // Last resort: if we have a cached user, go home; otherwise login
      await _navigateWithCacheFallback();
    }
  }

  void _navigate(String path) {
    developer.log('🚀 _navigate called with path: $path, mounted: $mounted');
    if (!mounted) {
      developer.log('⚠️ Cannot navigate - widget not mounted');
      return;
    }
    if (_hasNavigated) {
      // Already navigated once — this happens when the 15s timeout's
      // cache-fallback path fires _navigate, and _performInitialization
      // (which is still running in the background after losing that race)
      // later tries to navigate again on its own. Only the first decision
      // should ever take effect.
      developer.log('⚠️ Cannot navigate - already navigated once, ignoring $path');
      return;
    }
    _hasNavigated = true;

    try {
      developer.log('🎯 Setting _isLoading = false');
      setState(() => _isLoading = false);
      
      developer.log('🎯 Calling context.go($path)');
      context.go(path);
      developer.log('✅ Navigation initiated to: $path');
    } catch (e, st) {
      developer.log('❌ Navigation error: $e\n$st');
    }
  }

  Future<void> _preloadImages() async {
    try {
      // 1. Warm local asset icons first — these are the ones that flicker.
      //    Uses the mounted splash context which is guaranteed live here.
      await AssetCacheService().warmWithContext(context);
    } catch (_) {}
    try {
      // 2. Warm remote CDN images (non-blocking, best-effort).
      await ImagePreloaderService()
          .preloadCriticalImages(context)
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
    // 3. Schedule the full bulk sync (all images + all audio) — does not
    //    block splash navigation, matches the two calls above's existing
    //    non-blocking pattern. Not awaited, not inside the 3s timeout, and
    //    not part of _performInitialization's/_navigate's navigation-
    //    deciding await chain.
    AssetSyncService().syncInBackground();
  }

  /// Check if notification permission is granted (without prompting).
  /// Uses permission_handler to query the OS directly — always accurate,
  /// no SDK sync delay needed.
  ///
  /// Returns true if:
  ///   - Permission is granted by the OS, OR
  ///   - User has already seen the permission screen (to avoid showing it on every restart)
  Future<bool> _checkNotificationPermission() async {
    if (kIsWeb) return true;
    try {
      final status = await Permission.notification.status;
      final granted = status.isGranted;

      // Keep the persisted flag in sync with the live OS state
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('notification_permission_granted', granted);

      developer.log('✅ Notification permission (OS direct): $granted');

      if (granted) return true;

      // Not granted — check if the user has already seen (and skipped) this screen.
      // If they've seen it, don't redirect them there again on every cold restart.
      final alreadySeen = prefs.getBool('notification_permission_seen') ?? false;
      if (alreadySeen) {
        developer.log('ℹ️ Notification permission screen already seen — skipping');
        return true;
      }

      return false;
    } catch (e) {
      developer.log('⚠️ Error checking notification permission: $e');
      return true; // Assume granted on error — don't block users
    }
  }

  /// Side of the logo, in logical pixels — the native splash's geometry (see
  /// the header comment). Do not change one without the other.
  static const double _logoSize = 150;

  /// Translated [key], or [fallback] when localization is not ready yet.
  ///
  /// This screen can paint before `LocalizationService.initialize()` lands
  /// (it is bounded at 1s in `main()`), and `translate()` returns the key
  /// itself on a miss — the same guard `sksBrandWord()` applies to the
  /// 'Sivoham' word, so the brand lines can never show a raw key either.
  String _tr(String key, String fallback) {
    final String value = LocalizationService().translate(key);
    if (value.isEmpty || value == key) return fallback;
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final DesignTokens tokens = DesignTokens.of(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    // The one deliberate hardcoded pair: must byte-match
    // flutter_native_splash.yaml's color (#FFFFFF) / color_dark (#1A1512).
    final Color background =
        isDark ? AppColorTokens.dark.background : AppTheme.white;

    return Scaffold(
      backgroundColor: background,
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // Top edge of the below-logo block = the logo's bottom edge in the
          // centred layout, plus one spacing step. Clamped so a viewport
          // shorter than the logo itself cannot produce a negative height for
          // the bottom-constrained Positioned below.
          final double blockTop =
              ((constraints.maxHeight + _logoSize) / 2 + tokens.spacing[3])
                  .clamp(0.0, constraints.maxHeight);
          return Stack(
            children: [
              // The logo, exactly where the native splash left it.
              Center(
                child: Image(
                  image: kSksLogoImage,
                  width: _logoSize,
                  height: _logoSize,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.beige,
                    ),
                    child: Icon(Icons.person,
                        size: 80, color: AppTheme.primary),
                  ),
                ),
              ),

              // Directly below it: the animated indicator, the word
              // 'Sivoham', then the brand lines.
              //
              // `bottom: 0` bounds the block's height and the FittedBox
              // scales it down if it does not fit: unbounded (as it was) the
              // Column is laid out with infinite height inside a Stack that
              // clips with Clip.hardEdge, so at a 2x accessibility text scale
              // on a short screen the last brand line was silently cut off.
              // `scaleDown` is a no-op at every size that already fits, so
              // the default-scale layout is pixel-identical; the inner
              // SizedBox keeps the full screen width (a FittedBox lays its
              // child out unconstrained, which would stop the brand lines
              // from wrapping).
              Positioned(
                top: blockTop,
                left: 0,
                right: 0,
                bottom: 0,
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: constraints.maxWidth,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SivohamBrandLoader(done: !_isLoading),
                          SizedBox(height: tokens.spacing[3]),
                          Text(
                            _tr('splash_title', 'Moksha Guru'),
                            textAlign: TextAlign.center,
                            style: tokens.typography.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color:
                                  tokens.colors.primary.withValues(alpha: 0.8),
                              letterSpacing: 1.5,
                            ),
                          ),
                          SizedBox(height: tokens.spacing[1]),
                          Text(
                            _tr('splash_subtitle', 'Sri Jeeveswara Yogi'),
                            textAlign: TextAlign.center,
                            style: tokens.typography.h1.copyWith(
                              color: tokens.colors.primary,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
