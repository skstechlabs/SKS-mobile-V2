// Property-based test for Property 33 (task 35.4):
//
//   "Phase 6 failure triage always selects the correct remediation path"
//
// **Validates: Requirements 20.7**
//
// This generalizes `triage_decision_test.dart`'s example-based unit tests
// (task 35.3) into an actual property: for ANY `command`/`reason` strings
// and `causedByThisInitiative` boolean, `triageFailure()` always returns
// exactly the outcome dictated by `causedByThisInitiative` — `fixAndRerun`
// when `true`, `recordAsKnownIssue` when `false`, never the other one and
// never null — and always echoes `command`/`reason` back unchanged.
//
// `triageFailure()` is a plain, synchronous function with no `Widget`/
// `WidgetTester` involved, so unlike the `glados`-in-`testWidgets` house
// pattern used elsewhere (see `test/core/widgets/text_scaling_property_test
// .dart`'s file-level note on why `Glados(...).test()` can't be nested
// inside a `WidgetTester`-bearing test), this file uses `Glados3.test()`
// directly — the same approach as the other non-widget `glados` test,
// `test/core/theme/design_tokens_contrast_property_test.dart`.
import 'package:glados/glados.dart';

// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/models/triage_decision.dart about that barrel's pre-existing
// export collision, which is unrelated to this function.
import '../../../tool/audit/models/enums.dart';
import '../../../tool/audit/models/triage_decision.dart';

void main() {
  group('Property 33: triageFailure() always selects the outcome dictated '
      'by causedByThisInitiative, and never drops/mutates command or '
      'reason', () {
    // `any.letterOrDigits` can generate the empty string as well as
    // arbitrary non-empty alphanumeric strings, so both edge cases are
    // covered without needing a separate generator.
    Glados3<String, String, bool>(
      any.letterOrDigits,
      any.letterOrDigits,
      any.bool,
    ).test(
      'outcome matches causedByThisInitiative, command/reason are echoed '
      'back unchanged',
      (command, reason, causedByThisInitiative) {
        final decision = triageFailure(
          command: command,
          reason: reason,
          causedByThisInitiative: causedByThisInitiative,
        );

        // Exactly the outcome dictated by causedByThisInitiative — never
        // the other one, never null (a non-nullable field already
        // precludes null, but the explicit check documents the intent).
        final expectedOutcome = causedByThisInitiative
            ? TriageOutcome.fixAndRerun
            : TriageOutcome.recordAsKnownIssue;
        expect(decision.outcome, equals(expectedOutcome));
        expect(decision.outcome, isNotNull);

        // command/reason are always carried through unchanged, regardless
        // of which outcome was chosen.
        expect(decision.command, equals(command));
        expect(decision.reason, equals(reason));
      },
    );
  });
}
