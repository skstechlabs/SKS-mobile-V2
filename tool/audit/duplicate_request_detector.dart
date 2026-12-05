/// `tool/audit/duplicate_request_detector.dart`
///
/// Heuristic static scan backing the Phase 1 Performance_Report's
/// excessive-network-call finding (Requirement 15.10): finds a `State<...>`
/// class that calls the *same* repository/service/API method — with the
/// same argument text — more than once across its `initState()`,
/// `didChangeDependencies()`, and `build()` methods, which is the common
/// shape of a screen issuing more than one request for the same data within
/// a single screen lifecycle.
///
/// See design.md > "Audit tooling (Phase 1)" and Property 31: this script
/// only *surfaces candidates* for manual Approver review (consolidated
/// later, in Phase 5 task 33.6) — it does not modify, auto-fix, or
/// otherwise touch any file under `lib/`.
///
/// ## Heuristic scope (static analysis, not full data-flow analysis)
///
/// A call is treated as a "data request" candidate when either:
///   - its method name starts with `fetch`, `get`, `load`, `query`,
///     `request`, or `retrieve` (e.g. `fetchProfile()`, `getUser()`), or
///   - its receiver's name contains `repository`, `repo`, `service`, `api`,
///     `client`, `provider`, or `dao` (e.g. `_userRepository.sync()`).
///
/// Two calls are considered "the same request" when they share the exact
/// same receiver, method name, and argument text (ignoring whitespace) —
/// a conservative, textual match that favors missing a real duplicate
/// (e.g. the same call with differently-named but equivalent arguments)
/// over flagging two calls that merely look superficially similar.
///
/// A call is excluded from consideration — per Requirement 15.10's "excluding
/// requests triggered by an explicit user-initiated refresh action" — when
/// it sits inside the value of an interactive-callback named argument
/// (any argument matching Flutter's `onXxx:` callback naming convention,
/// e.g. `onPressed:`, `onTap:`, `onChanged:`, or `RefreshIndicator`'s
/// `onRefresh:`). Excluding every `onXxx:` callback body, not just
/// `onRefresh:`, is a deliberately conservative widening: a call reachable
/// only from a UI event handler is triggered by that user action (a tap, a
/// pull-to-refresh, a field edit, ...) rather than issued automatically
/// during the screen's lifecycle, so it falls outside what Requirement
/// 15.10 is asking this detector to flag — the same call appearing in two
/// different `onXxx:` handlers (e.g. a list row's `onTap` and its trailing
/// button's `onPressed` both triggering the same action) is normal UI
/// design, not an excessive-network-call defect. This is a heuristic too:
/// it only catches the inline-closure shape of an event handler, not every
/// possible way one could be wired up, which is an intentional, documented
/// limitation consistent with keeping false positives low.
///
/// The scanning logic below (`scanDuplicateDataRequests`) is pure — it
/// operates on an in-memory source string and has no file I/O — so it can
/// be unit tested directly against source snippets (see
/// test/tool/audit/duplicate_request_detector_test.dart). `perf_scan.dart`'s
/// `main()` owns walking `lib/**/*.dart` and writing the report.
library;

// Imported directly (rather than via models/models.dart) because the
// barrel currently re-exports a `DependencyOutcome` enum from both
// dependency_decision.dart and enums.dart, which fails to compile — a
// pre-existing issue in that shared barrel, unrelated to this scan and left
// for the task that owns it (see the same note in perf_scan.dart).
import 'models/audit_finding.dart';
import 'models/enums.dart' show FindingCategory;

/// Method-name prefixes considered a "data request" per Requirement 15.10.
const dataRequestMethodPrefixes = <String>[
  'fetch',
  'get',
  'load',
  'query',
  'request',
  'retrieve',
];

/// Receiver-name substrings (checked case-insensitively) that mark a call
/// target as repository/service/API-like per Requirement 15.10.
const dataRequestReceiverMarkers = <String>[
  'repository',
  'repo',
  'service',
  'api',
  'client',
  'provider',
  'dao',
];

/// One duplicate-same-data-request finding: a single call signature that
/// recurs across a `State` class's lifecycle methods.
class DuplicateRequestHit {
  const DuplicateRequestHit({
    required this.className,
    required this.callSignature,
    required this.lines,
  });

  /// The owning `State<...>` class name.
  final String className;

  /// `receiver.method(args)` text of the repeated call, as it first
  /// appeared in source.
  final String callSignature;

  /// 1-indexed source lines of every (non-excluded) occurrence, ascending,
  /// length >= 2.
  final List<int> lines;

  String describe() =>
      '`$callSignature` is requested ${lines.length} times within '
      '`$className`\'s initState()/didChangeDependencies()/build() '
      '(lines ${lines.join(', ')}); consider consolidating to a single '
      'request per screen lifecycle.';
}

final _stateClassPattern = RegExp(r'class\s+(\w+)\s+extends\s+State\s*<');

/// Matches a lifecycle-method member's signature: `Widget build(`,
/// `void initState(`, or `void didChangeDependencies(`, allowing a leading
/// `@override` annotation.
final _lifecycleMethodPattern = RegExp(
  r'^\s*(?:@override\s+)?(?:Widget\s+build|void\s+initState|void\s+didChangeDependencies)\s*\(',
);

/// Matches a `receiver.method(` call, where `receiver` may itself be a
/// single-level dot-chain (e.g. `widget.repo`).
final _callPattern = RegExp(
  r'\b([A-Za-z_]\w*(?:\??\.[A-Za-z_]\w*)?)\s*\.\s*([A-Za-z_]\w*)\s*\(',
);

/// Matches the start of a named-argument value whose argument name follows
/// Flutter's `onXxx` interactive-callback naming convention, e.g.
/// `onPressed:`, `onTap:`, `onChanged:`, `onRefresh:`.
final _interactiveCallbackArgNamePattern = RegExp(r'\bon[A-Z]\w*\s*:\s*');

/// Detects a `State<...>` class issuing more than one call to the same
/// repository/service/API method (matched by method name + receiver +
/// argument text) within its `initState()`, `didChangeDependencies()`, and
/// `build()` methods combined, excluding calls that sit inside an explicit
/// refresh-handler's named-argument value (e.g. `onRefresh: () { ... }`).
///
/// **Validates: Requirements 15.10**
List<DuplicateRequestHit> scanDuplicateDataRequests(String source) {
  final hits = <DuplicateRequestHit>[];

  for (final classMatch in _stateClassPattern.allMatches(source)) {
    final className = classMatch.group(1)!;
    final openBrace = source.indexOf('{', classMatch.end);
    if (openBrace == -1) continue;
    final closeBrace = _matchingDelimiterIndex(source, openBrace, '{', '}');
    if (closeBrace == -1) continue;

    final bodyStart = openBrace + 1;
    final body = source.substring(bodyStart, closeBrace);
    final members = _splitTopLevelMembers(body, bodyStart);

    // call signature -> ascending absolute source offsets of every
    // (non-excluded) occurrence.
    final occurrenceOffsets = <String, List<int>>{};
    // call signature -> original "receiver.method(args)" display text, as
    // first seen.
    final occurrenceDisplay = <String, String>{};

    for (final member in members) {
      if (!_lifecycleMethodPattern.hasMatch(member.text)) continue;

      final exclusions = _interactiveCallbackExclusionRanges(member.text);
      for (final call in _findDataRequestCalls(member.text)) {
        if (_isWithinAnyRange(exclusions, call.start)) continue;

        final signature = '${call.receiver}.${call.method}(${call.normalizedArgs})';
        final absoluteOffset = member.absoluteStart + call.start;
        occurrenceOffsets.putIfAbsent(signature, () => []).add(absoluteOffset);
        occurrenceDisplay.putIfAbsent(
          signature,
          () => '${call.receiver}.${call.method}(${call.displayArgs})',
        );
      }
    }

    for (final entry in occurrenceOffsets.entries) {
      if (entry.value.length < 2) continue;
      final lines = entry.value.map((offset) => _lineNumberAt(source, offset)).toList()..sort();
      hits.add(
        DuplicateRequestHit(
          className: className,
          callSignature: occurrenceDisplay[entry.key]!,
          lines: lines,
        ),
      );
    }
  }

  return hits;
}

/// One call-expression candidate found by [_findDataRequestCalls].
class _CallMatch {
  const _CallMatch({
    required this.receiver,
    required this.method,
    required this.start,
    required this.normalizedArgs,
    required this.displayArgs,
  });

  final String receiver;
  final String method;

  /// Offset of the call expression's receiver, relative to the member text
  /// it was found in.
  final int start;
  final String normalizedArgs; // whitespace-stripped, for signature matching
  final String displayArgs; // trimmed, for human-readable display
}

/// Finds `receiver.method(...)` calls within [text] whose receiver/method
/// name looks like a repository/service/API data request, per
/// [dataRequestMethodPrefixes]/[dataRequestReceiverMarkers].
List<_CallMatch> _findDataRequestCalls(String text) {
  final matches = <_CallMatch>[];

  for (final m in _callPattern.allMatches(text)) {
    final receiver = m.group(1)!;
    final method = m.group(2)!;
    if (!_looksLikeDataRequest(receiver: receiver, method: method)) continue;

    final parenOpen = m.end - 1; // index of the '(' the pattern matched
    final parenClose = _matchingDelimiterIndex(text, parenOpen, '(', ')');
    if (parenClose == -1) continue;

    final argsText = text.substring(parenOpen + 1, parenClose);
    matches.add(
      _CallMatch(
        receiver: receiver,
        method: method,
        start: m.start,
        normalizedArgs: argsText.replaceAll(RegExp(r'\s+'), ''),
        displayArgs: argsText.trim(),
      ),
    );
  }

  return matches;
}

bool _looksLikeDataRequest({required String receiver, required String method}) {
  final methodLower = method.toLowerCase();
  final receiverLower = receiver.toLowerCase();

  final methodLooksLikeDataRequest =
      dataRequestMethodPrefixes.any((prefix) => methodLower.startsWith(prefix));
  final receiverLooksLikeDataSource =
      dataRequestReceiverMarkers.any((marker) => receiverLower.contains(marker));

  return methodLooksLikeDataRequest || receiverLooksLikeDataSource;
}

/// Finds the `[start, end)` character ranges, relative to [text], of every
/// `onXxx:` interactive-callback named-argument value — e.g. the
/// `() async { ... }` closure value of `onRefresh:` or `onPressed:`. A call
/// expression starting inside one of these ranges is excluded as reachable
/// only from a user-initiated action (which includes, but is not limited
/// to, an explicit refresh) per Requirement 15.10.
List<(int, int)> _interactiveCallbackExclusionRanges(String text) {
  final ranges = <(int, int)>[];
  for (final m in _interactiveCallbackArgNamePattern.allMatches(text)) {
    final valueEnd = _namedArgValueEnd(text, m.end);
    ranges.add((m.start, valueEnd));
  }
  return ranges;
}

bool _isWithinAnyRange(List<(int, int)> ranges, int offset) {
  for (final range in ranges) {
    if (offset >= range.$1 && offset < range.$2) return true;
  }
  return false;
}

/// Scans forward from [start] (just past a named argument's `:`) to find
/// where that argument's value ends: the first top-level `,` or the closing
/// bracket of the enclosing argument list, whichever comes first. Handles
/// nested `(...)`/`[...]`/`{...}` and string literals so a comma or brace
/// inside the value itself (e.g. inside a closure body) doesn't end the
/// value early.
int _namedArgValueEnd(String text, int start) {
  var depth = 0;
  var inString = false;
  String? stringQuote;

  for (var i = start; i < text.length; i++) {
    final c = text[i];

    if (inString) {
      if (c == '\\') {
        i++;
      } else if (c == stringQuote) {
        inString = false;
      }
      continue;
    }

    if (c == "'" || c == '"') {
      inString = true;
      stringQuote = c;
      continue;
    }
    if (c == '(' || c == '[' || c == '{') {
      depth++;
      continue;
    }
    if (c == ')' || c == ']' || c == '}') {
      if (depth == 0) return i;
      depth--;
      continue;
    }
    if (c == ',' && depth == 0) return i;
  }

  return text.length;
}

// ---------------------------------------------------------------------------
// Class-member / brace-matching helpers
//
// These intentionally mirror the string/comment-aware helpers in
// perf_scan.dart (duplicated rather than shared, to keep each scan script's
// pure logic self-contained and independently testable).
// ---------------------------------------------------------------------------

/// Top-level (brace-depth 0) member of a class body, with the absolute
/// source offset of its first character.
class _ClassMember {
  const _ClassMember(this.text, this.absoluteStart);

  final String text;

  /// Offset of `text[0]` within the full source string that was passed to
  /// [scanDuplicateDataRequests].
  final int absoluteStart;
}

/// Splits [body] (the text strictly between a class's `{` and `}`) into
/// top-level members: either a `;`-terminated statement at brace-depth 0
/// (a field declaration), or a `{...}` block together with its signature
/// (a method/getter/setter), at brace-depth 0 relative to the class body.
///
/// [bodyStartOffset] is the absolute source offset of `body[0]`, used to
/// compute each returned member's absolute offset.
List<_ClassMember> _splitTopLevelMembers(String body, int bodyStartOffset) {
  final members = <_ClassMember>[];
  var depth = 0;
  var memberStart = 0;
  var inString = false;
  String? stringQuote;
  var inLineComment = false;
  var inBlockComment = false;

  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    final next = i + 1 < body.length ? body[i + 1] : '';

    if (inLineComment) {
      if (c == '\n') inLineComment = false;
      continue;
    }
    if (inBlockComment) {
      if (c == '*' && next == '/') {
        inBlockComment = false;
        i++;
      }
      continue;
    }
    if (inString) {
      if (c == '\\') {
        i++;
      } else if (c == stringQuote) {
        inString = false;
      }
      continue;
    }

    if (c == '/' && next == '/') {
      inLineComment = true;
      i++;
      continue;
    }
    if (c == '/' && next == '*') {
      inBlockComment = true;
      i++;
      continue;
    }
    if (c == "'" || c == '"') {
      inString = true;
      stringQuote = c;
      continue;
    }

    if (c == '{') {
      depth++;
      continue;
    }
    if (c == '}') {
      depth--;
      if (depth == 0) {
        final text = body.substring(memberStart, i + 1);
        members.add(_ClassMember(text, bodyStartOffset + memberStart));
        memberStart = i + 1;
      }
      continue;
    }
    if (c == ';' && depth == 0) {
      final text = body.substring(memberStart, i + 1);
      if (text.trim().isNotEmpty) {
        members.add(_ClassMember(text, bodyStartOffset + memberStart));
      }
      memberStart = i + 1;
    }
  }

  return members;
}

/// Finds the index of the delimiter matching the [open] delimiter at
/// [openIndex] within [content] (e.g. `{`/`}`, `(`/`)`), skipping over
/// string literals and comments.
int _matchingDelimiterIndex(String content, int openIndex, String open, String close) {
  var depth = 0;
  var inString = false;
  String? stringQuote;
  var inLineComment = false;
  var inBlockComment = false;

  for (var i = openIndex; i < content.length; i++) {
    final c = content[i];
    final next = i + 1 < content.length ? content[i + 1] : '';

    if (inLineComment) {
      if (c == '\n') inLineComment = false;
      continue;
    }
    if (inBlockComment) {
      if (c == '*' && next == '/') {
        inBlockComment = false;
        i++;
      }
      continue;
    }
    if (inString) {
      if (c == '\\') {
        i++;
      } else if (c == stringQuote) {
        inString = false;
      }
      continue;
    }

    if (c == '/' && next == '/') {
      inLineComment = true;
      i++;
      continue;
    }
    if (c == '/' && next == '*') {
      inBlockComment = true;
      i++;
      continue;
    }
    if (c == "'" || c == '"') {
      inString = true;
      stringQuote = c;
      continue;
    }

    if (c == open) depth++;
    if (c == close) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int _lineNumberAt(String content, int offset) {
  var line = 1;
  final bound = offset.clamp(0, content.length);
  for (var i = 0; i < bound; i++) {
    if (content[i] == '\n') line++;
  }
  return line;
}

/// Builds the [FindingCategory.performance] [AuditFinding]s for every
/// [DuplicateRequestHit] found by [scanDuplicateDataRequests], continuing
/// `perf_scan.dart`'s `PERF-NNN` id sequence from [startingCounter].
///
/// Returns the findings and the next unused counter value, so callers can
/// keep appending further finding categories without id collisions.
(List<AuditFinding>, int) toAuditFindings({
  required List<DuplicateRequestHit> hits,
  required String relativePath,
  required int startingCounter,
}) {
  final findings = <AuditFinding>[];
  var counter = startingCounter;
  for (final hit in hits) {
    findings.add(
      AuditFinding(
        id: 'PERF-${counter.toString().padLeft(3, '0')}',
        category: FindingCategory.performance,
        description: hit.describe(),
        location: '$relativePath:${hit.lines.first}',
      ),
    );
    counter++;
  }
  return (findings, counter);
}
