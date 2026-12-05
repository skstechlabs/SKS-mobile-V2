// Property-based test for `AssetClassifier.classify()`.
//
// Property 6: Every icon inventory entry resolves to exactly one
// disposition.
// **Validates: Requirements 2.3, 2.4, 2.5, 2.7, 2.8**
//
// NOTE on generator choice: the project's chosen property-based testing
// library is `glados` (see design.md and tasks.md task 16.1), but it is not
// yet a declared dependency — adding it to `pubspec.yaml` is gated on
// Approver/Dependency_Report approval in Phase 3 (task 16). Until that
// approval lands, this test substitutes exhaustive enumeration over
// `package:flutter_test` for `glados`-driven generation: the input space for
// `classify()` is the full Cartesian product of `pathExists` (2 values) ×
// `AssetCategory` (6 values) × `hasVectorEquivalent` (2 values) — only 24
// cases — so exhaustive enumeration checks strictly more than random
// sampling would and is a faithful (indeed stronger) substitute for the
// property test. Once task 16 adds `glados`, this test may be rewritten to
// use its generators without changing what it validates.
import 'package:flutter_test/flutter_test.dart';

import '../../tool/audit/asset_classifier.dart';

/// Independent re-statement of the disposition rules from Requirements
/// 2.3, 2.4, 2.5, 2.7, 2.8, used as the property's oracle. Kept intentionally
/// separate from `AssetClassifier.classify()`'s implementation so the test
/// checks the rules themselves rather than just echoing the code under test.
AssetDisposition expectedDisposition({
  required bool pathExists,
  required AssetCategory category,
  required bool hasVectorEquivalent,
}) {
  // Requirement 2.8: an unresolved path always flags, regardless of
  // category or vector-equivalent facts.
  if (!pathExists) {
    return AssetDisposition.flagUnresolvedPath;
  }

  // Requirement 2.7: an unknown category always flags for Approver
  // classification, once the path is known to resolve.
  if (category == AssetCategory.unknown) {
    return AssetDisposition.flagUnknownCategory;
  }

  // Requirement 2.3: Protected_Asset categories are never eligible for
  // replacement.
  const protectedCategories = {
    AssetCategory.logo,
    AssetCategory.photo,
    AssetCategory.illustration,
    AssetCategory.decorative,
  };
  if (protectedCategories.contains(category)) {
    return AssetDisposition.protected;
  }

  // Requirements 2.4, 2.5: a functional UI icon is mappable when a vector
  // equivalent exists, otherwise flagged for manual review.
  assert(category == AssetCategory.uiIcon);
  return hasVectorEquivalent
      ? AssetDisposition.mappable
      : AssetDisposition.flagNoEquivalent;
}

void main() {
  final classifier = AssetClassifier();

  group('Property 6: classify() resolves every entry to exactly one disposition', () {
    test(
      'exhaustive enumeration over pathExists x AssetCategory x hasVectorEquivalent '
      '(2 x 6 x 2 = 24 cases) always matches the Requirement 2.3/2.4/2.5/2.7/2.8 rules',
      () {
        var casesChecked = 0;

        for (final pathExists in [true, false]) {
          for (final category in AssetCategory.values) {
            for (final hasVectorEquivalent in [true, false]) {
              final actual = classifier.classify(
                pathExists: pathExists,
                category: category,
                hasVectorEquivalent: hasVectorEquivalent,
              );
              final expected = expectedDisposition(
                pathExists: pathExists,
                category: category,
                hasVectorEquivalent: hasVectorEquivalent,
              );

              // "Exactly one disposition" — the result is always a single,
              // defined value from the enum (never null, never a throw),
              // and it always matches the rule-derived oracle for this
              // input combination.
              expect(
                actual,
                expected,
                reason: 'pathExists=$pathExists, category=$category, '
                    'hasVectorEquivalent=$hasVectorEquivalent',
              );
              expect(AssetDisposition.values, contains(actual));

              casesChecked++;
            }
          }
        }

        // Sanity check that the enumeration actually covered the full
        // input space (2 x 6 x 2) and didn't silently skip combinations.
        expect(casesChecked, 2 * AssetCategory.values.length * 2);
      },
    );

    test('classify() is deterministic: identical inputs always produce the same disposition', () {
      for (final pathExists in [true, false]) {
        for (final category in AssetCategory.values) {
          for (final hasVectorEquivalent in [true, false]) {
            final first = classifier.classify(
              pathExists: pathExists,
              category: category,
              hasVectorEquivalent: hasVectorEquivalent,
            );
            final second = classifier.classify(
              pathExists: pathExists,
              category: category,
              hasVectorEquivalent: hasVectorEquivalent,
            );
            expect(first, second);
          }
        }
      }
    });
  });
}
