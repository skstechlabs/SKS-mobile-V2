// Unit tests for `PhaseGateState.canAdvance()` — the pure decision
// function behind the `PhaseGate` state machine (design.md > Components
// and Interfaces, Property 32).
//
// **Validates: Requirements 19.5, 19.7, 20.1, 20.2, 20.3, 20.4, 20.5, 20.6**
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/models/models.dart';

ApprovalRecord _approval({
  required String phase,
  required ApprovalDecision decision,
}) =>
    ApprovalRecord(
      phase: phase,
      artifact: 'audit-report.md',
      decision: decision,
      approver: 'jane.doe',
      timestamp: DateTime.utc(2025, 1, 15, 10, 30),
    );

void main() {
  group('PhaseGateState.canAdvance', () {
    test('advances when all required artifacts are produced and the phase '
        'has an approved decision', () {
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: const {'audit-report.md', 'icon-inventory.json'},
        producedArtifacts: const {'audit-report.md', 'icon-inventory.json'},
        approvals: [
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.approved),
        ],
      );

      expect(state.canAdvance(), isTrue);
    });

    test('does not advance when a required artifact is missing, even with '
        'an approved decision for the phase', () {
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: const {'audit-report.md', 'icon-inventory.json'},
        producedArtifacts: const {'audit-report.md'},
        approvals: [
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.approved),
        ],
      );

      expect(state.canAdvance(), isFalse);
    });

    test('does not advance when artifacts are complete but no approval '
        'record exists for the phase', () {
      const state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: {'audit-report.md'},
        producedArtifacts: {'audit-report.md'},
        approvals: [],
      );

      expect(state.canAdvance(), isFalse);
    });

    test('does not advance when the only decision recorded for the phase '
        'is changesRequested', () {
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: const {'audit-report.md'},
        producedArtifacts: const {'audit-report.md'},
        approvals: [
          _approval(
              phase: 'phase-1-audit',
              decision: ApprovalDecision.changesRequested),
        ],
      );

      expect(state.canAdvance(), isFalse);
    });

    test('does not advance when the only decision recorded for the phase '
        'is rejected', () {
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: const {'audit-report.md'},
        producedArtifacts: const {'audit-report.md'},
        approvals: [
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.rejected),
        ],
      );

      expect(state.canAdvance(), isFalse);
    });

    test('advances once a later approved decision follows an earlier '
        'rejected decision for the same phase', () {
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: const {'audit-report.md'},
        producedArtifacts: const {'audit-report.md'},
        approvals: [
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.rejected),
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.approved),
        ],
      );

      expect(state.canAdvance(), isTrue);
    });

    test('ignores an approved decision recorded for a different phase', () {
      final state = PhaseGateState(
        currentPhase: 'phase-2-icons',
        requiredArtifacts: const {'icon-mapping-report.json'},
        producedArtifacts: const {'icon-mapping-report.json'},
        approvals: [
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.approved),
        ],
      );

      expect(state.canAdvance(), isFalse);
    });

    test('advances with no required artifacts and an approved decision',
        () {
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: const {},
        producedArtifacts: const {},
        approvals: [
          _approval(
              phase: 'phase-1-audit', decision: ApprovalDecision.approved),
        ],
      );

      expect(state.canAdvance(), isTrue);
    });
  });
}
