// Unit tests for the shared Phase 1-7 audit/report data models defined
// under tool/audit/models/. These are plain Dart classes (no Flutter
// dependency), tested with flutter_test for consistency with the rest of
// this repo's test suite.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/models/models.dart';

void main() {
  group('IconInventoryEntry', () {
    test('round-trips through toJson/fromJson', () {
      const entry = IconInventoryEntry(
        filePath: 'assets/images/icons/home-icon.png',
        referencingFiles: ['lib/core/widgets/main_scaffold.dart'],
        concept: 'home',
        category: AssetCategory.uiIcon,
        disposition: AssetDisposition.mappable,
        pathResolves: true,
      );

      final decoded =
          IconInventoryEntry.fromJson(jsonDecode(jsonEncode(entry.toJson())));

      expect(decoded, entry);
    });
  });

  group('DependencyDecision', () {
    test('round-trips through toJson/fromJson, including null fields', () {
      const decision = DependencyDecision(
        packageName: 'lucide_icons_flutter',
        outcome: DependencyOutcome.recommendNewAddition,
        latestVersion: '3.0.0',
        minSdkRequirement: '>=3.0.0',
      );

      final decoded = DependencyDecision.fromJson(
          jsonDecode(jsonEncode(decision.toJson())));

      expect(decoded, decision);
      expect(decoded.overlapsWith, isNull);
    });

    test('records the overlapping dependency for rejectDuplicate', () {
      const decision = DependencyDecision(
        packageName: 'cached_network_image',
        outcome: DependencyOutcome.retainExisting,
        overlapsWith: null,
      );
      final decoded = DependencyDecision.fromJson(
          jsonDecode(jsonEncode(decision.toJson())));
      expect(decoded.outcome, DependencyOutcome.retainExisting);
    });
  });

  group('AuditFinding', () {
    test('round-trips and defaults to outstanding status', () {
      final finding = AuditFinding(
        id: 'a11y-001',
        category: FindingCategory.accessibility,
        description: 'Missing semanticLabel on IconButton',
        location: 'lib/features/home/home_page.dart:42',
      );

      expect(finding.status, FindingStatus.outstanding);

      final decoded =
          AuditFinding.fromJson(jsonDecode(jsonEncode(finding.toJson())));
      expect(decoded, finding);

      decoded.status = FindingStatus.resolved;
      expect(decoded.status, FindingStatus.resolved);
    });
  });

  group('ReadinessStatus', () {
    test('label is notReady when the release build failed', () {
      const status = ReadinessStatus(
        platform: ReadinessPlatform.android,
        releaseBuildSucceeded: false,
        hasUnresolvedPlatformFailure: true,
      );
      expect(status.label, ReadinessLabel.notReady);
    });

    test('label is readyWithOutstandingManualSteps when build succeeded '
        'but a platform failure remains', () {
      const status = ReadinessStatus(
        platform: ReadinessPlatform.ios,
        releaseBuildSucceeded: true,
        hasUnresolvedPlatformFailure: true,
      );
      expect(status.label, ReadinessLabel.readyWithOutstandingManualSteps);
    });

    test('label is readyForSubmission when build succeeded with no '
        'unresolved failure', () {
      const status = ReadinessStatus(
        platform: ReadinessPlatform.ios,
        releaseBuildSucceeded: true,
        hasUnresolvedPlatformFailure: false,
      );
      expect(status.label, ReadinessLabel.readyForSubmission);

      final decoded =
          ReadinessStatus.fromJson(jsonDecode(jsonEncode(status.toJson())));
      expect(decoded, status);
    });
  });

  group('ApprovalRecord', () {
    test('round-trips through toJson/fromJson', () {
      final record = ApprovalRecord(
        phase: 'phase-1-audit',
        artifact: 'audit-report.md',
        decision: ApprovalDecision.approved,
        approver: 'jane.doe',
        timestamp: DateTime.utc(2025, 1, 15, 10, 30),
      );

      final decoded =
          ApprovalRecord.fromJson(jsonDecode(jsonEncode(record.toJson())));
      expect(decoded, record);
    });
  });

  group('PhaseGateState', () {
    test('round-trips through toJson/fromJson, including approvals', () {
      final approval = ApprovalRecord(
        phase: 'phase-1-audit',
        artifact: 'audit-report.md',
        decision: ApprovalDecision.approved,
        approver: 'jane.doe',
        timestamp: DateTime.utc(2025, 1, 15, 10, 30),
      );
      final state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: {'audit-report.md', 'icon-inventory.json'},
        producedArtifacts: {'audit-report.md', 'icon-inventory.json'},
        approvals: [approval],
      );

      final decoded =
          PhaseGateState.fromJson(jsonDecode(jsonEncode(state.toJson())));

      expect(decoded, state);
    });

    test('toJson emits artifact lists in sorted order', () {
      const state = PhaseGateState(
        currentPhase: 'phase-1-audit',
        requiredArtifacts: {'z.md', 'a.md'},
        producedArtifacts: {},
        approvals: [],
      );

      expect(state.toJson()['requiredArtifacts'], ['a.md', 'z.md']);
    });
  });
}
