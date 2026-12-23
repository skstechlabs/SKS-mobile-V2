// The ringtone settings page used to hard-code its RECOMMENDED badge, the
// "Sivoham is active" line, both permission/guidance dialogs and its snackbars
// in English, so Telugu users saw a half-English page. This guards that the
// strings now come from the translation files.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const String pagePath = 'lib/features/settings/ringtone_settings_page.dart';

  Map<String, dynamic> load(String code) =>
      jsonDecode(File('assets/translations/$code.json').readAsStringSync())
          as Map<String, dynamic>;

  test('page no longer hard-codes user-facing English copy', () {
    final String source = File(pagePath).readAsStringSync();
    for (final String literal in <String>[
      "'RECOMMENDED'",
      'Sivoham is active',
      "'Steps:'",
      "'Could not play preview'",
      'Reset to system default',
      'Failed to set. Please try again.',
      "doesn't provide apps",
      'Tap SET to activate',
      'Sivoham active for',
      'back to your device',
      "'Disable \$title ringtone'",
      "'Set \$title ringtone'",
    ]) {
      expect(source.contains(literal), isFalse, reason: 'found "$literal"');
    }
  });

  test('every ringtone_* key used by the page exists in en and te', () {
    final String source = File(pagePath).readAsStringSync();
    final Set<String> used = RegExp(r"'(ringtone_[a-z0-9_]+)'")
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toSet();
    expect(used, isNotEmpty);
    final Map<String, dynamic> en = load('en');
    final Map<String, dynamic> te = load('te');
    for (final String key in used) {
      expect(en.containsKey(key), isTrue, reason: '$key missing in en.json');
      expect(te.containsKey(key), isTrue, reason: '$key missing in te.json');
    }
  });

  test('te values for the new ringtone keys are not the English text', () {
    final Map<String, dynamic> en = load('en');
    final Map<String, dynamic> te = load('te');
    for (final String key in <String>[
      'ringtone_recommended_badge',
      'ringtone_sivoham_active',
      'ringtone_steps_heading',
      'ringtone_ios_guidance_intro',
      'ringtone_permission_intro',
      'ringtone_preview_failed',
      'ringtone_set_failed',
      'ringtone_reset_done',
      'ringtone_reset_failed',
      'ringtone_error_message',
      'ringtone_active_summary',
      'ringtone_reset_confirm',
      'ringtone_help_tip',
    ]) {
      expect(te[key], isNot(en[key]), reason: '$key is untranslated in te');
    }
  });

  test('placeholders survive in both languages', () {
    for (final String code in <String>['en', 'te']) {
      final Map<String, dynamic> m = load(code);
      expect(m['ringtone_permission_intro'], contains('{sound}'));
      expect(m['ringtone_error_message'], contains('{error}'));
      expect(m['ringtone_active_summary'], contains('{names}'));
      expect(m['ringtone_reset_confirm'], contains('{title}'));
      expect(m['ringtone_disable_semantics'], contains('{title}'));
      expect(m['ringtone_set_semantics'], contains('{title}'));
    }
  });
}
