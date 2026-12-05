// Unit tests for the pure scanning/classification/rendering logic in
// tool/audit/icon_scan.dart (Requirements 1.1, 2.1, 2.2). File I/O (walking
// lib/**, writing the report) is intentionally left untested here — these
// tests exercise the regex extraction, concept/category derivation, and
// cross-referencing logic against in-memory inputs so the cases stay
// precise and don't depend on the real lib/ or assets/ tree's contents.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/icon_scan.dart';
// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/icon_scan.dart about the pre-existing AssetCategory/
// AssetDisposition split between asset_classifier.dart and
// models/enums.dart, which is unrelated to this scan.
import '../../../tool/audit/models/enums.dart';

void main() {
  group('extractIconAssetReferences', () {
    test('extracts a literal passed directly to Image.asset', () {
      const source = '''
Image.asset('assets/images/icons/events-icon.png', width: 32, height: 32);
''';

      expect(extractIconAssetReferences(source),
          ['assets/images/icons/events-icon.png']);
    });

    test('extracts a literal passed through a custom widget parameter', () {
      // Mirrors main_scaffold.dart's _NavImageItem(iconPath: '...') call
      // site, where Image.asset(iconPath) happens elsewhere, not on this
      // literal directly.
      const source = '''
_NavImageItem(
  iconPath: 'assets/images/icons/home-icon.png',
  label: 'Home',
);
''';

      expect(extractIconAssetReferences(source),
          ['assets/images/icons/home-icon.png']);
    });

    test('matches .png/.jpg/.jpeg case-insensitively', () {
      const source = '''
final a = 'assets/images/Guruji_logo.JPG';
final b = "assets/images/sunset.jpeg";
final c = 'assets/images/chakras/root.PNG';
''';

      expect(extractIconAssetReferences(source), [
        'assets/images/Guruji_logo.JPG',
        'assets/images/sunset.jpeg',
        'assets/images/chakras/root.PNG',
      ]);
    });

    test('ignores non-asset-image literals', () {
      const source = '''
final a = 'assets/images/icons/home-icon.svg';
final b = 'assets/lottie/success.json';
final c = 'home-icon.png';
final d = 'https://example.com/assets/images/x.png';
''';

      // `.svg` is out of scope (Requirement 2.1 scopes to PNG/JPEG), the
      // lottie path has no .png/.jpg extension, a bare filename with no
      // `assets/images/` prefix isn't a resolvable asset path, and the
      // network URL's literal does not *start* with `assets/images/` right
      // after the opening quote (it starts with `https://...`), so none of
      // these match.
      expect(extractIconAssetReferences(source), isEmpty);
    });

    test('returns duplicates when the same literal appears twice in one file',
        () {
      const source = '''
final a = 'assets/images/icons/home-icon.png';
final b = 'assets/images/icons/home-icon.png';
''';

      expect(extractIconAssetReferences(source), hasLength(2));
    });
  });

  group('deriveConcept', () {
    test('strips a -icon suffix and the extension', () {
      expect(
          deriveConcept('assets/images/icons/home-icon.png'), equals('home'));
    });

    test('converts underscores/dashes to spaces', () {
      expect(
        deriveConcept('assets/images/icons/phone-ringtone-icon.png'),
        equals('phone ringtone'),
      );
    });

    test('lowercases mixed-case file names', () {
      expect(
        deriveConcept('assets/images/icons/Guruji_Thratakam-icon.PNG'),
        equals('guruji thratakam'),
      );
    });

    test('leaves a concept unchanged when there is no -icon suffix', () {
      expect(
        deriveConcept('assets/images/icons/our-values.png'),
        equals('our values'),
      );
    });
  });

  group('deriveCategory', () {
    test('classifies a file under an icons/ directory as uiIcon', () {
      expect(
        deriveCategory('assets/images/icons/home-icon.png'),
        AssetCategory.uiIcon,
      );
    });

    test('classifies a file outside any icons/ directory as unknown', () {
      expect(
        deriveCategory('assets/images/Guruji-quotes.png'),
        AssetCategory.unknown,
      );
    });

    test('is case-insensitive about the icons/ directory name', () {
      expect(
        deriveCategory('assets/images/Icons/home-icon.png'),
        AssetCategory.uiIcon,
      );
    });
  });

  group('buildIconInventory', () {
    test('cross-references each path and records every referencing file',
        () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/icons/home-icon.png': {
            'lib/core/widgets/main_scaffold.dart',
            'lib/features/home/home_page.dart',
          },
        },
        pathExists: (_) => true,
      );

      expect(entries, hasLength(1));
      final entry = entries.single;
      expect(entry.filePath, 'assets/images/icons/home-icon.png');
      expect(entry.concept, 'home');
      expect(entry.category, AssetCategory.uiIcon);
      expect(entry.pathResolves, isTrue);
      expect(
        entry.referencingFiles,
        [
          'lib/core/widgets/main_scaffold.dart',
          'lib/features/home/home_page.dart',
        ],
      );
    });

    test('flags an entry whose path does not resolve on disk', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/icons/missing-icon.png': {'lib/a.dart'},
        },
        pathExists: (_) => false,
      );

      expect(entries.single.pathResolves, isFalse);
      expect(entries.single.disposition, AssetDisposition.flagUnresolvedPath);
    });

    test(
        'flags an entry outside any icons/ directory as flagUnknownCategory '
        'when the path resolves', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/Guruji-quotes.png': {'lib/a.dart'},
        },
        pathExists: (_) => true,
      );

      expect(entries.single.category, AssetCategory.unknown);
      expect(
          entries.single.disposition, AssetDisposition.flagUnknownCategory);
    });

    test(
        'classifies a resolved uiIcon as flagNoEquivalent given the Phase 1 '
        'placeholder (vector-equivalent fact is not yet determined)', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/icons/home-icon.png': {'lib/a.dart'},
        },
        pathExists: (_) => true,
      );

      expect(entries.single.category, AssetCategory.uiIcon);
      expect(entries.single.disposition, AssetDisposition.flagNoEquivalent);
    });

    test('returns entries sorted by file path', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/icons/songs-icon.png': {'lib/a.dart'},
          'assets/images/icons/home-icon.png': {'lib/b.dart'},
        },
        pathExists: (_) => true,
      );

      expect(entries.map((e) => e.filePath), [
        'assets/images/icons/home-icon.png',
        'assets/images/icons/songs-icon.png',
      ]);
    });

    test(
        'flags an unresolved path even when it is referenced by multiple '
        'files, recording every referencing file', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/icons/missing-icon.png': {
            'lib/features/home/home_page.dart',
            'lib/core/widgets/main_scaffold.dart',
          },
        },
        pathExists: (_) => false,
      );

      final entry = entries.single;
      expect(entry.disposition, AssetDisposition.flagUnresolvedPath);
      expect(entry.referencingFiles, [
        'lib/core/widgets/main_scaffold.dart',
        'lib/features/home/home_page.dart',
      ]);
    });

    test(
        'flags an unresolved path as flagUnresolvedPath even though it would '
        'otherwise classify as uiIcon, confirming the unresolved-path check '
        'takes priority over category/vector-equivalent facts '
        '(AssetClassifier evaluation order step 1)', () {
      final entries = buildIconInventory(
        referencesByPath: {
          // Under an icons/ directory, so deriveCategory would report
          // uiIcon — but the path does not resolve, so the disposition
          // must still be flagUnresolvedPath rather than flagNoEquivalent.
          'assets/images/icons/home-icon.png': {'lib/a.dart'},
        },
        pathExists: (_) => false,
      );

      final entry = entries.single;
      expect(entry.category, AssetCategory.uiIcon);
      expect(entry.disposition, AssetDisposition.flagUnresolvedPath);
    });

    test(
        'treats an unresolved path under a mixed-case Icons/ directory as '
        'flagUnresolvedPath, not flagUnknownCategory (case-insensitive '
        'category derivation combined with an unresolved path)', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/Icons/home-icon.png': {'lib/a.dart'},
        },
        pathExists: (_) => false,
      );

      final entry = entries.single;
      expect(entry.category, AssetCategory.uiIcon);
      expect(entry.disposition, AssetDisposition.flagUnresolvedPath);
    });

    test('returns an empty inventory for an empty referencesByPath map', () {
      final entries = buildIconInventory(
        referencesByPath: {},
        pathExists: (_) => true,
      );

      expect(entries, isEmpty);
    });
  });

  group('renderIconInventoryReport', () {
    test('renders "No findings." when the inventory is empty', () {
      expect(renderIconInventoryReport([]), contains('No findings.'));
    });

    test('renders one table row per entry with its key fields', () {
      final entries = buildIconInventory(
        referencesByPath: {
          'assets/images/icons/home-icon.png': {
            'lib/core/widgets/main_scaffold.dart',
          },
        },
        pathExists: (_) => true,
      );

      final report = renderIconInventoryReport(entries);

      expect(report, contains('assets/images/icons/home-icon.png'));
      expect(report, contains('home'));
      expect(report, contains('uiIcon'));
      expect(report, contains('flagNoEquivalent'));
      expect(report, contains('main_scaffold.dart'));
      expect(report, contains('1 icon asset(s) found.'));
    });
  });
}
