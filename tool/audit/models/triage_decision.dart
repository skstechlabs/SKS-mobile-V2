// Imported directly (rather than via models/models.dart) because the
// barrel currently re-exports a `DependencyOutcome` enum from both
// dependency_decision.dart and enums.dart, which fails to compile — a
// pre-existing issue in that shared barrel, unrelated to this file and left
// for the task that owns it.
import 'enums.dart' show TriageOutcome;

/// The outcome of triaging one Phase 6 command/build failure, plus the
/// facts needed to act on it or report it.
///
/// [command] and [reason] are always carried regardless of [outcome] — the
/// reason differs by outcome ("why it's safe to fix and re-run" vs. "why
/// this is a pre-existing, unrelated failure") but a single uniform shape
/// keeps [triageFailure] simple and keeps every triaged failure available
/// for Phase 7 aggregation (Property 34), not just the ones that end up
/// recorded as known issues.
///
/// See design.md > Property 33, and Requirement 20.7.
class TriageDecision {
  final TriageOutcome outcome;

  /// The Phase 6 command/build step that failed, e.g. `flutter analyze` or
  /// `flutter test test/widget_test.dart`.
  final String command;

  /// Why [outcome] was chosen: the root cause when [outcome] is
  /// [TriageOutcome.fixAndRerun], or why the failure is pre-existing and
  /// unrelated to this initiative when [outcome] is
  /// [TriageOutcome.recordAsKnownIssue] (Requirement 20.7b).
  final String reason;

  const TriageDecision({
    required this.outcome,
    required this.command,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
        'outcome': outcome.name,
        'command': command,
        'reason': reason,
      };

  factory TriageDecision.fromJson(Map<String, dynamic> json) {
    return TriageDecision(
      outcome: TriageOutcome.values.byName(json['outcome'] as String),
      command: json['command'] as String,
      reason: json['reason'] as String,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TriageDecision &&
          runtimeType == other.runtimeType &&
          outcome == other.outcome &&
          command == other.command &&
          reason == other.reason;

  @override
  int get hashCode => Object.hash(outcome, command, reason);

  @override
  String toString() =>
      'TriageDecision(outcome: $outcome, command: $command, '
      'reason: $reason)';
}

/// Decides the remediation path for one Phase 6 command/build failure.
///
/// Per design.md's Property 33 and Requirement 20.7: returns
/// [TriageOutcome.fixAndRerun] when [causedByThisInitiative] is `true`
/// ("fix the cause and re-run"), and [TriageOutcome.recordAsKnownIssue]
/// when it is `false` ("record as a known outstanding issue naming the
/// command and reason"). [command] and [reason] are carried through on the
/// returned [TriageDecision] either way. Pure and synchronous — it makes no
/// decision beyond this boolean; it does not itself run any command, apply
/// any fix, or write any report. Always returns exactly one of the two
/// outcomes, never null and never both.
TriageDecision triageFailure({
  required String command,
  required String reason,
  required bool causedByThisInitiative,
}) {
  return TriageDecision(
    outcome: causedByThisInitiative
        ? TriageOutcome.fixAndRerun
        : TriageOutcome.recordAsKnownIssue,
    command: command,
    reason: reason,
  );
}
