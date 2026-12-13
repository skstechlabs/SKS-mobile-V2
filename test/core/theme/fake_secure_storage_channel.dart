// Shared test helper that mocks the `flutter_secure_storage` plugin's
// platform channel with an in-memory map.
//
// Originally defined inline in `theme_manager_test.dart` (task 19.2); moved
// here once a second test file (`theme_preference_persistence_property_test
// .dart`, task 19.4) needed the exact same setup, so both can call
// [installFakeSecureStorage]/[uninstallFakeSecureStorage] from `setUp`/
// `tearDown` instead of duplicating the handler. The theme preference has
// since moved to `SharedPreferences`, so for `ThemeManager` this is now only
// the legacy store `migrateFromSecureStorage` reads once.
//
// Any test exercising `ThemeManager.migrateFromSecureStorage` (or anything
// else backed by `SecureStorageService`) needs this, since
// `SecureStorageService` talks to the real `flutter_secure_storage` plugin,
// which has no platform implementation available under `flutter test` and
// would otherwise throw a `MissingPluginException`.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const MethodChannel secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

Map<String, String> _fakeSecureStorage = {};

/// Installs an in-memory fake for the secure-storage platform channel,
/// resetting its contents. Call from `setUp`.
///
/// Ensures the `TestWidgetsFlutterBinding` is initialized first (idempotent)
/// — callers whose test file has no `testWidgets` test of its own (e.g. a
/// pure `glados` property test) would otherwise hit "Binding has not yet
/// been initialized" on the `TestDefaultBinaryMessengerBinding.instance`
/// access below.
void installFakeSecureStorage() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _fakeSecureStorage = {};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async {
    switch (call.method) {
      case 'write':
        _fakeSecureStorage[call.arguments['key'] as String] =
            call.arguments['value'] as String;
        return null;
      case 'read':
        return _fakeSecureStorage[call.arguments['key'] as String];
      case 'delete':
        _fakeSecureStorage.remove(call.arguments['key'] as String);
        return null;
      case 'deleteAll':
        _fakeSecureStorage.clear();
        return null;
      case 'containsKey':
        return _fakeSecureStorage.containsKey(call.arguments['key'] as String);
      case 'readAll':
        return _fakeSecureStorage;
      default:
        return null;
    }
  });
}

/// Removes the mock handler installed by [installFakeSecureStorage]. Call
/// from `tearDown`.
void uninstallFakeSecureStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, null);
}
