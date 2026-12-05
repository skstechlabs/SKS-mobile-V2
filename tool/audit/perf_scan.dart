// ignore_for_file: avoid_print
/// `tool/audit/perf_scan.dart`
///
/// Heuristic static scan backing the Phase 1 Performance_Report
/// (Requirements 15.1, 15.4, 15.5): finds `lib/**/*.dart` resource/perf
/// issues and writes one row per finding — with a `file:line` location —
/// to `docs/modernization/phase-1-audit/performance-report.md`.
///
/// See design.md > "Audit tooling (Phase 1)": this script only *surfaces
/// candidates* for manual Approver review (applied later, in Phase 5 task
/// 33.1/33.3/33.4) — it does not modify, auto-fix, or otherwise touch any
/// file under `lib/`.
///
/// Detects five categories of findings:
///   1. `AnimationController` / `ScrollController` / `TextEditingController` /
///      `StreamSubscription` / `Timer` fields declared directly inside a
///      `State<...>` class that are never `.dispose()`d or `.cancel()`ed
///      inside that class's `dispose()` method. (Requirement 15.1)
///   2. Eagerly-built list literals (e.g. `ListView(children: [...])`,
///      `Column(children: [...])`) with more than 20 static children.
///      (Requirement 15.4)
///   3. `print(` calls that are not visibly gated behind `if (kDebugMode)`.
///      (Requirement 15.5)
///   4. A `State<...>` class calling the same repository/service/API
///      method (same receiver + method + argument text) more than once
///      across `initState()`/`didChangeDependencies()`/`build()`, excluding
///      calls reachable only from an explicit refresh handler (e.g.
///      `RefreshIndicator.onRefresh`). (Requirement 15.10; see
///      duplicate_request_detector.dart)
///   5. Oversized static image/icon assets under `assets/images/**`: any
///      asset exceeding 1 MB in file size, or whose actual pixel dimensions
///      exceed twice the maximum logical size it is displayed at anywhere
///      in `lib/**/*.dart`. (Requirement 15.9 / Property 30; see
///      oversized_asset_detector.dart)
///
/// The scanning logic below (scanUndisposedResources / scanEagerLists /
/// scanUngatedPrints / scanDuplicateDataRequests / scanImageAssetDisplaySizes)
/// is pure — it operates on an in-memory source string and has no file I/O —
/// so it can be unit tested directly against source snippets (see
/// test/tool/audit/perf_scan_test.dart and
/// test/tool/audit/duplicate_request_detector_test.dart). The oversized-asset
/// *rule* itself (1 MB / 2x-dimension) lives in the equally pure
/// `oversized_asset_detector.dart`, and the byte-level PNG/JPEG/GIF/WEBP
/// dimension decoding lives in the pure `image_dimensions.dart` — both follow
/// the same pure-logic/thin-I/O split as `asset_classifier.dart` and
/// `dependency_classifier.dart`. main() owns walking lib/**/*.dart and
/// assets/images/**, and writing the report.
///
/// Run via: `dart run tool/audit/perf_scan.dart`
library;

import 'dart:io';

// Imported directly (rather than via models/models.dart) because the
// barrel currently re-exports a `DependencyOutcome` enum from both
// dependency_decision.dart and enums.dart, which fails to compile — a
// pre-existing issue in that shared barrel, unrelated to this scan and left
// for the task that owns it (see the same note in a11y_scan.dart).
import 'duplicate_request_detector.dart' show scanDuplicateDataRequests, toAuditFindings;
import 'image_dimensions.dart' show ImageDimensions, readImageDimensions;
import 'models/audit_finding.dart';
import 'models/enums.dart' show FindingCategory;
import 'oversized_asset_detector.dart' show OversizedAssetResult, detectOversizedAsset, oversizedAssetFileSizeThresholdBytes;

const controllerLikeTypes = <String>[
  'AnimationController',
  'ScrollController',
  'TextEditingController',
  'StreamSubscription',
  'Timer',
];

/// Widget constructors whose `children:` literal is considered an
/// "eagerly-built list" candidate per Requirement 15.4.
const eagerListWidgets = <String>[
  'ListView',
  'Column',
  'Row',
  'Wrap',
  'GridView',
];

const maxStaticChildren = 20;

Future<void> main(List<String> args) async {
  final repoRoot = _findRepoRoot();
  final libDir = Directory('$repoRoot/lib');
  if (!libDir.existsSync()) {
    stderr.writeln('perf_scan: no lib/ directory found at $repoRoot — nothing to scan.');
    exitCode = 1;
    return;
  }

  final dartFiles = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final findings = <AuditFinding>[];
  final assetDisplaySizes = <String, _AssetDisplaySizeUsage>{};
  var counter = 1;
  for (final file in dartFiles) {
    final content = await file.readAsString();
    final relativePath = _relativeToRepoRoot(file.path, repoRoot);

    for (final hit in scanUndisposedResources(content)) {
      findings.add(_toFinding(counter++, hit.describe(), relativePath, hit.line));
    }
    for (final hit in scanEagerLists(content)) {
      findings.add(_toFinding(counter++, hit.describe(), relativePath, hit.line));
    }
    for (final hit in scanUngatedPrints(content)) {
      findings.add(_toFinding(counter++, hit.describe(), relativePath, hit.line));
    }

    final duplicateHits = scanDuplicateDataRequests(content);
    if (duplicateHits.isNotEmpty) {
      final (duplicateFindings, nextCounter) = toAuditFindings(
        hits: duplicateHits,
        relativePath: relativePath,
        startingCounter: counter,
      );
      findings.addAll(duplicateFindings);
      counter = nextCounter;
    }

    for (final hit in scanImageAssetDisplaySizes(content)) {
      assetDisplaySizes
          .putIfAbsent(hit.assetPath, () => _AssetDisplaySizeUsage())
          .record(width: hit.width, height: hit.height, location: '$relativePath:${hit.line}');
    }
  }

  final imagesDir = Directory('$repoRoot/assets/images');
  if (imagesDir.existsSync()) {
    final imageFiles = imagesDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => _isScannableImageExtension(f.path))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final file in imageFiles) {
      final relativePath = _relativeToRepoRoot(file.path, repoRoot);
      final fileSizeBytes = file.lengthSync();
      final bytes = file.readAsBytesSync();
      final dimensions = readImageDimensions(bytes);
      final usage = assetDisplaySizes[relativePath];

      final result = detectOversizedAsset(
        fileSizeBytes: fileSizeBytes,
        actualWidthPx: dimensions?.width,
        actualHeightPx: dimensions?.height,
        maxLogicalDisplayWidth: usage?.maxWidth,
        maxLogicalDisplayHeight: usage?.maxHeight,
      );

      if (result.isOversized) {
        findings.add(AuditFinding(
          id: 'PERF-${counter.toString().padLeft(3, '0')}',
          category: FindingCategory.performance,
          description: _describeOversizedAsset(
            result: result,
            fileSizeBytes: fileSizeBytes,
            dimensions: dimensions,
            usage: usage,
          ),
          location: relativePath,
        ));
        counter++;
      }
    }
  }

  final reportDir = Directory('$repoRoot/docs/modernization/phase-1-audit');
  reportDir.createSync(recursive: true);
  final reportFile = File('${reportDir.path}/performance-report.md');
  reportFile.writeAsStringSync(renderPerformanceReport(findings));

  stdout.writeln('perf_scan: scanned ${dartFiles.length} file(s) under lib/, found ${findings.length} finding(s).');
  stdout.writeln('Report written to ${reportFile.path}');
}

AuditFinding _toFinding(int counter, String description, String relativePath, int line) {
  return AuditFinding(
    id: 'PERF-${counter.toString().padLeft(3, '0')}',
    category: FindingCategory.performance,
    description: description,
    location: '$relativePath:$line',
  );
}

/// Walks upward from this script's own location to find the repo root
/// (identified by the presence of `pubspec.yaml`), so the scan behaves the
/// same regardless of the working directory `dart run` is invoked from.
String _findRepoRoot() {
  var dir = File(Platform.script.toFilePath()).parent;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('perf_scan: could not locate pubspec.yaml above ${Platform.script}');
    }
    dir = parent;
  }
}

String _relativeToRepoRoot(String filePath, String repoRoot) {
  final normalizedRoot = repoRoot.endsWith(Platform.pathSeparator) ? repoRoot : '$repoRoot${Platform.pathSeparator}';
  final relative = filePath.startsWith(normalizedRoot) ? filePath.substring(normalizedRoot.length) : filePath;
  return relative.replaceAll(r'\', '/');
}

// ---------------------------------------------------------------------------
// 1. Undisposed controllers / StreamSubscription / Timer
// ---------------------------------------------------------------------------

/// One undisposed-resource candidate found by [scanUndisposedResources].
class UndisposedResourceHit {
  const UndisposedResourceHit({
    required this.type,
    required this.name,
    required this.className,
    required this.line,
    required this.hasDisposeMethod,
  });

  final String type; // e.g. AnimationController, Timer, StreamSubscription
  final String name; // field name
  final String className; // owning State class
  final int line; // 1-indexed declaration line
  final bool hasDisposeMethod; // whether the class has a dispose() at all

  String describe() {
    final reason = hasDisposeMethod
        ? "it is never '.dispose()'/'.cancel()'ed in '$className.dispose()'"
        : "'$className' has no dispose() method";
    return '`$type` field `$name` is declared in `$className` but $reason.';
  }
}

/// Top-level (brace-depth 0) member of a class body: either a field
/// declaration/statement terminated by `;`, or a method/getter/setter with
/// a `{...}` body.
class _ClassMember {
  _ClassMember(this.text, this.startLine);

  final String text;
  final int startLine; // 1-indexed line of the member's first character
}

/// Detects `AnimationController`/`ScrollController`/`TextEditingController`/
/// `StreamSubscription`/`Timer` fields declared directly inside a
/// `State<...>` class that are never released in that class's `dispose()`.
///
/// **Validates: Requirements 15.1**
List<UndisposedResourceHit> scanUndisposedResources(String source) {
  final hits = <UndisposedResourceHit>[];

  for (final classMatch in RegExp(r'class\s+(\w+)\s+extends\s+State\s*<').allMatches(source)) {
    final className = classMatch.group(1)!;
    final openBraceIndex = source.indexOf('{', classMatch.end);
    if (openBraceIndex == -1) continue;
    final closeBraceIndex = _matchingBraceIndex(source, openBraceIndex);
    if (closeBraceIndex == -1) continue;

    final bodyStart = openBraceIndex + 1;
    final body = source.substring(bodyStart, closeBraceIndex);
    final members = _splitTopLevelMembers(body, bodyStart, source);

    // Collect candidate resource fields declared directly in the class body.
    final fields = <String, (String type, _ClassMember member)>{}; // name -> (type, declaring member)

    _ClassMember? disposeMember;
    for (final member in members) {
      final fieldMatch = _matchControllerField(member.text);
      if (fieldMatch != null) {
        fields[fieldMatch.$2] = (fieldMatch.$1, member);
        continue;
      }
      if (RegExp(r'^\s*(?:@override\s+)?void\s+dispose\s*\(\s*\)').hasMatch(member.text)) {
        disposeMember = member;
      }
    }

    if (fields.isEmpty) continue;

    final disposeBody = disposeMember?.text ?? '';
    final loopReleasedNames = disposeMember == null ? <String>{} : _namesReleasedViaLoop(disposeBody);

    for (final entry in fields.entries) {
      final name = entry.key;
      final type = entry.value.$1;
      final declaringMember = entry.value.$2;
      final releasedDirectly =
          disposeMember != null && RegExp(r'\b' + name + r'\s*[?!]?\s*\.\s*(dispose|cancel)\s*\(').hasMatch(disposeBody);
      final released = releasedDirectly || loopReleasedNames.contains(name);
      if (!released) {
        hits.add(
          UndisposedResourceHit(
            type: type,
            name: name,
            className: className,
            line: declaringMember.startLine,
            hasDisposeMethod: disposeMember != null,
          ),
        );
      }
    }
  }

  return hits;
}

final _typeFirstFieldDecl = RegExp(
  r'^\s*(?:static\s+)?(?:late\s+)?(?:final\s+)?(' '${controllerLikeTypes.join('|')}' r')\s*(?:<[^>]*>)?\??\s+(_?[A-Za-z_]\w*)\b',
);

final _inferredTypeFieldDecl = RegExp(
  r'^\s*(?:static\s+)?(?:late\s+)?(?:final\s+)?(_?[A-Za-z_]\w*)\s*=\s*(' '${controllerLikeTypes.join('|')}' r')\s*(?:<[^>]*>)?\s*\(',
);

/// Returns (type, name) for a controller-like field declaration, matching
/// both an explicit-type style (`late AnimationController _c;`) and an
/// inferred-type style (`final _c = AnimationController(...);`).
(String, String)? _matchControllerField(String memberText) {
  if (memberText.trimLeft().startsWith('class ')) return null;

  final typeFirst = _typeFirstFieldDecl.firstMatch(memberText);
  if (typeFirst != null) return (typeFirst.group(1)!, typeFirst.group(2)!);

  final inferred = _inferredTypeFieldDecl.firstMatch(memberText);
  if (inferred != null) return (inferred.group(2)!, inferred.group(1)!);

  return null;
}

/// Finds names released via a `for (final x in [a, b, ...]) x.dispose();`
/// (or `.cancel()`) style loop inside a `dispose()` method body — a common
/// pattern for disposing a batch of controllers declared as separate fields.
Set<String> _namesReleasedViaLoop(String disposeBody) {
  final released = <String>{};
  final loopPattern = RegExp(
    r'for\s*\(\s*(?:final|var)\s+(\w+)\s+in\s+\[([^\]]*)\]\s*\)\s*(\{[\s\S]*?\}|[^;]*;)',
  );
  for (final match in loopPattern.allMatches(disposeBody)) {
    final loopVar = match.group(1)!;
    final listItems = match.group(2)!;
    final loopBody = match.group(3)!;
    final releasesLoopVar = RegExp(r'\b' + loopVar + r'\s*[?!]?\s*\.\s*(dispose|cancel)\s*\(').hasMatch(loopBody);
    if (releasesLoopVar) {
      for (final item in listItems.split(',')) {
        final name = item.trim();
        if (name.isNotEmpty) released.add(name);
      }
    }
  }
  return released;
}

/// Splits [body] (the text strictly between a class's `{` and `}`) into
/// top-level members: either a `;`-terminated statement at brace-depth 0
/// (a field declaration), or a `{...}` block together with its signature
/// (a method/getter/setter), at brace-depth 0 relative to the class body.
List<_ClassMember> _splitTopLevelMembers(String body, int bodyStartOffset, String fullContent) {
  final members = <_ClassMember>[];
  var depth = 0;
  var memberStart = 0;
  var inString = false;
  String? stringQuote;
  var inLineComment = false;
  var inBlockComment = false;

  int lineOfOffset(int offsetInBody) => _lineNumberAt(fullContent, bodyStartOffset + offsetInBody);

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
        // Just closed a top-level method/getter/setter body.
        final text = body.substring(memberStart, i + 1);
        members.add(_ClassMember(text, lineOfOffset(memberStart + _leadingWhitespaceLength(text))));
        memberStart = i + 1;
      }
      continue;
    }
    if (c == ';' && depth == 0) {
      final text = body.substring(memberStart, i + 1);
      if (text.trim().isNotEmpty) {
        members.add(_ClassMember(text, lineOfOffset(memberStart + _leadingWhitespaceLength(text))));
      }
      memberStart = i + 1;
    }
  }

  return members;
}

int _matchingBraceIndex(String content, int openBraceIndex) {
  var depth = 0;
  var inString = false;
  String? stringQuote;
  var inLineComment = false;
  var inBlockComment = false;

  for (var i = openBraceIndex; i < content.length; i++) {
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

    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int _leadingWhitespaceLength(String text) => text.length - text.trimLeft().length;

int _lineNumberAt(String content, int offset) {
  var line = 1;
  final bound = offset.clamp(0, content.length);
  for (var i = 0; i < bound; i++) {
    if (content[i] == '\n') line++;
  }
  return line;
}

// ---------------------------------------------------------------------------
// 2. Eagerly-built lists with >20 static children
// ---------------------------------------------------------------------------

/// One eagerly-built-list candidate found by [scanEagerLists].
class EagerListHit {
  const EagerListHit({required this.widgetName, required this.childCount, required this.line});

  final String widgetName;
  final int childCount;
  final int line;

  String describe() =>
      '`$widgetName(children: [...])` is built eagerly with $childCount static children '
      '(> $maxStaticChildren); consider `$widgetName.builder`.';
}

/// Detects `ListView(children: [...])`/`Column(children: [...])`/etc. list
/// literals with more than [maxStaticChildren] static children.
///
/// **Validates: Requirements 15.4**
List<EagerListHit> scanEagerLists(String source) {
  final hits = <EagerListHit>[];
  final widgetPattern = RegExp('(' '${eagerListWidgets.join('|')}' r')(?:\.builder)?\s*\(');

  for (final match in widgetPattern.allMatches(source)) {
    // `.builder` variants are already lazy — skip them.
    if (source.substring(match.start, match.end).contains('.builder')) continue;

    final widgetName = match.group(1)!;
    final parenOpen = source.indexOf('(', match.end - 1);
    if (parenOpen == -1) continue;
    final parenClose = _matchingDelimiterIndex(source, parenOpen, '(', ')');
    if (parenClose == -1) continue;

    final argsText = source.substring(parenOpen + 1, parenClose);
    final childrenMatch = RegExp(r'children\s*:\s*\[').firstMatch(argsText);
    if (childrenMatch == null) continue;

    final listOpen = parenOpen + 1 + childrenMatch.end - 1; // index of '[' in full source
    final listClose = _matchingDelimiterIndex(source, listOpen, '[', ']');
    if (listClose == -1) continue;

    final listBody = source.substring(listOpen + 1, listClose);
    final childCount = _countTopLevelListElements(listBody);

    if (childCount > maxStaticChildren) {
      hits.add(
        EagerListHit(
          widgetName: widgetName,
          childCount: childCount,
          line: _lineNumberAt(source, match.start),
        ),
      );
    }
  }

  return hits;
}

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

/// Counts comma-separated elements in a list literal body, ignoring commas
/// nested inside `(...)`, `[...]`, `{...}`, or string literals.
int _countTopLevelListElements(String listBody) {
  final trimmed = listBody.trim();
  if (trimmed.isEmpty) return 0;

  var depth = 0;
  var inString = false;
  String? stringQuote;
  var inLineComment = false;
  var inBlockComment = false;
  var count = 1;
  var sawAnyNonTrailingContent = false;

  for (var i = 0; i < trimmed.length; i++) {
    final c = trimmed[i];
    final next = i + 1 < trimmed.length ? trimmed[i + 1] : '';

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
      sawAnyNonTrailingContent = true;
      continue;
    }

    if (c == '(' || c == '[' || c == '{') {
      depth++;
      sawAnyNonTrailingContent = true;
      continue;
    }
    if (c == ')' || c == ']' || c == '}') {
      depth--;
      continue;
    }
    if (c == ',' && depth == 0) {
      // A trailing comma right before the end doesn't add another element.
      final rest = trimmed.substring(i + 1).trim();
      if (rest.isEmpty) continue;
      count++;
      continue;
    }
    if (!_isWhitespace(c)) sawAnyNonTrailingContent = true;
  }

  return sawAnyNonTrailingContent ? count : 0;
}

bool _isWhitespace(String c) => c == ' ' || c == '\t' || c == '\n' || c == '\r';

// ---------------------------------------------------------------------------
// 3. Ungated print( calls
// ---------------------------------------------------------------------------

/// One ungated-`print(` candidate found by [scanUngatedPrints].
class UngatedPrintHit {
  const UngatedPrintHit({required this.line});

  final int line;

  String describe() => '`print(` call is not visibly gated behind `if (kDebugMode)`.';
}

/// Detects `print(` calls (not `debugPrint(`) that are not visibly gated
/// behind an `if (kDebugMode)` check within a few lines above the call.
///
/// **Validates: Requirements 15.5**
List<UngatedPrintHit> scanUngatedPrints(String source) {
  final hits = <UngatedPrintHit>[];
  final lines = source.split('\n');
  final printCall = RegExp(r'(?<![\w.])print\s*\(');

  for (var i = 0; i < lines.length; i++) {
    if (!printCall.hasMatch(lines[i])) continue;

    // Heuristic gate check: look a few lines upward for an `if (kDebugMode)`
    // guard that plausibly wraps this call.
    const lookback = 3;
    var gated = false;
    for (var j = i; j >= 0 && i - j <= lookback; j--) {
      if (lines[j].contains('kDebugMode')) {
        gated = true;
        break;
      }
    }

    if (!gated) {
      hits.add(UngatedPrintHit(line: i + 1));
    }
  }

  return hits;
}

// ---------------------------------------------------------------------------
// 4. Oversized assets (Requirement 15.9 / Property 30)
// ---------------------------------------------------------------------------

/// Image/icon file extensions this scan knows how to decode pixel
/// dimensions for (see `image_dimensions.dart`). Any other file under
/// `assets/images/**` (e.g. `.svg`, `.DS_Store`) is skipped entirely by the
/// oversized-asset scan — its dimensions cannot be determined, and this
/// scan never fabricates one.
const Set<String> _scannableImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
};

bool _isScannableImageExtension(String path) {
  final dotIndex = path.lastIndexOf('.');
  if (dotIndex == -1) return false;
  final ext = path.substring(dotIndex + 1).toLowerCase();
  return _scannableImageExtensions.contains(ext);
}

/// One `Image.asset('assets/images/...', width: ..., height: ...)` call
/// site found by [scanImageAssetDisplaySizes], naming the literal asset
/// path it displays and any literal numeric `width:`/`height:` it passes.
///
/// [width]/[height] are `null` when that argument is absent, or is present
/// but not a bare numeric literal (e.g. a variable like `medIconSize`) —
/// this scan only trusts values it can read directly from the source, it
/// never evaluates expressions.
class ImageAssetUsageHit {
  const ImageAssetUsageHit({
    required this.assetPath,
    required this.width,
    required this.height,
    required this.line,
  });

  final String assetPath;
  final double? width;
  final double? height;
  final int line;
}

final RegExp _imageAssetCallPattern = RegExp(r'Image\.asset\s*\(');
final RegExp _literalFirstArgPattern = RegExp(r'''^\s*['"]([^'"]+)['"]''');
final RegExp _widthArgPattern = RegExp(r'\bwidth\s*:\s*(-?\d+(?:\.\d+)?)');
final RegExp _heightArgPattern = RegExp(r'\bheight\s*:\s*(-?\d+(?:\.\d+)?)');

/// Finds every `Image.asset(...)` call in [source] whose first argument is
/// a literal asset-path string, and extracts any literal numeric
/// `width:`/`height:` argument passed alongside it.
///
/// This is the "maximum logical display size" half of Requirement 15.9 —
/// cross-referencing `lib/**/*.dart` for how large an asset is actually
/// rendered. A call whose first argument is a variable/expression (e.g.
/// `Image.asset(iconPath, ...)`) is skipped: the literal asset path it
/// displays cannot be determined without evaluating the program, so this
/// scan does not guess at one.
///
/// **Validates: Requirements 15.9**
List<ImageAssetUsageHit> scanImageAssetDisplaySizes(String source) {
  final hits = <ImageAssetUsageHit>[];

  for (final match in _imageAssetCallPattern.allMatches(source)) {
    final openParen = match.end - 1;
    final closeParen = _matchingDelimiterIndex(source, openParen, '(', ')');
    if (closeParen == -1) continue;

    final argsText = source.substring(openParen + 1, closeParen);
    final literalMatch = _literalFirstArgPattern.firstMatch(argsText);
    if (literalMatch == null) continue;

    final assetPath = literalMatch.group(1)!;
    final widthMatch = _widthArgPattern.firstMatch(argsText);
    final heightMatch = _heightArgPattern.firstMatch(argsText);

    hits.add(ImageAssetUsageHit(
      assetPath: assetPath,
      width: widthMatch != null ? double.parse(widthMatch.group(1)!) : null,
      height: heightMatch != null ? double.parse(heightMatch.group(1)!) : null,
      line: _lineNumberAt(source, match.start),
    ));
  }

  return hits;
}

/// Accumulates the largest literal `width:`/`height:` seen across every
/// `Image.asset(...)` call site that displays a given asset path — the
/// "maximum logical display size the asset is used at" fact the Property
/// 30 rule needs. Each axis is tracked independently: a call site that only
/// fixes `width:` still contributes to [maxWidth] without forcing a (false)
/// value into [maxHeight].
class _AssetDisplaySizeUsage {
  double? maxWidth;
  double? maxHeight;
  String? exampleLocation;

  void record({required double? width, required double? height, required String location}) {
    exampleLocation ??= location;
    if (width != null && (maxWidth == null || width > maxWidth!)) {
      maxWidth = width;
    }
    if (height != null && (maxHeight == null || height > maxHeight!)) {
      maxHeight = height;
    }
  }
}

/// Builds the human-readable description for one oversized-asset finding,
/// per Requirement 15.9. Explicitly calls out "unknown display size" rather
/// than fabricating a maximum logical size when none could be determined,
/// per design.md's "no file under lib/ or assets/ is ever guessed at" rule
/// for this audit tooling.
String _describeOversizedAsset({
  required OversizedAssetResult result,
  required int fileSizeBytes,
  required ImageDimensions? dimensions,
  required _AssetDisplaySizeUsage? usage,
}) {
  final parts = <String>[];

  if (result.exceedsFileSize) {
    final sizeMb = (fileSizeBytes / (1024 * 1024)).toStringAsFixed(2);
    final thresholdMb = (oversizedAssetFileSizeThresholdBytes / (1024 * 1024)).toStringAsFixed(0);
    parts.add('file size is ${sizeMb}MB, which exceeds the ${thresholdMb}MB threshold');
  }

  if (result.dimensionRuleApplicable) {
    if (result.exceedsDimensions) {
      final maxW = usage?.maxWidth;
      final maxH = usage?.maxHeight;
      final maxDisplayDescription = [
        if (maxW != null) 'width ${maxW.toStringAsFixed(0)}lp',
        if (maxH != null) 'height ${maxH.toStringAsFixed(0)}lp',
      ].join(', ');
      final locationNote = usage?.exampleLocation != null ? ' (e.g. `${usage!.exampleLocation}`)' : '';
      parts.add(
        'actual pixel dimensions ${dimensions!} exceed 2x the maximum logical display size '
        '($maxDisplayDescription)$locationNote',
      );
    }
  } else {
    parts.add('maximum logical display size could not be determined (unknown display size), '
        'so the dimension half of the rule was not evaluated');
  }

  return 'Oversized asset: ${parts.join('; ')}.';
}

// ---------------------------------------------------------------------------
// Report generation
// ---------------------------------------------------------------------------

/// Renders the accumulated [findings] as the Phase 1 Performance_Report.
String renderPerformanceReport(List<AuditFinding> findings) {
  final buffer = StringBuffer()
    ..writeln('# Performance Report')
    ..writeln()
    ..writeln(
      'Heuristic static-scan output for Requirements 15.1, 15.4, 15.5, 15.9, 15.10. Every row '
      'below is a *candidate* for manual Approver review (applied later in '
      'Phase 5, tasks 33.1/33.3/33.4/33.6) — not an automatically-verified defect. The '
      'scan looks for undisposed controllers/`StreamSubscription`/`Timer` fields, '
      'eagerly-built lists of more than 20 static children, ungated `print(` '
      'calls, screens requesting the same repository/service/API data more than '
      'once per lifecycle, and static image/icon assets under `assets/images/**` '
      'exceeding 1 MB or more than 2x their maximum logical display size, under '
      '`lib/**/*.dart` and `assets/images/**`.',
    )
    ..writeln()
    ..writeln('Generated by `dart run tool/audit/perf_scan.dart`. This script does not modify any source file.')
    ..writeln();

  if (findings.isEmpty) {
    buffer.writeln('No findings.');
    return buffer.toString();
  }

  buffer
    ..writeln('| ID | Location | Description | Status |')
    ..writeln('|----|----------|-------------|--------|');
  for (final finding in findings) {
    buffer.writeln('| ${finding.id} | `${finding.location}` | ${finding.description} | ${finding.status.name} |');
  }
  buffer
    ..writeln()
    ..writeln('${findings.length} finding(s) total.');
  return buffer.toString();
}
