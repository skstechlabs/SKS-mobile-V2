// Unit tests for the pure rendering logic in tool/audit/dependency_scan.dart
// (task 4.3; Requirements 5.1, 5.4). File I/O and the pub.dev lookup are
// intentionally left untested here — these tests exercise
// renderDependencyReport directly against in-memory decision/version rows.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/dependency_scan.dart';
import '../../../tool/audit/models/dependency_decision.dart';
import '../../../tool/audit/models/enums.dart';

void main() {
  group('renderDependencyReport', () {
    test('renders both tables with zero rows when given empty input', () {
      final report = renderDependencyReport(const [], const []);

      expect(report, contains('# Dependency Report'));
      expect(report, contains('## Candidate library evaluation'));
      expect(report, contains('## Declared `pubspec.yaml` dependencies'));
      expect(report, contains('0 candidate libraries evaluated.'));
      expect(report, contains('0 declared dependencies listed.'));
    });

    test('renders a retained candidate with no overlap/version columns filled', () {
      const decision = DependencyDecision(
        packageName: 'go_router',
        outcome: DependencyOutcome.retainExisting,
      );

      final report = renderDependencyReport([decision], const []);

      expect(report, contains('`go_router`'));
      expect(report, contains('retain existing'));
    });

    test('renders a rejected-duplicate candidate with the overlapping dependency name', () {
      const decision = DependencyDecision(
        packageName: 'shadcn_flutter',
        outcome: DependencyOutcome.rejectDuplicate,
        overlapsWith: 'flutter',
      );

      final report = renderDependencyReport([decision], const []);

      expect(report, contains('`shadcn_flutter`'));
      expect(report, contains('reject duplicate'));
      expect(report, contains('`flutter`'));
    });

    test('renders a recommended-new-addition candidate with its version facts', () {
      const decision = DependencyDecision(
        packageName: 'lottie',
        outcome: DependencyOutcome.recommendNewAddition,
        latestVersion: '3.8.2',
        minSdkRequirement: '^3.13.0',
      );

      final report = renderDependencyReport([decision], const []);

      expect(report, contains('`lottie`'));
      expect(report, contains('recommend new addition'));
      expect(report, contains('3.8.2'));
      expect(report, contains('^3.13.0'));
    });

    test('renders one declared-dependency row with current/latest versions', () {
      final row = {
        'packageName': 'go_router',
        'currentVersion': '12.1.3',
        'latestVersion': '18.1.5',
        'isDev': 'false',
      };

      final report = renderDependencyReport(const [], [row]);

      expect(report, contains('`go_router`'));
      expect(report, contains('12.1.3'));
      expect(report, contains('18.1.5'));
      expect(report, contains('1 declared dependency listed.'));
    });

    test('renders "undetermined" for a declared dependency whose lookup failed', () {
      final row = {
        'packageName': 'flutter_localizations',
        'currentVersion': '0.0.0',
        'latestVersion': 'undetermined',
        'isDev': 'false',
      };

      final report = renderDependencyReport(const [], [row]);

      expect(report, contains('`flutter_localizations`'));
      expect(report, contains('undetermined'));
    });

    test('marks a dev dependency row as "yes"', () {
      final row = {
        'packageName': 'flutter_lints',
        'currentVersion': '3.0.2',
        'latestVersion': '6.0.0',
        'isDev': 'true',
      };

      final report = renderDependencyReport(const [], [row]);

      expect(report, contains('| `flutter_lints` | yes |'));
    });
  });
}
