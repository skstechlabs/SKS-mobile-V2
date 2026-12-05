// Property-based test for Property 32 (task 1.3):
//
//   "The phase gate never advances without complete artifacts and a
//   recorded approval, and a rejection always blocks advancement"
//
// **Validates: Requirements 19.5, 19.7, 20.1, 20.2, 20.3, 20.4, 20.5, 20.6**
//
// NOTE ON PBT LIBRARY: the project's chosen property-based testing library
// is `glados` (see design.md), but it is not yet a dependency — it is added
// in Phase 3 / task 16.1 together with the rest of the finalized
// dependencies. Until that lands, this test substitutes a seeded,
// repeatable random-iteration loop (`dart:math`'s `Random` with a fixed
// seed) built on plain `package:flutter_test` for the same universal
// property, following the pattern established in
// `test/tool/audit/dependency_classifier_property_test.dart` (task 4.2).
// Once task 16 adds `glados`, this file can be rewritten to use its
// generators/`Glados` runner instead of the manual loop below.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/models/models.dart';

/// Independent oracle for `PhaseGateState.canAdvance()`, re-derived
/// separately from `phase_gate_state.dart`'s implementation so this test
/// checks the Requirement 19.5/19.7/20.1-20.6 rules themselves rather than
/// just echoing the code under test.
///
/// `true` iff every artifact in [requiredArtifacts] is also in
/// [producedArtifacts] AND at least one [ApprovalRecord] in [approvals] has
/// `phase == currentPhase` and `decision == ApprovalDecision.approved`.
bool _expectedCanAdvance({
  required String currentPhase,
  required Set<String> requiredArtifacts,
  required Set<String> producedArtifacts,
  required List<ApprovalRecord> approvals,
}) {
  final artifactsComplete =
      requiredArtifacts.every((a) => producedArtifacts.contains(a));

  var hasApprovalForPhase = false;
  for (final record in approvals) {
    if (record.phase == currentPhase &&
        record.decision == ApprovalDecision.approved) {
      hasApprovalForPhase = true;
      break;
    }
  }

  return artifactsComplete && hasApprovalForPhase;
}

void main() {
  group('Property 32: canAdvance() matches complete-artifacts + '
      'recorded-approval oracle', () {
    test(
        'over 100+ randomly generated artifact/approval combinations, '
        'canAdvance() returns true iff requiredArtifacts is a subset of '
        'producedArtifacts AND an approved decision is recorded for '
        'currentPhase', () {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20250115);

      // Small pools keep the generated cases dense enough to exercise all
      // of: complete/incomplete artifacts, phase-matching/non-matching
      // approvals, and approved/changesRequested/rejected decisions —
      // including multiple records for the same phase (e.g. a rejected
      // decision followed by a later approved one).
      const artifactPool = [
        'audit-report.md',
        'icon-inventory.json',
        'dependency-report.md',
        'accessibility-report.md',
      ];
      const phasePool = ['phase-1-audit', 'phase-2-icons', 'phase-3-deps'];
      const decisionPool = ApprovalDecision.values;

      Set<String> randomArtifactSubset() {
        final subset = <String>{};
        for (final artifact in artifactPool) {
          if (random.nextBool()) subset.add(artifact);
        }
        return subset;
      }

      const iterations = 150;
      for (var i = 0; i < iterations; i++) {
        final currentPhase = phasePool[random.nextInt(phasePool.length)];
        final requiredArtifacts = randomArtifactSubset();
        final producedArtifacts = randomArtifactSubset();

        final approvalCount = random.nextInt(6); // 0..5 approval records
        final approvals = List.generate(approvalCount, (index) {
          return ApprovalRecord(
            phase: phasePool[random.nextInt(phasePool.length)],
            artifact: artifactPool[random.nextInt(artifactPool.length)],
            decision: decisionPool[random.nextInt(decisionPool.length)],
            approver: 'approver-$index',
            timestamp: DateTime.utc(2025, 1, 15).add(Duration(hours: index)),
          );
        });

        final state = PhaseGateState(
          currentPhase: currentPhase,
          requiredArtifacts: requiredArtifacts,
          producedArtifacts: producedArtifacts,
          approvals: approvals,
        );

        final expected = _expectedCanAdvance(
          currentPhase: currentPhase,
          requiredArtifacts: requiredArtifacts,
          producedArtifacts: producedArtifacts,
          approvals: approvals,
        );

        final failureContext = 'iteration=$i currentPhase=$currentPhase '
            'requiredArtifacts=$requiredArtifacts '
            'producedArtifacts=$producedArtifacts approvals=$approvals';

        expect(state.canAdvance(), expected, reason: failureContext);
      }
    });

    test(
        'a rejection or changesRequested decision with no later approved '
        'decision for the same phase always blocks advancement, even with '
        'complete artifacts', () {
      final random = Random(20250116);
      const artifactPool = ['audit-report.md', 'icon-inventory.json'];
      const blockingDecisions = [
        ApprovalDecision.changesRequested,
        ApprovalDecision.rejected,
      ];

      const iterations = 100;
      for (var i = 0; i < iterations; i++) {
        const currentPhase = 'phase-1-audit';
        final artifacts = <String>{
          for (final a in artifactPool)
            if (random.nextBool()) a,
        };

        final blockingCount = 1 + random.nextInt(4); // 1..4 blocking records
        final approvals = List.generate(blockingCount, (index) {
          return ApprovalRecord(
            phase: currentPhase,
            artifact: 'audit-report.md',
            decision:
                blockingDecisions[random.nextInt(blockingDecisions.length)],
            approver: 'approver-$index',
            timestamp: DateTime.utc(2025, 1, 15).add(Duration(hours: index)),
          );
        });

        final state = PhaseGateState(
          currentPhase: currentPhase,
          requiredArtifacts: artifacts,
          producedArtifacts: artifacts,
          approvals: approvals,
        );

        expect(state.canAdvance(), isFalse,
            reason: 'iteration=$i approvals=$approvals');
      }
    });
  });
}
