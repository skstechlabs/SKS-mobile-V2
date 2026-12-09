/// Keeps `tool/panchang/engine/` a pure-Dart library.
///
/// The engine must stay free of Flutter, HTTP and storage imports so it can be
/// unit-tested without a binding and reasoned about as plain arithmetic. This
/// mirrors the convention in `test/audit/`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _engineDirectory = 'tool/panchang/engine';

const List<String> _forbiddenImports = <String>[
  'package:flutter/',
  'package:dio/',
  'package:http/',
  'package:shared_preferences/',
  'dart:io',
  'dart:ui',
];

/// Strips `//` line comments and `/* */` block comments so that prose in the
/// documentation cannot trip the source assertions below.
String _stripComments(String source) {
  final withoutBlocks =
      source.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  return withoutBlocks.split('\n').map((line) {
    final index = line.indexOf('//');
    return index == -1 ? line : line.substring(0, index);
  }).join('\n');
}

void main() {
  late List<File> engineFiles;
  late Map<String, String> engineCode;

  setUpAll(() {
    final directory = Directory(_engineDirectory);
    expect(directory.existsSync(), isTrue,
        reason: '$_engineDirectory must exist');
    engineFiles = directory
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    engineCode = <String, String>{
      for (final file in engineFiles)
        file.path: _stripComments(file.readAsStringSync()),
    };
  });

  test('the engine directory is not empty', () {
    expect(engineFiles, isNotEmpty);
  });

  test('no engine file imports Flutter, HTTP, storage or platform IO', () {
    engineCode.forEach((path, source) {
      for (final forbidden in _forbiddenImports) {
        expect(source.contains("import '$forbidden"), isFalse,
            reason: '$path must not import $forbidden');
      }
    });
  });

  test('no engine file calls DateTime.now()', () {
    // Every entry point takes its dates as arguments. A hidden clock read
    // would make the engine untestable and make results depend on when the
    // widget happened to rebuild.
    engineCode.forEach((path, source) {
      expect(source.contains('DateTime.now()'), isFalse,
          reason: '$path must take dates as parameters');
    });
  });

  test('no engine file contains a hardcoded festival date literal', () {
    // Guards the regression this whole change exists to prevent: the old
    // home_page.dart carried `DateTime(year, 3, 30)` for Ugadi and similar
    // fixed-Gregorian festival literals. Festivals belong in the database.
    final literal = RegExp(r'DateTime\(\s*year\s*,');
    engineCode.forEach((path, source) {
      expect(literal.hasMatch(source), isFalse,
          reason: '$path must not hardcode festival dates');
    });
  });
}
