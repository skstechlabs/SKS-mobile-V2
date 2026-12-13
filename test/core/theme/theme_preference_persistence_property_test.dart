// Property test for `ThemeManager` theme-preference persistence
// (`.kiro/specs/ui-modernization-production-readiness`, task 19.4).
//
// **Property 29: A persisted theme preference always survives a restart**
// **Validates: Requirements 14.3**
//
// `glados` (^1.1.7) is a real dev dependency as of Phase 3 / task 16 (see
// `pubspec.yaml`), so unlike the earlier property tests in this codebase
// (which predate that approval and fall back to a manual `dart:math`
// `Random` loop), this test uses `glados`'s actual `Glados`/`any` generator
// API directly.
//
// `glados` re-exports all of `package:test/test.dart` (`test`, `group`,
// `setUp`, `tearDown`, `expect`, matchers, ...), which collides with the
// leak-tracking-aware versions of those same names that `flutter_test`
// defines. Since this file needs `flutter_test`'s `setUp`/`tearDown`/
// `expect` (and the platform-channel mocking machinery those sit on top
// of), `glados` is imported under the `glados` prefix below and only its
// `Glados`/`any` entry points are used; every other test primitive comes
// from `flutter_test`. (Both ultimately register tests through the same
// zone-local `package:test` declarer, so mixing them this way works.)
import 'package:flutter_test/flutter_test.dart';
import 'package:glados/glados.dart' as glados;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:spiritual_app/core/theme/theme_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  glados.Glados<ThemePreference>(glados.any.choose(ThemePreference.values))
      .test(
    'a persisted theme preference always survives a restart (Property 29)',
    (ThemePreference preference) async {
      // Set the preference via one ThemeManager instance...
      final ThemeManager beforeRestart = ThemeManager();
      await beforeRestart.setPreference(preference);

      // ...then construct a FRESH ThemeManager instance and load the
      // persisted preference, simulating an app restart reading back
      // whatever was persisted before the process ended.
      final ThemeManager afterRestart = ThemeManager();
      await afterRestart.loadFromPrefs();

      expect(afterRestart.preference, preference);
    },
  );
}
