// Unit tests for the pure `triageFailure` decision function in
// tool/audit/models/triage_decision.dart (Requirement 20.7, Property 33).
import 'package:flutter_test/flutter_test.dart';

// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/models/triage_decision.dart about that barrel's pre-existing
// export collision, which is unrelated to this function.
import '../../../tool/audit/models/enums.dart';
import '../../../tool/audit/models/triage_decision.dart';

void main() {
  group('triageFailure', () {
    test('selects fixAndRerun when the failure was caused by this '
        'initiative', () {
      final decision = triageFailure(
        command: 'flutter analyze',
        reason: 'New lint error introduced by the DesignTokens refactor.',
        causedByThisInitiative: true,
      );

      expect(decision.outcome, TriageOutcome.fixAndRerun);
      expect(decision.command, 'flutter analyze');
      expect(
        decision.reason,
        'New lint error introduced by the DesignTokens refactor.',
      );
    });

    test('selects recordAsKnownIssue when the failure is pre-existing and '
        'unrelated to this initiative', () {
      final decision = triageFailure(
        command: 'flutter test test/widget_test.dart',
        reason: 'Pre-existing boilerplate counter test unrelated to the '
            'modernization changes.',
        causedByThisInitiative: false,
      );

      expect(decision.outcome, TriageOutcome.recordAsKnownIssue);
      expect(decision.command, 'flutter test test/widget_test.dart');
      expect(
        decision.reason,
        'Pre-existing boilerplate counter test unrelated to the '
        'modernization changes.',
      );
    });

    test('always returns one of exactly the two defined outcomes, never a '
        'third state', () {
      for (final causedByThisInitiative in [true, false]) {
        final decision = triageFailure(
          command: 'flutter test',
          reason: 'reason',
          causedByThisInitiative: causedByThisInitiative,
        );

        expect(
          TriageOutcome.values.contains(decision.outcome),
          isTrue,
        );
        expect(
          decision.outcome,
          anyOf(TriageOutcome.fixAndRerun, TriageOutcome.recordAsKnownIssue),
        );
      }
    });

    test('equality and toString are value-based', () {
      final a = triageFailure(
        command: 'flutter pub get',
        reason: 'reason',
        causedByThisInitiative: false,
      );
      final b = triageFailure(
        command: 'flutter pub get',
        reason: 'reason',
        causedByThisInitiative: false,
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), contains('recordAsKnownIssue'));
    });

    test('round-trips through toJson/fromJson', () {
      final decision = triageFailure(
        command: 'flutter build apk --release',
        reason: 'Signing config missing; pre-existing and out of scope.',
        causedByThisInitiative: false,
      );

      final restored = TriageDecision.fromJson(decision.toJson());

      expect(restored, decision);
    });
  });
}
