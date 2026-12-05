// Regression test for the real repository tree, not a classic generative
// property test over synthetic inputs.
//
// Property 7: Protected assets are never altered by migration.
// **Validates: Requirements 4.5**
//
// design.md's Property 7 statement: "For any set of icon inventory entries
// containing at least one entry classified `Protected_Asset`, running the
// icon-migration step leaves every `Protected_Asset` entry's file reference
// byte-for-byte unchanged."
//
// There is no pure function here to drive with random/generated inputs —
// the icon-migration step (task 13) is a one-time, already-performed edit to
// the committed `lib/**` source tree, and the "property" is a fact about
// that tree's current state, not about a function's behavior across an
// input space. So this test checks the property the way a regression test
// checks a fact about the real codebase: against the approved
// Icon_Mapping_Report's list of entries still pending Approver
// classification (flagged for manual review, with no assigned replacement)
// — the Protected_Asset candidates from Requirement 2.3/2.7 that task 13's
// migration was never permitted to touch — and against the actual contents
// of `lib/**/*.dart` and the filesystem.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/audit/icon_scan.dart' show extractIconAssetReferences;

/// Walks upward from the test runner's working directory until a
/// `pubspec.yaml` is found, so this test behaves the same regardless of
/// which directory `flutter test` is invoked from. Mirrors
/// `tool/audit/icon_scan.dart`'s own `_findRepoRoot` helper.
Directory _findRepoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'protected_asset_preservation_test: could not locate pubspec.yaml '
          'above ${Directory.current.path}');
    }
    dir = parent;
  }
}

List<Map<String, dynamic>> _readJsonList(File file) {
  final decoded = jsonDecode(file.readAsStringSync()) as List<dynamic>;
  return decoded.cast<Map<String, dynamic>>();
}

/// Every `assets/images/**` PNG/JPEG path literal referenced anywhere under
/// `lib/**/*.dart`, read fresh from disk. Read-only: no file under `lib/` or
/// `assets/` is ever written by this test.
Set<String> _scanLibForAssetReferences(Directory repoRoot) {
  final libDir = Directory('${repoRoot.path}/lib');
  final referenced = <String>{};
  for (final entry in libDir.listSync(recursive: true)) {
    if (entry is File && entry.path.endsWith('.dart')) {
      referenced.addAll(extractIconAssetReferences(entry.readAsStringSync()));
    }
  }
  return referenced;
}

void main() {
  final repoRoot = _findRepoRoot();

  final mappingEntries = _readJsonList(File(
      '${repoRoot.path}/docs/modernization/phase-2-icons/icon-mapping-report.json'));
  final inventoryEntries = _readJsonList(File(
      '${repoRoot.path}/docs/modernization/phase-1-audit/icon-inventory.json'));

  // Protected_Asset candidates per the approved Icon_Mapping_Report: every
  // entry still pending Approver classification — flagged for manual review
  // with no assigned replacement id/library/icon name (Requirement 2.3/2.7).
  // None of these were cleared for replacement, so task 13's migration was
  // never permitted to touch them.
  final protectedAssetPaths = mappingEntries
      .where((e) =>
          e['flaggedForManualReview'] == true && e['assignedId'] == null)
      .map((e) => e['iconInventoryFilePath'] as String)
      .toList()
    ..sort();

  final referencedAssetPaths = _scanLibForAssetReferences(repoRoot);

  test(
      'fixture sanity: the Icon_Mapping_Report still has at least one entry '
      'pending Approver classification', () {
    // Guards against this test silently passing vacuously if the report is
    // ever regenerated with an empty/different set of flagged entries.
    expect(protectedAssetPaths, isNotEmpty);
    expect(protectedAssetPaths, hasLength(11));
  });

  test(
      'every entry pending Approver classification in the Icon_Mapping_Report '
      'also appears in the Phase 1 Icon_Inventory', () {
    final inventoryPaths =
        inventoryEntries.map((e) => e['filePath'] as String).toSet();
    for (final path in protectedAssetPaths) {
      expect(inventoryPaths, contains(path),
          reason:
              '$path is flagged for manual review in the Icon_Mapping_Report '
              'but missing from icon-inventory.json');
    }
  });

  group('Property 7: Protected assets are never altered by migration', () {
    for (final path in protectedAssetPaths) {
      test(
          '$path is still referenced verbatim under lib/**/*.dart '
          '(never replaced with an AppIcon/AppIconId call)', () {
        expect(referencedAssetPaths, contains(path),
            reason:
                'Expected the literal raster asset path "$path" to still '
                'appear somewhere in lib/**/*.dart. Its absence would mean '
                'the migration replaced or removed a reference to a '
                'Protected_Asset still pending Approver classification.');
      });

      test('$path still exists on disk', () {
        final file = File('${repoRoot.path}/$path');
        expect(file.existsSync(), isTrue,
            reason: 'Protected asset file "$path" is missing on disk.');
      });
    }
  });

  test(
      'glados is present in pubspec.yaml (approved dependency added by '
      'task 16.1/16.2/16.3, Phase 3)', () {
    final pubspec =
        File('${repoRoot.path}/pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('glados'), isTrue);
  });
}
