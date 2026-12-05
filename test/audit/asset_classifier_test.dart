import 'package:flutter_test/flutter_test.dart';

import '../../tool/audit/asset_classifier.dart';

void main() {
  final classifier = AssetClassifier();

  group('AssetClassifier.classify', () {
    // _Validates: Requirements 2.8_
    test('unresolved path always flags as flagUnresolvedPath, regardless of category', () {
      for (final category in AssetCategory.values) {
        expect(
          classifier.classify(
            pathExists: false,
            category: category,
            hasVectorEquivalent: true,
          ),
          AssetDisposition.flagUnresolvedPath,
          reason: 'category=$category, hasVectorEquivalent=true',
        );
        expect(
          classifier.classify(
            pathExists: false,
            category: category,
            hasVectorEquivalent: false,
          ),
          AssetDisposition.flagUnresolvedPath,
          reason: 'category=$category, hasVectorEquivalent=false',
        );
      }
    });

    // _Validates: Requirements 2.7_
    test('unknown category flags as flagUnknownCategory when the path resolves', () {
      expect(
        classifier.classify(
          pathExists: true,
          category: AssetCategory.unknown,
          hasVectorEquivalent: true,
        ),
        AssetDisposition.flagUnknownCategory,
      );
      expect(
        classifier.classify(
          pathExists: true,
          category: AssetCategory.unknown,
          hasVectorEquivalent: false,
        ),
        AssetDisposition.flagUnknownCategory,
      );
    });

    // _Validates: Requirements 2.3_
    test('protected categories always resolve to protected when the path resolves', () {
      const protectedCategories = [
        AssetCategory.logo,
        AssetCategory.photo,
        AssetCategory.illustration,
        AssetCategory.decorative,
      ];
      for (final category in protectedCategories) {
        expect(
          classifier.classify(
            pathExists: true,
            category: category,
            hasVectorEquivalent: true,
          ),
          AssetDisposition.protected,
          reason: 'category=$category, hasVectorEquivalent=true',
        );
        expect(
          classifier.classify(
            pathExists: true,
            category: category,
            hasVectorEquivalent: false,
          ),
          AssetDisposition.protected,
          reason: 'category=$category, hasVectorEquivalent=false',
        );
      }
    });

    // _Validates: Requirements 2.5_
    test('ui_icon with a vector equivalent resolves to mappable', () {
      expect(
        classifier.classify(
          pathExists: true,
          category: AssetCategory.uiIcon,
          hasVectorEquivalent: true,
        ),
        AssetDisposition.mappable,
      );
    });

    // _Validates: Requirements 2.4_
    test('ui_icon with no vector equivalent resolves to flagNoEquivalent', () {
      expect(
        classifier.classify(
          pathExists: true,
          category: AssetCategory.uiIcon,
          hasVectorEquivalent: false,
        ),
        AssetDisposition.flagNoEquivalent,
      );
    });

    test('every combination of inputs resolves to exactly one disposition', () {
      for (final pathExists in [true, false]) {
        for (final category in AssetCategory.values) {
          for (final hasVectorEquivalent in [true, false]) {
            // A single call either returns one disposition or throws; it
            // never implicitly represents "no disposition" (e.g. null).
            final disposition = classifier.classify(
              pathExists: pathExists,
              category: category,
              hasVectorEquivalent: hasVectorEquivalent,
            );
            expect(AssetDisposition.values, contains(disposition));
          }
        }
      }
    });
  });
}
