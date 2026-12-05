// Property-based test for Property 11 (task 4.2):
//
//   "Dependency classification is exhaustive and consistent with the
//   installed set"
//
// **Validates: Requirements 5.1, 5.2, 5.3**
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

import '../../../tool/audit/dependency_classifier.dart';
import '../../../tool/audit/models/enums.dart';

/// Independent oracle for the overlap rule, written separately from
/// `findOverlap()` in the production code so this test does not simply
/// re-check the implementation against itself: the first installed
/// dependency (in list order) whose package name differs from
/// [candidateName] and whose purpose equals [candidatePurpose], or `null`.
InstalledDependency? _expectedOverlap({
  required String candidateName,
  required String candidatePurpose,
  required List<InstalledDependency> installed,
}) {
  for (final dep in installed) {
    if (dep.packageName == candidateName) continue;
    if (dep.purpose == candidatePurpose) return dep;
  }
  return null;
}

void main() {
  group('Property 11: classify() is exhaustive and consistent', () {
    test(
        'over 100+ randomly generated candidate/installed-set combinations, '
        'classify() always returns exactly one defined outcome consistent '
        'with the installed set', () {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20240611);

      // Small, overlapping pools of names/purposes maximize the chance that
      // generated cases exercise all three branches (already-installed,
      // purpose-overlap-by-different-name, and no-overlap) rather than
      // almost always landing on recommendNewAddition.
      const namePool = [
        'pkg_a', 'pkg_b', 'pkg_c', 'pkg_d', 'pkg_e',
        'pkg_f', 'pkg_g', 'pkg_h', 'pkg_i', 'pkg_j',
      ];
      const purposePool = [
        'purpose_alpha',
        'purpose_beta',
        'purpose_gamma',
        'purpose_delta',
        'purpose_epsilon',
      ];

      const iterations = 150;
      for (var i = 0; i < iterations; i++) {
        final candidateName = namePool[random.nextInt(namePool.length)];
        final candidatePurpose =
            purposePool[random.nextInt(purposePool.length)];

        final installedCount = random.nextInt(7); // 0..6 installed entries
        final installed = List.generate(installedCount, (_) {
          return InstalledDependency(
            packageName: namePool[random.nextInt(namePool.length)],
            purpose: purposePool[random.nextInt(purposePool.length)],
          );
        });

        final decision = classify(
          candidateName: candidateName,
          candidatePurpose: candidatePurpose,
          installed: installed,
        );

        // --- Exhaustiveness: exactly one of the three defined outcomes. ---
        switch (decision.outcome) {
          case DependencyOutcome.retainExisting:
          case DependencyOutcome.rejectDuplicate:
          case DependencyOutcome.recommendNewAddition:
            break;
        }

        final alreadyInstalled =
            installed.any((d) => d.packageName == candidateName);
        final expectedOverlap = _expectedOverlap(
          candidateName: candidateName,
          candidatePurpose: candidatePurpose,
          installed: installed,
        );

        final failureContext = 'iteration=$i candidateName=$candidateName '
            'candidatePurpose=$candidatePurpose installed=$installed '
            'decision=$decision';

        if (alreadyInstalled) {
          // Requirement 5.2: an already-installed candidate is always
          // retained, regardless of any purpose overlap that may also
          // exist.
          expect(decision.outcome, DependencyOutcome.retainExisting,
              reason: failureContext);
          expect(decision.overlapsWith, isNull, reason: failureContext);
        } else if (expectedOverlap != null) {
          // Requirement 5.3: a not-installed candidate whose purpose
          // overlaps a differently-named installed dependency is always
          // rejected as a duplicate, naming that dependency.
          expect(decision.outcome, DependencyOutcome.rejectDuplicate,
              reason: failureContext);
          expect(decision.overlapsWith, expectedOverlap.packageName,
              reason: failureContext);
        } else {
          // Requirement 5.1: a not-installed candidate with no purpose
          // overlap is always recommended as a new addition.
          expect(decision.outcome, DependencyOutcome.recommendNewAddition,
              reason: failureContext);
          expect(decision.overlapsWith, isNull, reason: failureContext);
        }

        // packageName is always echoed back unchanged.
        expect(decision.packageName, candidateName, reason: failureContext);
      }
    });
  });
}
