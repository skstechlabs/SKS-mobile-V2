/// Holder for the startup work `main()` kicks off **without** awaiting it
/// before `runApp()`.
///
/// `Firebase.initializeApp()` and `AuthState().initialize()` measured 318 ms
/// and 159 ms respectively on a profile cold start (see
/// `.agents/tasks/splash-sivoham-loader/verification.md`), and nothing in the
/// first Flutter frame reads either of them — but the splash's routing
/// decision and the OneSignal link do. So `main()` starts both, stores their
/// futures here, and every later consumer awaits the stored future instead of
/// re-initializing or racing it.
///
/// Static fields rather than a singleton instance: there is exactly one
/// process-wide startup, and these are read from `main()`, from the splash and
/// from the post-first-frame group.
class StartupFutures {
  StartupFutures._();

  /// `Firebase.initializeApp()`, kicked off before `runApp()`. Never completes
  /// with an error — `main()` wraps it so a Firebase failure degrades to
  /// [firebaseOk] staying false. Null only if `main()` has not run (tests).
  static Future<void>? firebase;

  /// `AuthState().initialize()`, kicked off before `runApp()`. Never completes
  /// with an error. Null only if `main()` has not run (tests).
  static Future<void>? auth;

  /// Whether [firebase] completed without throwing. Set when that future
  /// completes, so it is only meaningful after `await firebase`.
  static bool firebaseOk = false;
}
