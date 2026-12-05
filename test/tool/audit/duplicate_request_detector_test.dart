// Unit tests for the pure scanning logic in
// tool/audit/duplicate_request_detector.dart (Requirement 15.10). File I/O
// (walking lib/**, writing the report) is intentionally left untested here —
// these tests exercise the heuristic detection against in-memory source
// snippets so the cases stay precise and don't depend on the real lib/
// tree's contents.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/duplicate_request_detector.dart';
// Imported directly (not via models/models.dart) — see the comment in
// tool/audit/perf_scan.dart about that barrel's pre-existing export
// collision, which is unrelated to this scan.
import '../../../tool/audit/models/enums.dart';

void main() {
  group('scanDuplicateDataRequests', () {
    // Validates: Requirements 15.10
    test('flags the same repository call made in initState() and didChangeDependencies()', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _userRepository.fetchProfile(widget.userId);
  }

  @override
  Widget build(BuildContext context) {
    return Container();
  }
}
''';

      final hits = scanDuplicateDataRequests(source);

      expect(hits, hasLength(1));
      expect(hits.single.className, '_ProfileState');
      expect(hits.single.callSignature, '_userRepository.fetchProfile(widget.userId)');
      expect(hits.single.lines, hasLength(2));
    });

    // Validates: Requirements 15.10
    test('does not flag a single call to a data-request-like method', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('does not flag calls with different argument text', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _userRepository.fetchProfile(widget.otherUserId);
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('does not flag calls to different methods', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
    _userRepository.fetchSettings(widget.userId);
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('does not flag a method call that is not data-request-like', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _logger.info('starting');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _logger.info('starting');
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('flags a duplicate matched only by a repository/service-like receiver name', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.sync();
  }

  @override
  Widget build(BuildContext context) {
    _userRepository.sync();
    return Container();
  }
}
''';

      final hits = scanDuplicateDataRequests(source);

      expect(hits, hasLength(1));
      expect(hits.single.callSignature, '_userRepository.sync()');
    });

    // Validates: Requirements 15.10
    test('excludes a duplicate call reachable only from RefreshIndicator.onRefresh', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        await _userRepository.fetchProfile(widget.userId);
      },
      child: ListView(),
    );
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('excludes duplicate calls reachable only from two different onXxx: UI handlers', () {
      // A list row's onTap and its trailing button's onPressed both
      // triggering the same action is normal UI design (e.g.
      // lib/features/audio/playlist_screen.dart's tap-to-play row), not an
      // excessive-network-call defect.
      const source = '''
class _PlaylistState extends State<Playlist> {
  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: () async {
        await _audioService.playSong(widget.songs, index);
      },
      trailing: IconButton(
        onPressed: () async {
          await _audioService.playSong(widget.songs, index);
        },
      ),
    );
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('does not flag resources outside a State<...> class', () {
      const source = '''
class ProfileRepository {
  void fetchProfile(String id) {
    fetchProfile(id);
  }
}
''';

      expect(scanDuplicateDataRequests(source), isEmpty);
    });

    // Validates: Requirements 15.10
    test('reports ascending occurrence line numbers', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _userRepository.fetchProfile(widget.userId);
  }
}
''';

      final hits = scanDuplicateDataRequests(source);
      expect(hits.single.lines, [5, 11]);
    });
  });

  group('toAuditFindings', () {
    test('builds one performance finding per hit, continuing the counter sequence', () {
      const source = '''
class _ProfileState extends State<Profile> {
  @override
  void initState() {
    super.initState();
    _userRepository.fetchProfile(widget.userId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _userRepository.fetchProfile(widget.userId);
  }
}
''';
      final hits = scanDuplicateDataRequests(source);

      final (findings, nextCounter) = toAuditFindings(
        hits: hits,
        relativePath: 'lib/features/profile/profile_page.dart',
        startingCounter: 5,
      );

      expect(findings, hasLength(1));
      expect(findings.single.id, 'PERF-005');
      expect(findings.single.category, FindingCategory.performance);
      expect(findings.single.location, 'lib/features/profile/profile_page.dart:5');
      expect(nextCounter, 6);
    });
  });
}
