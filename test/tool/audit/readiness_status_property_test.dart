// Property-based test for Property 35 (task 40.4):
//
//   "Platform readiness status is a deterministic function of build outcome
//   and unresolved failures"
//
// **Validates: Requirements 21.5**
//
// For ANY combination of `releaseBuildSucceeded`/`hasUnresolvedPlatformFailure`
// booleans, `ReadinessStatus.label` always resolves to exactly the label
// dictated by the truth table in design.md:
//   - `notReady` when the build did not succeed (regardless of the other
//     flag).
//   - `readyWithOutstandingManualSteps` when the build succeeded but an
//     unresolved platform failure remains.
//   - `readyForSubmission` when the build succeeded and no unresolved
//     platform failure remains.
//
// `platform` doesn't participate in the truth table at all — it's just a
// tag identifying which platform the status describes — so this test fixes
// it at `ReadinessPlatform.android` for every generated combination rather
// than generating it.
//
// `ReadinessStatus.label` is a plain, synchronous getter with no `Widget`/
// `WidgetTester` involved, so (as with `triage_decision_property_test.dart`)
// this file uses `Glados2<bool, bool>.test()` directly rather than nesting
// `glados` inside `testWidgets`.
import 'package:glados/glados.dart';

import '../../../tool/audit/models/enums.dart';
import '../../../tool/audit/models/readiness_status.dart';

void main() {
  group(
    'Property 35: ReadinessStatus.label is a deterministic function of '
    'releaseBuildSucceeded and hasUnresolvedPlatformFailure',
    () {
      Glados2<bool, bool>(any.bool, any.bool).test(
        'label matches the build-outcome/unresolved-failure truth table',
        (releaseBuildSucceeded, hasUnresolvedPlatformFailure) {
          final status = ReadinessStatus(
            platform: ReadinessPlatform.android,
            releaseBuildSucceeded: releaseBuildSucceeded,
            hasUnresolvedPlatformFailure: hasUnresolvedPlatformFailure,
          );

          final ReadinessLabel expectedLabel;
          if (!releaseBuildSucceeded) {
            expectedLabel = ReadinessLabel.notReady;
          } else if (hasUnresolvedPlatformFailure) {
            expectedLabel = ReadinessLabel.readyWithOutstandingManualSteps;
          } else {
            expectedLabel = ReadinessLabel.readyForSubmission;
          }

          expect(status.label, equals(expectedLabel));
        },
      );
    },
  );
}
