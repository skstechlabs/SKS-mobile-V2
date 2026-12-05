// Unit tests for the pure scanning/rendering logic in
// tool/audit/perf_scan.dart (Requirements 15.1, 15.4, 15.5). File I/O
// (walking lib/**, writing the report) is intentionally left untested here —
// these tests exercise the heuristic detection against in-memory source
// snippets so the cases stay precise and don't depend on the real lib/
// tree's contents.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/perf_scan.dart';
// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/perf_scan.dart about that barrel's pre-existing export
// collision, which is unrelated to this scan.
import '../../../tool/audit/models/audit_finding.dart';
import '../../../tool/audit/models/enums.dart';

void main() {
  group('scanUndisposedResources', () {
    // Validates: Requirements 15.1
    test('flags a controller field with no dispose() method at all', () {
      const source = '''
class _FooState extends State<Foo> {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }
}
''';

      final hits = scanUndisposedResources(source);

      expect(hits, hasLength(1));
      expect(hits.single.type, 'AnimationController');
      expect(hits.single.name, '_controller');
      expect(hits.single.className, '_FooState');
      expect(hits.single.hasDisposeMethod, isFalse);
    });

    // Validates: Requirements 15.1
    test('flags a controller field never released inside dispose()', () {
      const source = '''
class _FooState extends State<Foo> {
  late AnimationController _controller;
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
''';

      final hits = scanUndisposedResources(source);

      expect(hits, hasLength(1));
      expect(hits.single.name, '_scroll');
      expect(hits.single.type, 'ScrollController');
      expect(hits.single.hasDisposeMethod, isTrue);
    });

    // Validates: Requirements 15.1
    test('does not flag a controller disposed directly in dispose()', () {
      const source = '''
class _FooState extends State<Foo> {
  late AnimationController _controller;
  StreamSubscription<int>? _sub;
  Timer? _timer;

  @override
  void dispose() {
    _controller.dispose();
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }
}
''';

      expect(scanUndisposedResources(source), isEmpty);
    });

    // Validates: Requirements 15.1
    test('does not flag a field with an inferred type disposed via loop', () {
      const source = '''
class _FooState extends State<Foo> {
  final _nameCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();

  @override
  void dispose() {
    for (final c in [_nameCtrl, _ageCtrl]) c.dispose();
    super.dispose();
  }
}
''';

      expect(scanUndisposedResources(source), isEmpty);
    });

    // Validates: Requirements 15.1
    test('does not flag resources outside a State<...> class', () {
      const source = '''
class ConnectivityService {
  StreamSubscription<int>? _subscription;
}
''';

      expect(scanUndisposedResources(source), isEmpty);
    });

    // Validates: Requirements 15.1
    test('reports the declaration line number', () {
      const source = '''
class _FooState extends State<Foo> {
  late Timer _timer;
}
''';

      final hits = scanUndisposedResources(source);
      expect(hits.single.line, 2);
    });
  });

  group('scanEagerLists', () {
    // Validates: Requirements 15.4
    test('flags a ListView(children: [...]) literal with more than 20 items', () {
      final items = List.generate(21, (i) => 'Text("$i")').join(', ');
      final source = 'final w = ListView(children: [$items]);';

      final hits = scanEagerLists(source);

      expect(hits, hasLength(1));
      expect(hits.single.widgetName, 'ListView');
      expect(hits.single.childCount, 21);
    });

    // Validates: Requirements 15.4
    test('does not flag a list literal with 20 or fewer items', () {
      final items = List.generate(20, (i) => 'Text("$i")').join(', ');
      final source = 'final w = Column(children: [$items]);';

      expect(scanEagerLists(source), isEmpty);
    });

    // Validates: Requirements 15.4
    test('does not flag ListView.builder', () {
      final items = List.generate(30, (i) => 'Text("$i")').join(', ');
      final source = '''
final w = ListView.builder(
  itemCount: 30,
  itemBuilder: (context, i) => Text("$items"),
);
''';

      expect(scanEagerLists(source), isEmpty);
    });

    // Validates: Requirements 15.4
    test('counts top-level children only, ignoring commas nested inside child widget constructors', () {
      final items = List.generate(21, (i) => 'Padding(padding: EdgeInsets.all(8), child: Text("$i"))').join(', ');
      final source = 'final w = Column(children: [$items]);';

      // 21 top-level children even though each has internal commas; a naive
      // comma-split would wildly overcount (each item has 2 internal commas).
      final hits = scanEagerLists(source);
      expect(hits, hasLength(1));
      expect(hits.single.childCount, 21);
    });
  });

  group('scanUngatedPrints', () {
    // Validates: Requirements 15.5
    test('flags a print( call with no nearby kDebugMode guard', () {
      const source = '''
void foo() {
  print('hello');
}
''';

      final hits = scanUngatedPrints(source);
      expect(hits, hasLength(1));
      expect(hits.single.line, 2);
    });

    // Validates: Requirements 15.5
    test('does not flag a print( call gated behind if (kDebugMode)', () {
      const source = '''
void foo() {
  if (kDebugMode) {
    print('hello');
  }
}
''';

      expect(scanUngatedPrints(source), isEmpty);
    });

    // Validates: Requirements 15.5
    test('does not flag debugPrint( calls', () {
      const source = '''
void foo() {
  debugPrint('hello');
}
''';

      expect(scanUngatedPrints(source), isEmpty);
    });
  });

  group('scanImageAssetDisplaySizes', () {
    // Validates: Requirements 15.9
    test('extracts the literal asset path and width/height from a direct call', () {
      const source = '''
Image.asset(
  'assets/images/icons/notification-icon.png',
  width: 38,
  height: 38,
  fit: BoxFit.contain,
)
''';

      final hits = scanImageAssetDisplaySizes(source);

      expect(hits, hasLength(1));
      expect(hits.single.assetPath, 'assets/images/icons/notification-icon.png');
      expect(hits.single.width, 38.0);
      expect(hits.single.height, 38.0);
    });

    // Validates: Requirements 15.9
    test('records a width-only call site without fabricating a height', () {
      const source = "Image.asset('assets/images/icons/home-icon.png', width: 64)";

      final hits = scanImageAssetDisplaySizes(source);

      expect(hits.single.width, 64.0);
      expect(hits.single.height, isNull);
    });

    // Validates: Requirements 15.9
    test('skips a call whose asset path is a variable, not a literal', () {
      const source = "Image.asset(iconPath, width: 64, height: 64)";

      expect(scanImageAssetDisplaySizes(source), isEmpty);
    });

    // Validates: Requirements 15.9
    test('does not fabricate a size when width/height is a variable expression', () {
      const source = "Image.asset('assets/images/icons/meditation-icon.png', width: medIconSize)";

      final hits = scanImageAssetDisplaySizes(source);

      expect(hits.single.width, isNull);
      expect(hits.single.height, isNull);
    });
  });

  group('renderPerformanceReport', () {
    test('renders a "No findings." report when there are no findings', () {
      final report = renderPerformanceReport(const []);

      expect(report, contains('# Performance Report'));
      expect(report, contains('No findings.'));
    });

    test('renders one markdown table row per finding with file:line', () {
      final finding = AuditFinding(
        id: 'PERF-001',
        category: FindingCategory.performance,
        description: '`Timer` field `_timer` is declared in `_FooState` but it is never '
            "'.dispose()'/'.cancel()'ed in '_FooState.dispose()'.",
        location: 'lib/features/foo/foo_page.dart:42',
      );

      final report = renderPerformanceReport([finding]);

      expect(report, contains('PERF-001'));
      expect(report, contains('`lib/features/foo/foo_page.dart:42`'));
      expect(report, contains('outstanding'));
      expect(report, contains('1 finding(s) total.'));
    });
  });
}
