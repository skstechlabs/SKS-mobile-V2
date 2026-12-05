import 'approval_record.dart';
import 'enums.dart';

/// Snapshot of one phase's progress against the `PhaseGate` state machine.
///
/// [canAdvance] is the pure decision function backing that state machine —
/// it never performs I/O itself; `tool/audit/approvals_store.dart` is the
/// read/write utility that loads/appends the `ApprovalRecord`s this class
/// is constructed with from `docs/modernization/approvals.json`.
///
/// See design.md > Components and Interfaces, and Property 32, and
/// Requirements 19.5, 19.7, 20.1-20.6.
class PhaseGateState {
  final String currentPhase;
  final Set<String> requiredArtifacts;
  final Set<String> producedArtifacts;
  final List<ApprovalRecord> approvals;

  const PhaseGateState({
    required this.currentPhase,
    required this.requiredArtifacts,
    required this.producedArtifacts,
    required this.approvals,
  });

  /// Whether this phase may advance to the next one.
  ///
  /// Per design.md's `PhaseGate.canAdvance(phaseState)` and Property 32:
  /// `true` if and only if every required artifact for [currentPhase] has
  /// been produced AND at least one [ApprovalRecord] for [currentPhase] has
  /// `decision == ApprovalDecision.approved`. Any `changesRequested` or
  /// `rejected` decision — with no later `approved` decision — always
  /// yields `false`; a missing artifact always yields `false` regardless of
  /// approval status. Pure and synchronous: it reads only the fields of
  /// this already-constructed snapshot, never the filesystem.
  bool canAdvance() =>
      requiredArtifacts.difference(producedArtifacts).isEmpty &&
      approvals.any((a) =>
          a.phase == currentPhase && a.decision == ApprovalDecision.approved);

  Map<String, dynamic> toJson() => {
        'currentPhase': currentPhase,
        'requiredArtifacts': requiredArtifacts.toList()..sort(),
        'producedArtifacts': producedArtifacts.toList()..sort(),
        'approvals': approvals.map((a) => a.toJson()).toList(),
      };

  factory PhaseGateState.fromJson(Map<String, dynamic> json) {
    return PhaseGateState(
      currentPhase: json['currentPhase'] as String,
      requiredArtifacts: (json['requiredArtifacts'] as List<dynamic>)
          .map((e) => e as String)
          .toSet(),
      producedArtifacts: (json['producedArtifacts'] as List<dynamic>)
          .map((e) => e as String)
          .toSet(),
      approvals: (json['approvals'] as List<dynamic>)
          .map((e) => ApprovalRecord.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PhaseGateState &&
          runtimeType == other.runtimeType &&
          currentPhase == other.currentPhase &&
          _setEquals(requiredArtifacts, other.requiredArtifacts) &&
          _setEquals(producedArtifacts, other.producedArtifacts) &&
          _listEquals(approvals, other.approvals);

  @override
  int get hashCode => Object.hash(
        currentPhase,
        Object.hashAllUnordered(requiredArtifacts),
        Object.hashAllUnordered(producedArtifacts),
        Object.hashAll(approvals),
      );

  @override
  String toString() =>
      'PhaseGateState(currentPhase: $currentPhase, '
      'requiredArtifacts: $requiredArtifacts, '
      'producedArtifacts: $producedArtifacts, approvals: $approvals)';
}

bool _setEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

bool _listEquals(List<ApprovalRecord> a, List<ApprovalRecord> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
