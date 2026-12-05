// Property-based test for Property 9 (task 14.2):
//
//   "Unused-icon detection matches the true reference graph"
//
// **Validates: Requirements 4.7, 4.8**
//
// NOTE ON PBT LIBRARY: the project's chosen property-based testing library
// is `glados` (see design.md), but it is not yet a dependency — it is added
// in Phase 3 / task 16.1 together with the rest of the finalized
// dependencies. Until that lands, this test substitutes a seeded,
// repeatable random-iteration loop (`dart:math`'s `Random` with a fixed
// seed) built on plain `package:flutter_test` for the same universal
// property. Once task 16 adds `glados`, this file can be rewritten to use
// its generators/`Glados` runner instead of the manual loop below.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/unused_assets_scan.dart';

/// Independent oracle for the Requirement 4.7/4.8 rule, written separately
/// from `findUnusedAssets()` in the production code so this test does not
/// simply re-check the implementation against itself: exactly the entries
/// of [assetFiles] absent from the union of the four reference sets,
/// computed here via direct set membership checks rather than by calling
/// `Set.difference`/spread-union as the production code does.
Set<String> _expectedUnused({
  required Set<String> assetFiles,
  required Set<String> dartSourceReferences,
  required Set<String> testReferences,
  required Set<String> buildConfigReferences,
  required Set<String> platformConfigReferences,
}) {
  final expected = <String>{};
  for (final asset in assetFiles) {
    final isReferenced = dartSourceReferences.contains(asset) ||
        testReferences.contains(asset) ||
        buildConfigReferences.contains(asset) ||
        platformConfigReferences.contains(asset);
    if (!isReferenced) {
      expected.add(asset);
    }
  }
  return expected;
}

void main() {
  group('Property 9: findUnusedAssets() matches the true reference graph',
      () {
    test(
        'over 100+ randomly generated asset pools and reference-set '
        'partitions/overlaps, findUnusedAssets() always equals the '
        'independent union-membership oracle, with no false positives and '
        'no false negatives', () {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20240925);

      // A small pool of asset names, reused across the four reference
      // sets, maximizes the chance that generated cases exercise every
      // combination: an asset in none of the sets, in exactly one, and in
      // several at once (overlap).
      const assetNamePool = [
        'assets/images/icons/home-icon.png',
        'assets/images/icons/profile-icon.png',
        'assets/images/icons/settings-icon.png',
        'assets/images/icons/notification-icon.png',
        'assets/images/icons/search-icon.png',
        'assets/images/icons/our-values.png',
        'assets/images/icons/our-vision.png',
        'assets/images/icons/meditation.png',
        'assets/images/icons/calendar.jpg',
        'assets/images/icons/chat-bubble.jpeg',
      ];

      const iterations = 150;
      for (var i = 0; i < iterations; i++) {
        // Random, independent subset of the pool for the on-disk asset
        // files themselves.
        final assetFiles = _randomSubset(random, assetNamePool);

        // Each of the four reference sets is an independent random subset
        // of the *same* pool (not restricted to assetFiles), so a
        // reference can point at an asset that both exists and does not
        // exist on disk, and an asset can land in zero, one, or many
        // reference sets simultaneously (overlap).
        final dartSourceReferences = _randomSubset(random, assetNamePool);
        final testReferences = _randomSubset(random, assetNamePool);
        final buildConfigReferences = _randomSubset(random, assetNamePool);
        final platformConfigReferences = _randomSubset(random, assetNamePool);

        final result = findUnusedAssets(
          assetFiles: assetFiles,
          dartSourceReferences: dartSourceReferences,
          testReferences: testReferences,
          buildConfigReferences: buildConfigReferences,
          platformConfigReferences: platformConfigReferences,
        );

        final expected = _expectedUnused(
          assetFiles: assetFiles,
          dartSourceReferences: dartSourceReferences,
          testReferences: testReferences,
          buildConfigReferences: buildConfigReferences,
          platformConfigReferences: platformConfigReferences,
        );

        final failureContext = 'iteration=$i assetFiles=$assetFiles '
            'dartSourceReferences=$dartSourceReferences '
            'testReferences=$testReferences '
            'buildConfigReferences=$buildConfigReferences '
            'platformConfigReferences=$platformConfigReferences '
            'result=$result expected=$expected';

        // Core equivalence: the function's result always equals the
        // independent oracle's "assetFiles minus the union of all four
        // reference sets" computation.
        expect(result, expected, reason: failureContext);

        // No false positives: an asset present in *any* reference set is
        // never returned as unused.
        for (final asset in result) {
          expect(dartSourceReferences.contains(asset), isFalse,
              reason: failureContext);
          expect(testReferences.contains(asset), isFalse,
              reason: failureContext);
          expect(buildConfigReferences.contains(asset), isFalse,
              reason: failureContext);
          expect(platformConfigReferences.contains(asset), isFalse,
              reason: failureContext);
        }

        // No false negatives: an asset in none of the four reference sets
        // is always returned as unused (when it is itself an asset file).
        for (final asset in assetFiles) {
          final inAnyReferenceSet = dartSourceReferences.contains(asset) ||
              testReferences.contains(asset) ||
              buildConfigReferences.contains(asset) ||
              platformConfigReferences.contains(asset);
          if (!inAnyReferenceSet) {
            expect(result.contains(asset), isTrue, reason: failureContext);
          }
        }
      }
    });
  });
}

/// Returns a random subset of [pool], where each element is independently
/// included with ~50% probability (so the subset can range from empty to
/// the full pool across iterations).
Set<String> _randomSubset(Random random, List<String> pool) {
  return pool.where((_) => random.nextBool()).toSet();
}
