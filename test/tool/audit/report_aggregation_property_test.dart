// Property-based test for Property 34 (task 40.2):
//
//   "Report aggregation is complete and internally consistent"
//
// **Validates: Requirements 20.8, 21.4, 21.7, 21.8**
//
// For any list of Accessibility_Report/Performance_Report/Compliance_Report
// findings each marked resolved or outstanding, the Final_Report's
// resolved-count plus outstanding-count always equals the total finding
// count, every finding appears in the Final_Report's listing exactly once,
// and the Phase 6 outstanding-issues list in the Final_Report always
// contains every failure recorded by Property 33's "record as known issue"
// path (and nothing else) — see design.md > Property 34.
//
// `aggregateFindings()` is a plain, synchronous function with no `Widget`/
// `WidgetTester` involved, so (as with `triage_decision_property_test.dart`
// and `readiness_status_property_test.dart`) this file uses `Glados`'s
// runner directly rather than nesting it inside `testWidgets`.
//
// GENERATING THE INPUT LISTS: `AuditFinding`/`TriageDecision` are plain
// classes, not enums, so rather than writing a `glados` generator for the
// whole object (which `combine*` could do, but would need as many
// generators as there are fields), each list is built *inside* the
// property function from a `glados`-generated list of simpler values —
// `List<FindingSeed>` (a `category`/`status` pair, via `combine2`) for the
// findings, and `List<TriageOutcome>` for the Phase 6 triage decisions —
// paired up with an index-derived `id`/`command`/`reason`/`description`/
// `location` so every entry is distinguishable. This mirrors the
// `Glados2<List<bool>, List<bool>>`-style approach used by other
// list-of-generated-data property tests in this codebase (e.g.
// `theme_preference_property_test.dart`'s `any.list(any.brightness)`).
//
// Property 1 below uses index-derived ids of the form `f-$i`, which are
// unique by construction, so `aggregateFindings()`'s de-duplication never
// triggers — this isolates the "complete and internally consistent" half
// of Property 34. Property 2 deliberately generates *repeated* ids (via a
// small id-pool modulo) to separately exercise the de-duplication rule
// documented on `aggregateFindings()`: duplicates collapse to their first
// occurrence, and the total count reflects only the unique ids.
import 'package:glados/glados.dart';

// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/models/triage_decision.dart about that barrel's pre-existing
// `DependencyOutcome` export collision. `report_aggregation.dart` itself
// imports these same three files directly rather than through the barrel,
// so this test does the same to avoid the collision.
import '../../../tool/audit/models/audit_finding.dart';
import '../../../tool/audit/models/enums.dart';
import '../../../tool/audit/models/report_aggregation.dart';
import '../../../tool/audit/models/triage_decision.dart';

/// A generated `category`/`status` pair for one findings-list entry. The
/// `id`/`description`/`location` fields of the resulting `AuditFinding`
/// are derived from the entry's index instead of being generated, since
/// Property 34 doesn't depend on their content.
class FindingSeed {
  final FindingCategory category;
  final FindingStatus status;

  const FindingSeed(this.category, this.status);

  @override
  String toString() => 'FindingSeed(category: $category, status: $status)';
}

extension _ReportAggregationAny on Any {
  Generator<FindingCategory> get findingCategory =>
      choose(FindingCategory.values);

  Generator<FindingStatus> get findingStatus => choose(FindingStatus.values);

  Generator<TriageOutcome> get triageOutcome => choose(TriageOutcome.values);

  Generator<FindingSeed> get findingSeed =>
      combine2(findingCategory, findingStatus, FindingSeed.new);
}

/// Builds a unique-id `AuditFinding` list from [seeds], one finding per
/// seed, at index [i] with id `f-$i`.
List<AuditFinding> _findingsFromSeeds(List<FindingSeed> seeds) => [
      for (var i = 0; i < seeds.length; i++)
        AuditFinding(
          id: 'f-$i',
          category: seeds[i].category,
          description: 'finding-$i',
          location: 'file_$i.dart:$i',
          status: seeds[i].status,
        ),
    ];

/// Builds a `TriageDecision` list from [outcomes], one decision per
/// outcome, at index [i].
List<TriageDecision> _triageFromOutcomes(List<TriageOutcome> outcomes) => [
      for (var i = 0; i < outcomes.length; i++)
        TriageDecision(
          outcome: outcomes[i],
          command: 'command-$i',
          reason: 'reason-$i',
        ),
    ];

void main() {
  group(
    'Property 34: report aggregation is complete and internally '
    'consistent',
    () {
      Glados2<List<FindingSeed>, List<TriageOutcome>>(
        any.list(any.findingSeed),
        any.list(any.triageOutcome),
      ).test(
        'resolvedCount + outstandingCount == totalCount, every finding '
        'appears exactly once, and phase6OutstandingIssues is exactly the '
        'recordAsKnownIssue subset in order — for unique-id findings',
        (seeds, outcomes) {
          final findings = _findingsFromSeeds(seeds);
          final phase6Triage = _triageFromOutcomes(outcomes);

          final result = aggregateFindings(findings, phase6Triage);

          // Ids are unique by construction (f-0, f-1, ...), so no
          // de-duplication should occur: totalCount equals the input
          // length.
          expect(result.totalCount, equals(findings.length));

          // resolvedCount + outstandingCount always equals totalCount.
          expect(
            result.resolvedCount + result.outstandingCount,
            equals(result.totalCount),
          );

          // Every input finding appears in the result's listing exactly
          // once (no drops, no duplicates, no fabricated entries).
          expect(result.findings.length, equals(findings.length));
          for (final finding in findings) {
            final occurrences =
                result.findings.where((f) => f == finding).length;
            expect(occurrences, equals(1),
                reason: 'finding $finding should appear exactly once in '
                    '${result.findings}');
          }

          // phase6OutstandingIssues contains exactly the recordAsKnownIssue
          // subset of phase6Triage, in original order, and nothing else.
          final expectedOutstanding = phase6Triage
              .where((t) => t.outcome == TriageOutcome.recordAsKnownIssue)
              .toList();
          expect(result.phase6OutstandingIssues, equals(expectedOutstanding));
          for (final issue in result.phase6OutstandingIssues) {
            expect(issue.outcome, equals(TriageOutcome.recordAsKnownIssue));
          }
        },
      );

      Glados2<List<FindingSeed>, int>(
        any.list(any.findingSeed),
        any.intInRange(1, 6),
        // Allow shrinking of both generated values together, so a failing
        // case shrinks towards the smallest reproducible seeds/poolSize
        // combination.
      ).test(
        'duplicate ids collapse to their first occurrence, and totalCount '
        'reflects only the unique ids',
        (seeds, poolSize) {
          // Deliberately reuses ids across a small pool of [poolSize]
          // distinct values (`dup-0` .. `dup-${poolSize - 1}`), so most
          // generated lists of more than `poolSize` seeds contain repeats.
          final findings = [
            for (var i = 0; i < seeds.length; i++)
              AuditFinding(
                id: 'dup-${i % poolSize}',
                category: seeds[i].category,
                description: 'finding-$i',
                location: 'file_$i.dart:$i',
                status: seeds[i].status,
              ),
          ];

          final result = aggregateFindings(findings, const []);

          // The independent oracle for "unique ids": the set of ids
          // actually generated, not the number of seeds.
          final uniqueIds = findings.map((f) => f.id).toSet();
          expect(result.totalCount, equals(uniqueIds.length));
          expect(result.findings.length, equals(uniqueIds.length));

          // resolvedCount + outstandingCount still equals totalCount even
          // when de-duplication has occurred.
          expect(
            result.resolvedCount + result.outstandingCount,
            equals(result.totalCount),
          );

          // Every unique id appears exactly once, and the kept finding is
          // the *first* one with that id from the original (pre-dedup)
          // list — later findings sharing the same id are dropped, not
          // merged or overwritten.
          for (final id in uniqueIds) {
            final matches = result.findings.where((f) => f.id == id);
            expect(matches.length, equals(1));

            final firstOriginal =
                findings.firstWhere((f) => f.id == id);
            expect(matches.single, equals(firstOriginal));
          }
        },
      );
    },
  );
}
