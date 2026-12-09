import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, kDebugMode, LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:audio_service/audio_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'dart:developer' as developer;
import 'core/theme/app_theme.dart';
import 'core/theme/theme_manager.dart';
import 'core/icons/app_icon_registry_init.dart';
import 'core/router.dart';
import 'core/services/audio_handler.dart';
import 'core/services/api_service.dart';
import 'core/services/onesignal_service.dart';
import 'core/services/notification_storage_service.dart';
import 'core/services/localization_service.dart';
import 'core/services/enhanced_audio_player_service.dart';
import 'core/services/version_migration_service.dart';
import 'core/services/secure_storage_service.dart';
import 'core/providers/audio_provider.dart';
import 'core/constants/app_env.dart';
import 'core/utils/environment_checker.dart';
import 'features/auth/auth_state.dart';
import 'features/chat/services/chat_service.dart';
import 'core/services/connectivity_service.dart';
import 'core/services/reminder_notification_service.dart';
import 'core/repositories/reminder_repository.dart';
import 'core/services/asset_cache_service.dart';
import 'firebase_options.dart';

/// Safe wrapper: run [fn] and swallow any exception, logging with [label].
Future<void> _safe(String label, Future<void> Function() fn) async {
  try {
    await fn();
    developer.log('✅ $label');
  } catch (e, st) {
    developer.log('❌ $label failed: $e', stackTrace: st);
  }
}

void main() async {
  // Always guaranteed first — required before any Flutter plugin call.
  final WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();

  // Keeps the native (Android/iOS) branded splash screen — configured via
  // flutter_native_splash.yaml, showing Guruji_logo.JPG — on screen past
  // Flutter's first frame, instead of Flutter painting a blank white frame
  // the instant it takes over from the native splash. Removed in
  // splash_screen.dart once that screen (the app's own branded splash,
  // which carries its own loading indicator) has rendered its first frame,
  // so there is no gap between the native and Flutter splashes.
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  // UI Modernization task 21.1 (Requirement 7.2): the App's typeface loads
  // only from the bundled `assets/fonts/google_fonts/` files — never via a
  // runtime network fetch. Disabling `allowRuntimeFetching` makes
  // `google_fonts` throw instead of silently falling back to HTTP if a
  // bundled font file is ever missing from a build; see
  // `theme_manager.dart`'s font-bundling comments for how that in turn
  // produces the Requirement 7.6 platform-default-font fallback.
  GoogleFonts.config.allowRuntimeFetching = false;

  // Register the bundled "Inter" typeface's SIL Open Font License so it
  // appears on the App's licenses page, per google_fonts' bundling
  // guidance.
  LicenseRegistry.addLicense(() async* {
    final String license =
        await rootBundle.loadString('assets/fonts/google_fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(<String>['google_fonts'], license);
  });

  // Register the approved Icon_System entries (task 13.1) before any
  // screen using AppIcon/AppIconButton is built.
  initializeAppIconRegistry();

  // Expand ImageCache limits BEFORE any image is loaded so icons are
  // never evicted by CDN images loaded later.
  AssetCacheService.configureCacheLimits();

  developer.log('========================================');
  developer.log('🚀 APP STARTING');
  developer.log('========================================');

  try {
    await _runInitialization();
  } catch (e, st) {
    // This should never happen because _runInitialization swallows all errors,
    // but as an absolute last resort we still launch the app.
    developer.log('💥 CRITICAL: initialization threw: $e', stackTrace: st);
  }

  runApp(const SpiritualApp());

  // ── Deferred post-runApp work ────────────────────────────────────────────
  // These fire after the first frame is rendered — never block startup.
  Future.microtask(() async {
    // Precache all local asset icons/images immediately after first frame.
    // This runs in the background while the splash screen is visible so
    // icons are always warm by the time the user reaches the home page.
    AssetCacheService().scheduleWarmup();

    // Started, not awaited: AudioProvider.initialize() retries failed asset
    // downloads and has been observed taking minutes, and the reminder pass
    // below is what puts the OS alarms back on the user's current wall clock
    // after travel, a reboot or an upgrade. Queueing the alarms behind the
    // audio warm-up left a device that changed timezone firing at the old
    // one until the warm-up finished or the user backgrounded the app. It is
    // still awaited before the OneSignal re-link, so nothing else moves.
    final audioWarmup =
        _safe('AudioProvider (deferred)', () => AudioProvider().initialize());

    // Pending alarms do not survive an app upgrade, so re-apply the OS
    // schedule from the locally stored reminders. Still deferred past
    // runApp: one zonedSchedule per reminder-day must never sit on the
    // launch path, and the plugin's iOS init must not run before the app's
    // own /notification-permission onboarding and OneSignal — see
    // ReminderNotificationService.initialize(), which requests nothing.
    await _safe('ReminderSchedules (deferred)', () async {
      // initialize() points tz.local at the device's own zone, so this pass
      // re-creates every alarm under it — that is what migrates a user off
      // the build that hardcoded Asia/Kolkata, and what records the zone a
      // later resume compares against (ReminderRepository.reconcileTimezone).
      await ReminderNotificationService().initialize();
      await ReminderRepository().rescheduleAllFromStorage();
    });

    await audioWarmup;

    if (!kIsWeb) {
      await _safe('OneSignal post-runApp re-link', () async {
        final auth = AuthState();
        if (auth.user != null) {
          OneSignal.login(auth.user!.uid);
          if (OneSignal.Notifications.permission) {
            OneSignal.User.pushSubscription.optIn();
          }
        }
      });
    }
  });
}

/// All initialization logic lives here so that a rethrow in any step doesn't
/// bypass `runApp()`. Every step uses `_safe()` or has its own try-catch.
Future<void> _runInitialization() async {
  // ── 1. Environment check (synchronous, never throws) ──────────────────────
  try {
    EnvironmentChecker.checkEnvironment();
    if (!EnvironmentChecker.isConfigured()) {
      developer.log('⚠️ WARNING: Environment not fully configured');
    }
  } catch (_) {}

  // ── 2. Version migration — must run before any cache is read ─────────────
  await _safe('VersionMigration', () => VersionMigrationService.instance.initialize());

  // ── 3. Firebase — CRITICAL. Without it auth and notifications won't work,
  //    but we still launch the app so the user sees something useful.  ────────
  bool firebaseOk = false;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    firebaseOk = true;
    developer.log('✅ Firebase initialized');
  } catch (e) {
    developer.log('❌ Firebase FAILED: $e — app will launch without auth');
  }

  // ── 4. SecureStorageService — must come before ApiService (token fallback) ─
  await _safe('SecureStorageService', () async => SecureStorageService().initialize());

  // ── 5. ApiService — must come before Localization (lang backend sync) ──────
  await _safe('ApiService', () async => ApiService().initialize());

  // ── 6. Parallel non-critical services ─────────────────────────────────────
  await Future.wait([
    _safe('NotificationStorage', () => NotificationStorageService().initialize()),
    _safe('ConnectivityService', () => ConnectivityService().initialize()),
  ]);

  // ── 7. Localization — must complete before runApp so tr() works ───────────
  await _safe('LocalizationService', () => LocalizationService().initialize());

  // ── 8. AuthState — must complete before splash routing decisions ──────────
  await _safe('AuthState', () => AuthState().initialize());

  // ── 9. AudioService — guard against warm-restart double-init ─────────────
  await _safe('AudioService', () async {
    if (!MyAudioHandler.isServiceRunning) {
      await AudioService.init(
        builder: () => MyAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.spiritual.app.channel.audio',
          androidNotificationChannelName: 'SKS Audio',
          androidNotificationChannelDescription: 'SKS Audio Playback',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: true,
        ),
      );
      MyAudioHandler.isServiceRunning = true;
    } else {
      developer.log('ℹ️ AudioService already running');
    }
  });

  // ── 10. Enhanced Audio Player — re-initializes safely on warm restart ─────
  await _safe('EnhancedAudioPlayerService',
      () => EnhancedAudioPlayerService().initialize());

  // ── 11. System UI ─────────────────────────────────────────────────────────
  _safe('SystemChrome', () async {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppTheme.white,
      systemNavigationBarIconBrightness: Brightness.dark,
      // Android 15+ (targetSdk 36) ignores systemNavigationBarColor and
      // forces edge-to-edge, which otherwise makes the OS paint its own
      // translucent contrast scrim over the real nav-bar inset — showing
      // as a cream Scaffold-background-colored strip below our white
      // footer under 3-button navigation. This is the one Flutter-level
      // switch (per flutter/engine PlatformPlugin's own edge-to-edge
      // comment) that actually turns that scrim off on every Android
      // version/nav mode, unlike the native WindowCompat call alone.
      systemNavigationBarContrastEnforced: false,
    ));
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  });

  // ── 12. OneSignal ─────────────────────────────────────────────────────────
  if (!kIsWeb && firebaseOk) {
    await _safe('OneSignal', () async {
      OneSignal.Debug.setLogLevel(OSLogLevel.verbose);
      OneSignal.initialize(AppEnv.oneSignalAppId);

      final svc = OneSignalService();
      svc.setupNotificationHandlers();
      svc.markInitialized();

      final permitted = OneSignal.Notifications.permission;
      developer.log('🔔 Notification permission on startup: $permitted');

      final auth = AuthState();
      if (auth.user != null) {
        OneSignal.login(auth.user!.uid);
        if (permitted) OneSignal.User.pushSubscription.optIn();
      }

      svc.onNavigateToNotification = (id) {
        appRouter.push('/notifications/$id');
      };
    });
  }

  // ── 12b. CometChat ────────────────────────────────────────────────────────
  // No firebaseOk guard here (unlike OneSignal's step 12): CometChatUIKit.init
  // only needs the three static AppEnv credentials, not a Firebase-derived
  // value — the Firebase-derived login call happens later, at the three
  // ChatService.login() call sites, each already gated on a signed-in user.
  if (!kIsWeb) {
    await _safe('CometChat', () => ChatService().init());
  }

  // ── 13. Flutter error handler ─────────────────────────────────────────────
  FlutterError.onError = (FlutterErrorDetails details) {
    developer.log('Flutter Error: ${details.exception}',
        name: 'FlutterError',
        error: details.exception,
        stackTrace: details.stack);
  };

  developer.log('✅ All initialization complete — launching app');
}

// ── App Widget ────────────────────────────────────────────────────────────────

class SpiritualApp extends StatefulWidget {
  const SpiritualApp({super.key});

  @override
  State<SpiritualApp> createState() => _SpiritualAppState();
}

class _SpiritualAppState extends State<SpiritualApp>
    with WidgetsBindingObserver {
  final LocalizationService _locSvc = LocalizationService();

  // Task 19.5 (Requirement 14.5): the single ThemeManager instance driving
  // `MaterialApp.router`'s `theme`/`darkTheme`/`themeMode` for the entire
  // app lifetime. Held here rather than re-created per build, following the
  // same singleton-field-on-the-root-State convention already used for
  // `_locSvc` above.
  final ThemeManager _themeManager = ThemeManager();

  /// Guards against overlapping timezone reconciliations — resume can fire
  /// again while the previous cancel-and-reschedule pass is still running.
  bool _reconcilingZone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Seed ThemeManager with the device's current system brightness before
    // the first build, then restore any persisted explicit preference.
    // Both paths call notifyListeners(), which _onThemeChanged below turns
    // into a setState — safe even before the listener is attached, since a
    // notify with no listeners is a no-op.
    _themeManager.onSystemBrightnessChanged(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
    _themeManager.addListener(_onThemeChanged);
    _themeManager.loadPersistedPreference();

    _locSvc.addListener(_onLocaleChanged);
    // If translations weren't ready during main() (e.g. rootBundle wasn't
    // ready on very first frame), retry now — the widget tree is live.
    if (!_locSvc.isInitialized || _locSvc.currentLocale.languageCode == 'en') {
      _locSvc.initialize().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _themeManager.removeListener(_onThemeChanged);
    _locSvc.removeListener(_onLocaleChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) return;
    if (kIsWeb || _reconcilingZone) return;

    // A reminder time is a floating local wall clock, but the OS keeps
    // repeating a scheduled alarm in the zone it was created under. Crossing
    // a timezone does not restart the app, so re-check on resume and
    // reschedule only when the zone actually differs.
    _reconcilingZone = true;
    ReminderRepository()
        .reconcileTimezone()
        .whenComplete(() => _reconcilingZone = false);
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    // Requirement 14.4: propagate a system theme-change notification to
    // ThemeManager so a `system`-following preference switches palettes
    // promptly (ThemeManager notifies listeners synchronously, well within
    // the 1-second budget).
    _themeManager.onSystemBrightnessChanged(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  /// Maps [ThemeManager.preference] onto the [ThemeMode] `MaterialApp`
  /// understands, so Flutter's own light/dark resolution for `theme:`/
  /// `darkTheme:` stays in lockstep with [ThemeManager.resolvedBrightness]
  /// (used below for the status bar/navigation bar overlay style).
  ThemeMode get _themeMode {
    switch (_themeManager.preference) {
      case ThemePreference.light:
        return ThemeMode.light;
      case ThemePreference.dark:
        return ThemeMode.dark;
      case ThemePreference.system:
        return ThemeMode.system;
    }
  }

  /// The status bar / navigation bar overlay style matching [brightness],
  /// sourced from the corresponding [ThemeManager] palette's
  /// `scaffoldBackgroundColor` rather than a literal color.
  SystemUiOverlayStyle _overlayStyleFor(Brightness brightness) {
    final ThemeData palette =
        brightness == Brightness.dark ? _themeManager.dark : _themeManager.light;
    // Android (`statusBarIconBrightness`/`systemNavigationBarIconBrightness`)
    // wants the *icon's* brightness — the inverse of the background.
    final Brightness iconBrightness =
        brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: iconBrightness,
      // iOS (`statusBarBrightness`) wants the *background's* brightness.
      statusBarBrightness: brightness,
      systemNavigationBarColor: palette.scaffoldBackgroundColor,
      systemNavigationBarIconBrightness: iconBrightness,
      systemNavigationBarDividerColor: Colors.transparent,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SKS',
      debugShowCheckedModeBanner: false,
      theme: _themeManager.light,
      darkTheme: _themeManager.dark,
      themeMode: _themeMode,
      // Task 19.6 (Requirement 14.6): `MaterialApp`'s default
      // `themeAnimationDuration` (`kThemeAnimationDuration`, 200ms) wraps
      // descendants in an `AnimatedTheme` that smoothly lerps between the
      // old and new `ThemeData` over that duration — meaning `Theme.of
      // (context)` would keep returning an in-between, neither-old-nor-new
      // `ColorScheme` for up to 200ms after a theme change, missing the
      // 100ms budget and defeating the "no intermediate mixed-theme frame"
      // guarantee this task verifies (an open dialog, rendered through a
      // separate `Overlay` route, is not guaranteed to share the exact same
      // animation clock as the main content's `AnimatedTheme`, which could
      // let the two drift out of sync mid-transition). Setting this to
      // zero makes the switch instantaneous: the very next frame after
      // `ThemeManager.notifyListeners()` already shows every widget's final
      // new-theme color, with nothing to lerp, which is what
      // `test/core/theme/atomic_theme_application_test.dart` verifies.
      themeAnimationDuration: Duration.zero,
      locale: _locSvc.currentLocale,
      supportedLocales: LocalizationService.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: appRouter,
      showPerformanceOverlay: false,
      checkerboardRasterCacheImages: false,
      checkerboardOffscreenLayers: false,
      builder: (context, child) {
        // In debug mode show a readable error widget instead of red screen
        if (kDebugMode) {
          ErrorWidget.builder = (FlutterErrorDetails details) {
            developer.log('Widget Error: ${details.exception}');
            return Material(
              child: Container(
                color: Colors.white,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error_outline,
                            color: AppTheme.saffron, size: 60),
                        const SizedBox(height: 20),
                        const Text('Something went wrong',
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPrimary)),
                        const SizedBox(height: 10),
                        Text('${details.exception}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.red),
                            textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ),
              ),
            );
          };
        }
        if (child == null) return Container(color: Colors.white);
        // Task 19.5 (Requirement 14.5): keep the status bar / navigation
        // bar colors in sync with the active theme. AnnotatedRegion applies
        // its value on every build — including the rebuild triggered by
        // ThemeManager's notifyListeners() on a theme change — so the
        // overlay style updates on the very next frame, well within the
        // 100ms budget.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: _overlayStyleFor(_themeManager.resolvedBrightness),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.of(context).textScaler.clamp(
                    minScaleFactor: 0.85,
                    maxScaleFactor: 2.0,
                  ),
            ),
            child: child,
          ),
        );
      },
    );
  }
}
