/// `tool/audit/source_spans.dart`
///
/// The parenthesis-balance primitives shared by the source scans under
/// `tool/audit/`.
///
/// These started life as library-private helpers inside `a11y_scan.dart`
/// (`_Span`, `_balancedSpans`, `_matchingParenEnd`, `_lineNumber`). The
/// dark-theme overhaul's `theme_token_scan.dart` needs the same
/// "constructor call to its balanced closing paren" notion for its
/// co-occurrence rule, and a library-private helper cannot be imported — so
/// they live here, public, and `a11y_scan.dart` imports them instead of
/// declaring its own. The move is behavior-preserving;
/// `test/tool/audit/a11y_scan_test.dart` passing unchanged is the proof.
///
/// This is a regex + depth-counting heuristic, not an AST parse: a `(` or
/// `)` inside a string literal or a comment counts toward the depth, so
/// unusual source can produce a miss or an over-flag. Callers treat the
/// results as candidates.
library;

/// A half-open-ish source range: [start] is the offset of the matched
/// construct's first character, [end] the offset of the `)` that closes it.
class Span {
  const Span(this.start, this.end);

  final int start;
  final int end;

  /// Whether [offset] falls strictly inside this span (so a construct is
  /// "inside" a wrapper only when it is genuinely nested, not when it *is*
  /// the wrapper).
  bool containsStrictly(int offset) => offset > start && offset < end;
}

/// Every `startPattern` match in [content], paired with the `)` that
/// balances the `(` the match ends on.
///
/// `startPattern` is expected to end at an opening parenthesis (e.g.
/// `RegExp(r'\bSemantics\s*\(')`). Matches whose parentheses never balance
/// are dropped rather than reported with a bogus extent.
List<Span> balancedSpans(String content, RegExp startPattern) {
  final spans = <Span>[];
  for (final match in startPattern.allMatches(content)) {
    final openParen = match.end - 1;
    final closeParen = matchingParenEnd(content, openParen);
    if (closeParen != -1) {
      spans.add(Span(match.start, closeParen));
    }
  }
  return spans;
}

/// Returns the index of the `)` that matches the `(` at [openParenIndex] by
/// simple depth counting, or -1 if the parentheses never balance out within
/// [content] (treated as "give up on this match" by callers).
int matchingParenEnd(String content, int openParenIndex) {
  var depth = 0;
  for (var i = openParenIndex; i < content.length; i++) {
    final char = content[i];
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

/// The 1-indexed line [offset] falls on, matching the line numbers editors
/// and `flutter analyze` report.
int lineNumber(String content, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < content.length; i++) {
    if (content[i] == '\n') line++;
  }
  return line;
}
