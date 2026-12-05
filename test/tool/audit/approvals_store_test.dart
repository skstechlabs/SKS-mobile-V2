// Unit tests for `tool/audit/approvals_store.dart` — the read/write
// utility for `docs/modernization/approvals.json`. Each test operates
// against a temporary directory rather than the repo's real approvals
// file, so these tests never mutate real approval history.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/approvals_store.dart';
import '../../../tool/audit/models/models.dart';

void main() {
  late Directory tempRepo;

  setUp(() {
    tempRepo = Directory.systemTemp.createTempSync('approvals_store_test_');
  });

  tearDown(() {
    tempRepo.deleteSync(recursive: true);
  });

  group('loadApprovals', () {
    test('returns an empty list when approvals.json does not exist yet', () {
      expect(loadApprovals(repoRoot: tempRepo.path), isEmpty);
    });

    test('returns an empty list when approvals.json is initialized as []',
        () {
      final file = approvalsFile(repoRoot: tempRepo.path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('[]\n');

      expect(loadApprovals(repoRoot: tempRepo.path), isEmpty);
    });

    test('parses previously recorded ApprovalRecord entries', () {
      final file = approvalsFile(repoRoot: tempRepo.path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('''
[
  {
    "phase": "phase-1-audit",
    "artifact": "audit-report.md",
    "decision": "approved",
    "approver": "jane.doe",
    "timestamp": "2025-01-15T10:30:00.000Z"
  }
]
''');

      final loaded = loadApprovals(repoRoot: tempRepo.path);

      expect(loaded, hasLength(1));
      expect(loaded.single.phase, 'phase-1-audit');
      expect(loaded.single.decision, ApprovalDecision.approved);
    });
  });

  group('appendApproval', () {
    test('creates docs/modernization/approvals.json when absent', () {
      final record = ApprovalRecord(
        phase: 'phase-1-audit',
        artifact: 'audit-report.md',
        decision: ApprovalDecision.approved,
        approver: 'jane.doe',
        timestamp: DateTime.utc(2025, 1, 15, 10, 30),
      );

      final result = appendApproval(record, repoRoot: tempRepo.path);

      expect(result, [record]);
      expect(approvalsFile(repoRoot: tempRepo.path).existsSync(), isTrue);
      expect(loadApprovals(repoRoot: tempRepo.path), [record]);
    });

    test('preserves previously recorded entries (append-only)', () {
      final first = ApprovalRecord(
        phase: 'phase-1-audit',
        artifact: 'audit-report.md',
        decision: ApprovalDecision.changesRequested,
        approver: 'jane.doe',
        timestamp: DateTime.utc(2025, 1, 15, 10, 30),
      );
      final second = ApprovalRecord(
        phase: 'phase-1-audit',
        artifact: 'audit-report.md',
        decision: ApprovalDecision.approved,
        approver: 'jane.doe',
        timestamp: DateTime.utc(2025, 1, 16, 9, 0),
      );

      appendApproval(first, repoRoot: tempRepo.path);
      final result = appendApproval(second, repoRoot: tempRepo.path);

      expect(result, [first, second]);
      expect(loadApprovals(repoRoot: tempRepo.path), [first, second]);
    });
  });
}
