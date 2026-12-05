// Unit tests for the pure scanning/rendering logic in
// tool/audit/a11y_scan.dart (Requirement 13.1). File I/O (walking lib/**,
// writing the report) is intentionally left untested here — these tests
// exercise the heuristic detection against in-memory source snippets so the
// cases stay precise and don't depend on the real lib/ tree's contents.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/a11y_scan.dart';
// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/a11y_scan.dart about that barrel's pre-existing export
// collision, which is unrelated to this scan.
import '../../../tool/audit/models/audit_finding.dart';
import '../../../tool/audit/models/enums.dart';

void main() {
  group('scanAccessibility — IconButton', () {
    test('flags an IconButton with no semanticLabel and no Semantics wrapper',
        () {
      const source = '''
Widget build(BuildContext context) {
  return IconButton(
    icon: const Icon(Icons.close),
    onPressed: () {},
  );
}
''';

      final hits = scanAccessibility(source);

      expect(hits, hasLength(1));
      expect(hits.single.widgetType, 'IconButton');
      expect(hits.single.line, 2);
    });

    test('does not flag an IconButton whose icon has a semanticLabel', () {
      const source = '''
IconButton(
  icon: const Icon(Icons.close, semanticLabel: 'Close'),
  onPressed: () {},
);
''';

      expect(scanAccessibility(source), isEmpty);
    });

    test('does not flag an IconButton wrapped in Semantics(...)', () {
      const source = '''
Semantics(
  label: 'Close dialog',
  child: IconButton(
    icon: const Icon(Icons.close),
    onPressed: () {},
  ),
);
''';

      expect(scanAccessibility(source), isEmpty);
    });

    test('does not flag an IconButton with a tooltip but no semanticLabel',
        () {
      // IconButton.tooltip is exposed to assistive technology via
      // Semantics(tooltip: ...) — see the note in a11y_scan.dart — so it is
      // an accepted alternative to semanticLabel for this widget only.
      const source = '''
IconButton(
  icon: const Icon(Icons.close),
  tooltip: 'Close',
  onPressed: () {},
);
''';

      expect(scanAccessibility(source), isEmpty);
    });

    test('matches named constructors like IconButton.filled', () {
      const source = '''
IconButton.filled(
  icon: const Icon(Icons.close),
  onPressed: () {},
);
''';

      final hits = scanAccessibility(source);
      expect(hits, hasLength(1));
      expect(hits.single.widgetType, 'IconButton');
    });
  });

  group('scanAccessibility — GestureDetector', () {
    test('flags a GestureDetector with no Semantics wrapper', () {
      const source = '''
GestureDetector(
  onTap: () {},
  child: const Icon(Icons.notifications),
);
''';

      final hits = scanAccessibility(source);

      expect(hits, hasLength(1));
      expect(hits.single.widgetType, 'GestureDetector');
      expect(hits.single.line, 1);
    });

    test('does not flag a GestureDetector wrapped in Semantics(...)', () {
      const source = '''
Semantics(
  label: 'Open notifications',
  button: true,
  child: GestureDetector(
    onTap: () {},
    child: const Icon(Icons.notifications),
  ),
);
''';

      expect(scanAccessibility(source), isEmpty);
    });

    test('reports accurate line numbers across multiple hits in one file',
        () {
      const source = '''
class A {
  Widget build(BuildContext context) {
    return Column(
      children: [
        IconButton(icon: const Icon(Icons.close), onPressed: () {}),
        GestureDetector(onTap: () {}, child: const Text('x')),
      ],
    );
  }
}
''';

      final hits = scanAccessibility(source);

      expect(hits, hasLength(2));
      expect(hits.map((h) => h.line), [5, 6]);
    });
  });

  group('renderAccessibilityReport', () {
    test('renders a "No findings." report when there are no findings', () {
      final report = renderAccessibilityReport(const []);

      expect(report, contains('# Accessibility Report'));
      expect(report, contains('No findings.'));
    });

    test('renders one markdown table row per finding with file:line', () {
      final finding = AuditFinding(
        id: 'A11Y-001',
        category: FindingCategory.accessibility,
        description: 'IconButton has no semanticLabel and is not wrapped '
            'in Semantics(...) — screen readers cannot describe its action.',
        location: 'lib/core/widgets/main_scaffold.dart:182',
      );

      final report = renderAccessibilityReport([finding]);

      expect(report, contains('A11Y-001'));
      expect(
          report, contains('`lib/core/widgets/main_scaffold.dart:182`'));
      expect(report, contains('outstanding'));
      expect(report, contains('1 finding(s) total.'));
    });
  });
}
