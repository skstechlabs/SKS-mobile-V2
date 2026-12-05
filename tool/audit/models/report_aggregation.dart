import 'audit_finding.dart';
import 'enums.dart';
import 'triage_decision.dart';

/// Result of aggregating findings across the Accessibility_Report,
/// Performance_Report, and Compliance_Report into the Phase 7 Final_Report.
///
/// [findings] is the deduplicated (by [AuditFinding.id]) listing used for
/// [resolvedCount]/[outstandingCount]/[totalCount] — see [aggregateFindings]
/// for how duplicates are handled. [phase6OutstandingIssues] is the subset
/// of the Phase 6 [TriageDecision]s whose outcome was
/// [TriageOutcome.recordAsKnownIssue] (Requirement 20.8), carried through
/// unchanged so the Final_Report can list each one's failed command and
/// recorded reason (Requirement 21.7).
///
/// See design.md > Property 34, and Requirements 20.8, 21.4, 21.7, 21.8.
class ReportAggregation {
  final List<AuditFinding> findings;
  final List<TriageDecision> phase6OutstandingIssues;

  const ReportAggregation({
    required this.findings,
    required this.phase6OutstandingIssues,
  });

  /// Count of [findings] with [FindingStatus.resolved].
  int get resolvedCount =>
      findings.where((f) => f.status == FindingStatus.resolved).length;

  /// Count of [findings] with [FindingStatus.outstanding].
  int get outstandingCount =>
      findings.where((f) => f.status == FindingStatus.outstanding).length;

  /// Total finding count. Always equals `resolvedCount + outstandingCount`
  /// (Property 34), since every `AuditFinding.status` is exactly one of
  /// [FindingStatus.resolved] or [FindingStatus.outstanding].
  int get totalCount => findings.length;

  /// [findings] filtered to a single report category, preserving order —
  /// used to render the Final_Report's per-report (Accessibility_Report /
  /// Performance_Report / Compliance_Report) breakdown.
  List<AuditFinding> findingsByCategory(FindingCategory category) =>
      findings.where((f) => f.category == category).toList();

  Map<String, dynamic> toJson() => {
        'findings': findings.map((f) => f.toJson()).toList(),
        'phase6OutstandingIssues':
            phase6OutstandingIssues.map((t) => t.toJson()).toList(),
      };

  factory ReportAggregation.fromJson(Map<String, dynamic> json) {
    return ReportAggregation(
      findings: (json['findings'] as List<dynamic>)
          .map((e) => AuditFinding.fromJson(e as Map<String, dynamic>))
          .toList(),
      phase6OutstandingIssues:
          (json['phase6OutstandingIssues'] as List<dynamic>)
              .map((e) => TriageDecision.fromJson(e as Map<String, dynamic>))
              .toList(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReportAggregation &&
          runtimeType == other.runtimeType &&
          _findingListEquals(findings, other.findings) &&
          _triageListEquals(
              phase6OutstandingIssues, other.phase6OutstandingIssues);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(findings), Object.hashAll(phase6OutstandingIssues));

  @override
  String toString() =>
      'ReportAggregation(resolvedCount: $resolvedCount, '
      'outstandingCount: $outstandingCount, totalCount: $totalCount, '
      'phase6OutstandingIssues: $phase6OutstandingIssues)';
}

/// Aggregates Phase 1/2 findings and Phase 6 triage decisions into the
/// Phase 7 Final_Report's finding-aggregation section.
///
/// Per design.md's Property 34: the returned [ReportAggregation.findings]
/// contains every entry of [findings] exactly once (deduplicated by
/// [AuditFinding.id] — two findings sharing an id are expected to be the
/// *same* finding, not two distinct ones, so only the first occurrence is
/// kept), so `resolvedCount + outstandingCount == totalCount` always holds.
/// [ReportAggregation.phase6OutstandingIssues] contains every entry of
/// [phase6Triage] whose `outcome` is [TriageOutcome.recordAsKnownIssue], in
/// the order given — this is the Phase 6 outstanding-issues list that must
/// contain every failure recorded by Property 33's "record as known issue"
/// path. Pure and synchronous: it reads only its arguments, never any
/// filesystem or report artifact.
///
/// See design.md > Property 34, and Requirements 21.4, 21.8.
ReportAggregation aggregateFindings(
  List<AuditFinding> findings,
  List<TriageDecision> phase6Triage,
) {
  final seenIds = <String>{};
  final deduped = <AuditFinding>[];
  for (final finding in findings) {
    if (seenIds.add(finding.id)) {
      deduped.add(finding);
    }
  }

  final outstandingIssues = phase6Triage
      .where((t) => t.outcome == TriageOutcome.recordAsKnownIssue)
      .toList();

  return ReportAggregation(
    findings: deduped,
    phase6OutstandingIssues: outstandingIssues,
  );
}

bool _findingListEquals(List<AuditFinding> a, List<AuditFinding> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _triageListEquals(List<TriageDecision> a, List<TriageDecision> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
