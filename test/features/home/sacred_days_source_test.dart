/// Enforces the architectural decision that the spiritual calendar is served
/// entirely from `GET /api/spiritual-calendar`.
///
/// The client must hold no panchang logic. Both the recurring lunar days and
/// the named festivals live in `spiritual_calendar_events` so the calendar can
/// be corrected or extended without shipping a release. The astronomical
/// engine that generates those rows is a developer tool under `tool/panchang/`
/// and must never be imported from `lib/`.
///
/// This is a source-level audit in the style of `test/audit/`, because the
/// property being protected is "this code is not here", which no widget test
/// can express.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _homePage = 'lib/features/home/home_page.dart';

/// Strips comments so prose explaining the removal cannot trip the assertions.
String _stripComments(String source) {
  final withoutBlocks =
      source.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  return withoutBlocks.split('\n').map((line) {
    final index = line.indexOf('//');
    return index == -1 ? line : line.substring(0, index);
  }).join('\n');
}

void main() {
  late String homePageCode;

  setUpAll(() {
    final file = File(_homePage);
    expect(file.existsSync(), isTrue, reason: '$_homePage must exist');
    homePageCode = _stripComments(file.readAsStringSync());
  });

  test('no file under lib/ imports the panchang engine', () {
    // Matches import/export directives only. Prose mentioning the engine is
    // fine and in fact expected, since several comments explain why the
    // computation is deliberately absent from the client.
    final directive = RegExp(
      r'''^\s*(import|export)\s+['"][^'"]*panchang''',
      multiLine: true,
    );

    final offenders = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      if (directive.hasMatch(file.readAsStringSync())) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty,
        reason: 'the engine is a tool, not app code: $offenders');
  });

  test('lib/core/panchang no longer exists', () {
    expect(Directory('lib/core/panchang').existsSync(), isFalse,
        reason: 'the engine moved to tool/panchang/engine/');
  });

  test('the home page computes no tithi, sunrise or lunar phase', () {
    const forbidden = <String>[
      'synodicMonth',
      'knownNewMoon',
      'julianDay',
      'JulianDay',
      'tithi',
      'Tithi',
      'elongation',
      'sunrise',
      'LunarDayKind',
      'lunarDaysBetween',
      'paksha',
      'Paksha',
    ];
    for (final token in forbidden) {
      expect(homePageCode.contains(token), isFalse,
          reason: '$_homePage must not reference "$token"');
    }
  });

  test('the home page hardcodes no festival dates', () {
    // The old implementation carried DateTime(year, 1, 14) for Sankranti,
    // DateTime(year, 3, 30) for Ugadi and three more. Festival dates are the
    // database's job.
    final yearRelative = RegExp(r'DateTime\(\s*year\s*,');
    expect(yearRelative.hasMatch(homePageCode), isFalse,
        reason: '$_homePage must not derive dates from a bare year');

    final absolute = RegExp(r'DateTime\(\s*20\d\d\s*,');
    expect(absolute.hasMatch(homePageCode), isFalse,
        reason: '$_homePage must not hardcode a calendar date');
  });

  test('the sacred-days list is built only from the backend payload', () {
    // _getSpiritualEvents must read _backendCalendarEvents and nothing else.
    final start = homePageCode.indexOf('_getSpiritualEvents(DateTime now)');
    expect(start, greaterThan(-1),
        reason: '_getSpiritualEvents not found in $_homePage');

    // Take a generous slice covering the method body.
    final body = homePageCode.substring(
        start, (start + 1600).clamp(0, homePageCode.length));
    expect(body.contains('_backendCalendarEvents'), isTrue,
        reason: 'must iterate the API payload');
  });

  test('sacred days are re-fetched when the app language changes', () {
    // The titles arrive from the backend already localised, so a language
    // switch must reload them or the card keeps the previous language.
    final start = homePageCode.indexOf('void _onLanguageChanged()');
    expect(start, greaterThan(-1), reason: '_onLanguageChanged not found');
    final end = homePageCode.indexOf('\n  }\n', start);
    final body = homePageCode.substring(start, end);
    expect(body.contains('_loadCalendarEvents()'), isTrue,
        reason: 'language change must reload the sacred days');
  });
}
