import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, kDebugMode, LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'dart:developer' as developer;
import 'core/theme/app_theme.dart';
import 'core/theme/system_overlay.dart';
import 'core/theme/theme_manager.dart';
import 'core/icons/app_icon_registry_init.dart';
import 'core/router.dart';
import 'core/services/api_service.dart';
import 'core/services/audio_bootstrap.dart';
import 'core/services/onesignal_service.dart';
import 'core/services/notification_storage_service.dart';
import 'core/services/localization_service.dart';
import 'core/services/startup_futures.dart';
import 'core/services/version_migration_service.dart';
import 'core/services/secure_storage_service.dart';
import 'core/providers/audio_provider.dart';
import 'core/constants/app_env.dart';
import 'core/utils/environment_checker.dart';
import 'core/utils/startup_trace.dart';
import 'core/widgets/sks_loader.dart';
import 'features/auth/auth_state.dart';
import 'features/chat/services/chat_service.dart';
import 'core/services/connectivity_service.dart';
import 'core/services/reminder_notification_service.dart';
import 'core/repositories/reminder_repository.dart';
import 'core/services/asset_cache_service.dart';
import 'firebase_options.dart';

/// Safe wrapper: run [fn] and swallow any exception, logging with [label].
/// Also times [fn] and reports it to [StartupTrace], so every initializer
/// contributes one `[startup]` line and one timeline span.
Future<void> _safe(String label, Future<void> Function() fn) async {
  final developer.TimelineTask? span = StartupTrace.beginSpan(label);
  final Stopwatch sw = Stopwatch()..start();
  try {
    await fn();
    developer.log('✅ $label');
  } catch (e, st) {
    developer.log('❌ $label failed: $e', stackTrace: st);
  } finally {
    StartupTrace.mark(label, sw.elapsedMilliseconds, span);
  }
}

/// The single [ThemeManager] driving `MaterialApp.router`'s `theme`/
/// `darkTheme`/`themeMode` for the entire app lifetime (Requirement 14.5).
///
/// Top-level rather than a field on `_SpiritualAppState`, following the same
/// singleton-by-convention shape as [appRouter], because both `main()`'s
/// pre-`runApp` restore step and `ThemeSettingsPage` need to reach it and
/// this app has no provider package.
final ThemeManager themeManager = ThemeManager();

void main() async {
  // First statement: everything after this is measured against it, because
  // the whole pre-runApp window is time the user stares at the frozen native
  // splash (see StartupTrace's doc comment).
  StartupTrace.start();

  // Always guaranteed first — required before any Flutter plugin call.
  final WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  StartupTrace.mark('WidgetsFlutterBinding.ensureInitialized', StartupTrace.elapsedMs);

  // Error handler second (it used to be the *last* initialization step), so
  // anything that fails during the rest of startup is actually logged.
  FlutterError.onError = (FlutterErrorDetails details) {
    developer.log('Flutter Error: ${details.exception}',
        name: 'FlutterError',
        error: details.exception,
        stackTrace: details.stack);
  };

  // Keeps the native (Android/iOS) branded splash screen — configured via
  // flutter_native_splash.yaml, showing Guruji_logo.JPG — on screen past
  // Flutter's first frame, instead of Flutter painting a blank white frame
  // the instant it takes over from the native splash. Removed in
  // splash_screen.dart once that screen (the app's own branded splash,
  // which carries its own loading indicator) has rendered its first frame,
  // so there is no gap between the native and Flutter splashes.
  int t0 = StartupTrace.elapsedMs;
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  StartupTrace.mark('FlutterNativeSplash.preserve', StartupTrace.elapsedMs - t0);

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
  t0 = StartupTrace.elapsedMs;
  initializeAppIconRegistry();
  StartupTrace.mark('initializeAppIconRegistry', StartupTrace.elapsedMs - t0);

  // Expand ImageCache limits BEFORE any image is loaded so icons are
  // never evicted by CDN images loaded later.
  t0 = StartupTrace.elapsedMs;
  AssetCacheService.configureCacheLimits();
  StartupTrace.mark('AssetCacheService.configureCacheLimits',
      StartupTrace.elapsedMs - t0);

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

  StartupTrace.mark('pre-runApp (main() -> runApp)', StartupTrace.elapsedMs);
  StartupTrace.summary();

  runApp(const SpiritualApp());

  // ── Deferred work: everything that does not shape the first frame ────────
  // One post-frame callback, running sequentially inside. Until this fires
  // the user is looking at the Flutter splash *with its animated loader*,
  // not at the frozen native bitmap, so time spent here no longer reads as
  // "the app is hung". Ordering inside is deliberate — see the comments.
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    // Precache all local asset icons/images immediately after first frame.
    // This runs in the background while the splash screen is visible so
    // icons are always warm by the time the user reaches the home page.
    AssetCacheService().scheduleWarmup();

    // Version migration — 806ms on a profile cold start (the single biggest
    // item in the old pre-runApp chain), so it is kicked off here instead of
    // being awaited before runApp(). Not awaited on this line: the steps
    // below that read nothing prefs-cache-backed keep running while it works.
    // The one in this callback that does read it — AudioProvider, through the
    // repositories' DataCacheService/PersistentCacheService reads — awaits
    // `migrationReady` further down, and screen-side readers await
    // `VersionMigrationService.ready` themselves (see
    // DataCacheService.getWithDiskFallback).
    final Future<void> migrationReady = _safe(
        'VersionMigration (deferred)', () => VersionMigrationService.ready);

    await _safe('NotificationStorage (deferred)',
        () => NotificationStorageService().initialize());

    // ConnectivityService is intentionally left without a consumer guard:
    // `_isOnline` defaults to true — the same optimistic value every consumer
    // (offline_banner, api_service, learnings_page) saw before this call
    // completed when it ran in main() — and it is a ChangeNotifier, so they
    // rebuild with the real value the moment it lands.
    await _safe('ConnectivityService (deferred)',
        () => ConnectivityService().initialize());

    // OneSignal keeps its firebaseOk gate, which now means "the Firebase
    // future kicked off before runApp() completed without error".
    await StartupFutures.firebase;
    if (!kIsWeb && StartupFutures.firebaseOk) {
      await _safe('OneSignal (deferred)', () async {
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

    // CometChat: NOT awaited. `CometChatUIKit.init` opens a websocket with
    // autoEstablishSocketConnection = true and has no timeout anywhere in its
    // chain, so on a bad network it can hang for tens of seconds. Nothing at
    // launch needs it: conversations_screen.dart awaits ChatService().init()
    // itself, and ChatService.login() waits for init internally.
    if (!kIsWeb) {
      _safe('CometChat (deferred)', () => ChatService().init());
    }

    // Audio stack: NOT awaited. Nothing plays at launch, and the playback
    // entry points await AudioBootstrap.ensureStarted() themselves.
    _safe('AudioBootstrap (deferred)', () => AudioBootstrap.ensureStarted());

    // AudioProvider's first read goes through the repositories' data cache,
    // and on an upgrade launch the migration kicked off at the top of this
    // callback is still purging every `cache_*`/`api_*`/`*_timestamp` prefs
    // entry. Awaiting the gate here orders the purge in front of that read —
    // without it the stale data the migration exists to delete can be served
    // for the rest of the session — while keeping the migration's 806ms off
    // the pre-runApp path, which is the whole point of deferring it.
    await migrationReady;

    // Started, not awaited: AudioProvider.initialize() retries failed asset
    // downloads and has been observed taking minutes, and the reminder pass
    // below is what puts the OS alarms back on the user's current wall clock
    // after travel, a reboot or an upgrade. Queueing the alarms behind the
    // audio warm-up left a device that changed timezone firing at the old
    // one until the warm-up finished or the user backgrounded the app. It is
    // still awaited before the OneSignal re-link, so nothing else moves.
    //
    // `migrationReady` is still awaited in front of it (unchanged): the
    // migration purges the `cache_*`/`api_*`/`*_timestamp` prefs entries this
    // warm-up's first read goes through. The reminder pass below is not
    // affected by that purge — its keys (`stored_reminders`,
    // `reminder_scheduled_zone`) match none of those patterns.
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
      // The re-link reads AuthState().user, which is only populated once the
      // auth future kicked off before runApp() has completed.
      await StartupFutures.auth;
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

/// Everything that must happen BEFORE `runApp()`, and nothing else.
///
/// The native splash (`FlutterNativeSplash.preserve()` in `main()`) holds a
/// motionless Guruji bitmap on screen for exactly as long as this function
/// runs, so the rule here is: keep only what a correct, non-flashing first
/// frame needs. Everything else moved to the post-first-frame group in
/// `main()`, or is kicked off here without being awaited.
///
/// A rethrow in any step must not bypass `runApp()`, so every step uses
/// `_safe()` or has its own try/catch.
Future<void> _runInitialization() async {
  // ── 0. Guruji logo decode — STARTED first, AWAITED last ─────────────────
  // SplashScreen renders `kSksLogoImage` at the native splash's exact geometry
  // so the hand-off is seamless; decoded lazily, that asset would leave an
  // empty box where the native splash's logo was, which is the one thing this
  // task must not do. So it is still guaranteed to be in the `imageCache`
  // before `runApp()` — but by `await logoDecode` at the BOTTOM of this
  // function, not here.
  //
  // Started here and awaited there because it is the dominant pre-runApp cost
  // on emulator-5554 — NOT because the decode is expensive (0-2ms once the
  // bytes are in hand) but because early startup there stalls the asset READ
  // itself, which any awaited asset read runs into (with this call absent the
  // same stall simply landed on LocalizationService instead; the 150ms bound
  // inside precacheSksLogo does not cap it, because the stall delays the
  // timeout Timer too). `kSksLogoImage` therefore points at a pre-sized 285KB
  // copy rather than the 517KB original: measured over 6 launcher cold starts
  // that moved this step to 37-1118ms (and pre-runApp to 43-1122ms) from
  // 909-2478ms. Awaiting it
  // on this line serialised that stall in FRONT of every step below —
  // including the Firebase/AuthState futures of step 4, which the splash's
  // routing decision waits on — so it pushed time-to-home out by its full
  // cost. Starting it first and awaiting it last overlaps the stall with all
  // of them instead, and leaves the first frame's guarantee untouched.
  // See .agents/tasks/splash-sivoham-loader/verification.md.
  //
  // Must come after AssetCacheService.configureCacheLimits() in `main()`,
  // which has to precede any decode. `_safe` never throws and marks the step
  // with its real duration when it lands.
  final Future<void> logoDecode = _safe('precacheSksLogo', precacheSksLogo);

  // ── 1. Environment check (synchronous, never throws) ──────────────────────
  final int envT0 = StartupTrace.elapsedMs;
  try {
    EnvironmentChecker.checkEnvironment();
    if (!EnvironmentChecker.isConfigured()) {
      developer.log('⚠️ WARNING: Environment not fully configured');
    }
  } catch (_) {}
  StartupTrace.mark('EnvironmentChecker', StartupTrace.elapsedMs - envT0);

  // ── 2. SecureStorageService — synchronous; must come before ApiService ────
  await _safe('SecureStorageService', () async => SecureStorageService().initialize());

  // ── 3. ApiService — synchronous Dio setup, no network ────────────────────
  await _safe('ApiService', () async => ApiService().initialize());

  // ── 4. Started, NOT awaited ──────────────────────────────────────────────
  // Nothing in the first frame reads Firebase or AuthState; the splash's
  // routing decision does, and it awaits these same futures via
  // StartupFutures instead of re-initializing them.
  //
  // Kicked off BEFORE localization (and before the logo decode is awaited)
  // on purpose: both of those are rootBundle reads that can hit the early
  // startup stall described in step 0, and these two are what the splash
  // blocks on, so they must not queue behind either. Neither reads
  // translations, and both of their prerequisites (SecureStorageService for
  // AuthState, nothing for Firebase) are already done above.
  StartupFutures.firebase = _safe('Firebase.initializeApp (background)',
      () async {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    StartupFutures.firebaseOk = true;
  });
  StartupFutures.auth =
      _safe('AuthState (background)', () => AuthState().initialize());

  // ── 4b. Theme preference — seed, then restore, then chrome ───────────────
  // Seeding first is what makes `resolvedBrightness` correct for the default
  // `system` preference on an OS-dark device before the first frame exists:
  // `ThemeManager._systemBrightness` defaults to `Brightness.light`, so
  // without this the step-6 chrome call below would paint a light status bar
  // on a dark canvas.
  // (3rd and last legal platform-brightness read; main.dart only.)
  themeManager.onSystemBrightnessChanged(
      WidgetsBinding.instance.platformDispatcher.platformBrightness);
  // Prefs only, and the read's 300 ms report budget lives inside
  // loadFromPrefs — no caller-side `.timeout`, which would not cancel the
  // read anyway. A read slower than the budget is still applied here,
  // because this runs before the first frame; see `loadFromPrefs`.
  // The secure-storage migration is NOT on this path — see
  // `_SpiritualAppState.initState`.
  await _safe('ThemePreference', () => themeManager.loadFromPrefs());

  // ── 5. Localization — bounded at 1s ──────────────────────────────────────
  // Kept pre-runApp because every user-facing string goes through
  // `context.tr()`; bounded because `_SpiritualAppState.initState` already
  // retries `initialize()` and `setState`s when it lands late.
  await _safe(
      'LocalizationService',
      () => LocalizationService()
          .initialize()
          .timeout(const Duration(seconds: 1)));

  // ── 6. System UI — fire-and-forget, as before ────────────────────────────
  _safe('SystemChrome', () async {
    // The app's single overlay-style producer, so this pre-runApp chrome
    // call and the `AnnotatedRegion` below cannot disagree. Step 4b has
    // already seeded the system brightness, so `resolvedBrightness` is the
    // real one even before the first frame.
    SystemChrome.setSystemUIOverlayStyle(
        overlayStyleFor(themeManager.resolvedBrightness));
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  });

  // ── 7. The logo decode started in step 0 — the LAST thing runApp waits on.
  // This is what guarantees the first Flutter frame paints the Guruji logo
  // the native splash was already showing, instead of an empty box. By now
  // everything above has had the whole decode window to run concurrently
  // with it, so the remaining wait here is whatever the decode still needs.
  final int logoWaitT0 = StartupTrace.elapsedMs;
  await logoDecode;
  StartupTrace.mark('precacheSksLogo (remaining wait)',
      StartupTrace.elapsedMs - logoWaitT0);

  developer.log('✅ Pre-runApp initialization complete — launching app');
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

  /// Guards against overlapping timezone reconciliations — resume can fire
  /// again while the previous cancel-and-reschedule pass is still running.
  bool _reconcilingZone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Re-seed ThemeManager with the device's current system brightness:
    // idempotent (step 4b already seeded it pre-runApp), and it covers a
    // brightness change between runApp and this first initState.
    themeManager.onSystemBrightnessChanged(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
    themeManager.addListener(_onThemeChanged);
    // The preference itself was restored in step 4b — loading it again here
    // would load it twice per launch, the second time after the first frame.
    // Closing the door behind that first frame is what lets `loadFromPrefs`
    // apply a slow read instead of dropping it: before this callback runs
    // the assignment is invisible, after it the same assignment would be a
    // flip the user watches happen.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => themeManager.markFirstFrameRendered(),
    );

    // One-time upgrade path: an older build persisted this preference to
    // secure storage. That read has a KeyStore round-trip and so is NOT on
    // the pre-runApp path; it runs once, off the first frame, and only when
    // prefs had nothing. On that single launch the theme flips once.
    if (!themeManager.hasStoredPreference) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => themeManager.migrateFromSecureStorage(),
      );
    }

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
    themeManager.removeListener(_onThemeChanged);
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
    themeManager.onSystemBrightnessChanged(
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
    switch (themeManager.preference) {
      case ThemePreference.light:
        return ThemeMode.light;
      case ThemePreference.dark:
        return ThemeMode.dark;
      case ThemePreference.system:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SKS',
      debugShowCheckedModeBanner: false,
      theme: themeManager.light,
      darkTheme: themeManager.dark,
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
          value: overlayStyleFor(themeManager.resolvedBrightness),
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
