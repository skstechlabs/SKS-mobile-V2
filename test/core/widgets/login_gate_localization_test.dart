// LoginGate (Classes, Profile, Journey, ...) used to hard-code its benefit
// lines, per-feature hints and the "or" divider in English, so a Telugu user
// saw a half-English screen. These tests load the real translation assets and
// assert the gate renders the localized copy in both languages.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sks/core/services/localization_service.dart';
import 'package:sks/core/theme/theme_manager.dart';
import 'package:sks/core/widgets/auth_guard.dart';
import 'package:sks/core/widgets/login_gate.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> useLanguage(String code) async {
    SharedPreferences.setMockInitialValues({'selected_language': code});
    final LocalizationService service = LocalizationService();
    await service.initialize();
    await service.changeLanguage(code, savePreference: false);
  }

  Future<void> pumpGate(WidgetTester tester, Widget gate) async {
    final ThemeManager manager = ThemeManager();
    final GoRouter router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, __) => gate)],
    );
    await tester.pumpWidget(
      MaterialApp.router(theme: manager.light, routerConfig: router),
    );
    await tester.pump();
  }

  String tr(String key) => LocalizationService().translate(key);

  const List<String> benefitKeys = [
    'login_gate_benefit_track',
    'login_gate_benefit_progress',
    'login_gate_benefit_reminders',
    'login_gate_benefit_courses',
  ];

  for (final String code in ['en', 'te']) {
    testWidgets('LoginGate renders localized benefits and divider ($code)',
        (tester) async {
      await tester.runAsync(() => useLanguage(code));
      await pumpGate(
        tester,
        const LoginGate(title: 'T', featureHint: 'hint-from-caller'),
      );

      for (final String key in benefitKeys) {
        final String text = tr(key);
        expect(text, isNot(key), reason: '$key must exist in $code.json');
        expect(find.text(text, skipOffstage: false), findsOneWidget);
      }
      expect(find.text(tr('or'), skipOffstage: false), findsOneWidget);
    });
  }

  testWidgets('AuthGuard hint and fallback title are localized (te)',
      (tester) async {
    await tester.runAsync(() => useLanguage('te'));
    await pumpGate(
      tester,
      const AuthGuard(child: SizedBox.shrink()),
    );

    final String feature = tr('login_gate_this_feature');
    final String hint =
        tr('login_gate_hint_access').replaceAll('{feature}', feature);
    expect(feature, isNot('login_gate_this_feature'));
    expect(hint, isNot(contains('{feature}')));
    expect(find.text(feature), findsOneWidget); // app bar title
    expect(find.text(hint, skipOffstage: false), findsOneWidget);
    expect(find.textContaining('Login to access'), findsNothing);
  });
}
