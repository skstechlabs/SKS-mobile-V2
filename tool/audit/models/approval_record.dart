import 'enums.dart';

/// One append-only entry in `docs/modernization/approvals.json` — the
/// backing store for the `PhaseGateState` state machine.
///
/// See design.md > "Where artifacts live" and > Data Models, and
/// Requirements 19.5, 19.7, 20.1-20.6.
class ApprovalRecord {
  final String phase;
  final String artifact;
  final ApprovalDecision decision;
  final String approver;
  final DateTime timestamp;

  const ApprovalRecord({
    required this.phase,
    required this.artifact,
    required this.decision,
    required this.approver,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'phase': phase,
        'artifact': artifact,
        'decision': decision.name,
        'approver': approver,
        'timestamp': timestamp.toIso8601String(),
      };

  factory ApprovalRecord.fromJson(Map<String, dynamic> json) {
    return ApprovalRecord(
      phase: json['phase'] as String,
      artifact: json['artifact'] as String,
      decision: ApprovalDecision.values.byName(json['decision'] as String),
      approver: json['approver'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ApprovalRecord &&
          runtimeType == other.runtimeType &&
          phase == other.phase &&
          artifact == other.artifact &&
          decision == other.decision &&
          approver == other.approver &&
          timestamp == other.timestamp;

  @override
  int get hashCode =>
      Object.hash(phase, artifact, decision, approver, timestamp);

  @override
  String toString() =>
      'ApprovalRecord(phase: $phase, artifact: $artifact, '
      'decision: $decision, approver: $approver, timestamp: $timestamp)';
}
