// Property test for `ThemeManager.resolvedBrightness` (task 19.3).
//
// **Property 28: An explicit theme preference always overrides the system
// theme**
// **Validates: Requirements 14.2**
//
// For any explicit user preference (`light` or `dark`) and any sequence of
// system theme-change notifications, `resolvedBrightness` always equals the
// explicit preference's brightness — a system-brightness change has no
// effect on `resolvedBrightness` while an explicit preference is active (see
// `design.md`'s Property 28 and `ThemeManager.onSystemBrightnessChanged`'s
// doc comment).
//
// Unlike the earlier property tests in this codebase (e.g.
// `test/audit/asset_classifier_property_test.dart`,
// `test/tool/audit/dependency_classifier_property_test.dart`), `glados` is
// now a real, resolved dev dependency (added in Phase 3 / task 16), so this
// test uses its actual `Glados2`/`any` generators instead of a manual
// `dart:math` `Random` loop.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glados/glados.dart' hide setUp, tearDown, expect;

import 'package:spiritual_app/core/theme/theme_manager.dart';

/// Mocks the `flutter_secure_storage` plugin's platform channel with an
/// in-memory map, matching `theme_manager_test.dart`'s fake, so
/// `ThemeManager.setPreference` (called by the property under test) can
/// persist for real instead of throwing on the missing plugin.
const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

Map<String, String> _fakeSecureStorage = {};

void _installFakeSecureStorage() {
  _fakeSecureStorage = {};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorageChannel, (call) async {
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

/// A generator that only ever produces the two [ThemePreference] values an
/// "explicit" preference can be — [ThemePreference.system] is excluded
/// because it has no fixed brightness to assert against (see
/// `ThemePreference.brightness`'s doc comment).
extension _ExplicitThemePreferenceAny on Any {
  Generator<ThemePreference> get explicitThemePreference =>
      choose(<ThemePreference>[ThemePreference.light, ThemePreference.dark]);
}

extension _BrightnessAny on Any {
  Generator<Brightness> get brightness =>
      choose(<Brightness>[Brightness.light, Brightness.dark]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(_installFakeSecureStorage);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, null);
  });

  Glados2<ThemePreference, List<Brightness>>(
    any.explicitThemePreference,
    any.list(any.brightness),
  ).test(
    'an explicit theme preference always overrides the system theme '
    '(Property 28)',
    (preference, systemBrightnessSequence) async {
      final manager = ThemeManager();
      await manager.setPreference(preference);

      // Before any system-brightness notification arrives at all, the
      // explicit preference already governs resolvedBrightness.
      expect(manager.resolvedBrightness, preference.brightness);

      // No matter how many system-brightness changes arrive afterwards, or
      // in what order/combination of light/dark, resolvedBrightness always
      // stays pinned to the explicit preference's brightness.
      for (final systemBrightness in systemBrightnessSequence) {
        manager.onSystemBrightnessChanged(systemBrightness);
        expect(manager.resolvedBrightness, preference.brightness);
      }
    },
  );
}
