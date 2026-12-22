/// `tool/audit/theme_token_scan.dart`
///
/// The enforcement scan for the dark-theme overhaul
/// (`.agents/tasks/dark-theme-overhaul/design.md` > "Audit tooling"): it
/// walks `lib/**/*.dart` and reports every place a color decision escapes
/// the token contract, so the field-reported defect class — a fixed light
/// fill paired with a theme-derived foreground — cannot come back silently.
///
/// Six rules, numbered as in design.md:
///
/// 1. **Fixed colors** — `Color(0x…)`, `Colors.<named>` or one of the 22
///    fixed-light `AppTheme` palette constants, outside the allowlist.
///    `AppTheme`'s gradient and shadow getters are a separate,
///    **warning-only** rule: they carry geometry the token layer does not
///    own, so naming them is not by itself a defect.
/// 2. **Platform brightness** — the bare identifier `platformBrightness`
///    anywhere outside `lib/main.dart`.
/// 3. **Brightness branches** — `Theme.of(context).brightness` outside
///    `lib/core/theme/**` and `splash_screen.dart`.
/// 4. **Bound-pair co-occurrence** — a fixed panel fill may not share a
///    widget span with a foreground that flips independently of it.
/// 5. **Overlay style** — `setSystemUIOverlayStyle`/`systemOverlayStyle`
///    outside `lib/main.dart` (plus two full-bleed-media screens), and the
///    `SystemUiOverlayStyle(` constructor outside `system_overlay.dart`.
/// 6. **Seal check** — the seven sealed immersive screens must read no
///    theme color at all, and may not host a theme-reading child.
///
/// Two allowlist granularities, because file-level alone cannot express the
/// set: [themeTokenAllowlist] exempts whole files from rule 1, and any
/// single hit is suppressed by a `// token-exempt: <reason>` comment on the
/// line above it or trailing on its own line. [renderThemeTokenReport]
/// lists every suppression with its reason and file, so suppressions cannot
/// multiply quietly.
///
/// Like `a11y_scan.dart` this is a regex + parenthesis-balance heuristic,
/// not an AST parse; comments are blanked before matching (see
/// [stripCommentsPreservingOffsets]) but string literals are not, and
/// unusual formatting can produce a miss. It modifies no file under `lib/`.
///
/// Run via: `dart run tool/audit/theme_token_scan.dart`
library;

import 'dart:io';

import 'source_spans.dart';

// ─────────────────────────────────────────────────────────────────────────
// Model
// ─────────────────────────────────────────────────────────────────────────

/// The six design.md rules, plus the warning-only decor-constant rule that
/// rule 1 carves out.
enum ThemeTokenRule {
  /// Rule 1 — a raw color literal or a fixed-light `AppTheme` constant.
  fixedColor,

  /// Rule 1's warning-only half — `AppTheme`'s gradient/shadow getters.
  decorConstant,

  /// Rule 2 — a `platformBrightness` read outside `main.dart`.
  platformBrightness,

  /// Rule 3 — a `Theme.of(context).brightness` branch.
  brightnessBranch,

  /// Rule 4 — a bound panel fill sharing a span with a flipping foreground.
  boundPair,

  /// Rule 5 — an overlay style applied, or constructed, outside its owner.
  overlayStyle,

  /// Rule 6 — a sealed screen reading the theme, or hosting a reader.
  seal,
}

/// One scan hit inside a single file's source text.
///
/// [line] is 1-indexed, matching the line numbers editors and
/// `flutter analyze` report, so a hit's location reads as
/// `path/to/file.dart:42`.
class ThemeTokenHit {
  const ThemeTokenHit({
    required this.line,
    required this.rule,
    required this.snippet,
    required this.description,
    this.suppressionReason,
  });

  final int line;
  final ThemeTokenRule rule;

  /// The matched source text, for the report's row.
  final String snippet;
  final String description;

  /// The reason given by a `// token-exempt:` comment, or `null` when the
  /// hit is live.
  final String? suppressionReason;

  /// Whether a `// token-exempt:` comment with a non-empty reason covers
  /// this hit.
  bool get isSuppressed => suppressionReason != null;

  /// Whether this hit only warns. Gradient/shadow constants carry geometry
  /// the token layer does not own, so they are surfaced without failing.
  bool get isWarning => rule == ThemeTokenRule.decorConstant;

  /// Whether this hit has to be fixed: live, and not warning-only.
  bool get isBlocking => !isSuppressed && !isWarning;

  ThemeTokenHit suppressedWith(String reason) => ThemeTokenHit(
        line: line,
        rule: rule,
        snippet: snippet,
        description: description,
        suppressionReason: reason,
      );
}

// ─────────────────────────────────────────────────────────────────────────
// Allowlists
// ─────────────────────────────────────────────────────────────────────────

/// Files that may contain raw color literals and fixed palette constants —
/// design.md > "Intentionally fixed (the scan's allowlist)".
///
/// This grants permission to *contain literals*; it is not a claim that the
/// file is unchanged, and it exempts nothing but rule 1 (and its
/// warning-only decor half). Rules 2-6 apply to every file in `lib/`, which
/// is why rule 4 keeps its pre-migration pattern: that is the only rule
/// still biting inside these files.
const Map<String, String> themeTokenAllowlist = <String, String>{
  'lib/core/theme/app_theme.dart':
      'The raw palette — naming literal hexes is the point.',
  'lib/core/theme/design_tokens.dart':
      'The token definitions — every role is written out literally so it '
          'can be audited against the contrast tables.',
  'lib/core/theme/theme_manager.dart':
      'The theme builder must be free to name raw values.',
  'lib/core/theme/system_overlay.dart':
      'The one legal SystemUiOverlayStyle producer.',
  'lib/main.dart':
      'The one legal platformBrightness reader and overlay-style caller; '
          'its debug ErrorWidget and pre-theme placeholder run before the '
          'theme exists.',
  'lib/features/kalpataru/kalpataru_page.dart':
      'Sealed immersive screen (Checkpoint 32 / Requirement 14.7): fixed '
          'dark backdrop, fixed white card, zero theme reads.',
  'lib/features/kalpataru/kalpataru_experiences_widget.dart':
      'Sealed immersive screen — renders inside kalpataru_page.dart\'s '
          'fixed white card.',
  'lib/features/chakras/chakra_landing_page.dart':
      'Sealed immersive screen: per-chakra saturated backdrop.',
  'lib/features/chakras/chakra_detail_page.dart':
      'Sealed immersive screen: chakra_landing_page\'s detail sibling, same '
          'fixed treatment.',
  'lib/features/kundalini_science/kundalini_science_page.dart':
      'Sealed immersive screen.',
  'lib/features/guru_journey/guru_journey_page.dart': 'Sealed immersive '
      'screen.',
  'lib/features/audio/now_playing_screen.dart':
      'Sealed media screen: black scrim over blurred album art with white '
          'controls — the universal player convention.',
  'lib/features/splash/splash_screen.dart':
      'Brand identity: the logo PNG has alpha, the light background '
          'byte-matches flutter_native_splash.yaml\'s color, and the dark '
          'side already reads AppColorTokens.dark.background.',
  'lib/features/learnings/widgets/native_hls_player.dart':
      'Video-player chrome over video, which is neither light nor dark.',
  'lib/features/learnings/widgets/hls_video_player.dart':
      'Video-player chrome over video.',
  'lib/features/learnings/widgets/cloudflare_video_player.dart':
      'Video-player chrome over video.',
  'lib/features/learnings/widgets/simple_hls_player.dart':
      'Video-player chrome over video.',
  'lib/features/video/youtube_player.dart': 'Video-player chrome over '
      'video.',
  'lib/features/video/youtube_shorts_player.dart':
      'Full-screen shorts player: fixed black letterbox and white controls '
          'over video, which is neither light nor dark.',
  'lib/test_audio_api.dart': 'Unrouted dev scratch page.',
};

/// The seven sealed immersive screens rule 6 asserts the seal of.
const Set<String> sealedScreens = <String>{
  'lib/features/kalpataru/kalpataru_page.dart',
  'lib/features/kalpataru/kalpataru_experiences_widget.dart',
  'lib/features/chakras/chakra_landing_page.dart',
  'lib/features/chakras/chakra_detail_page.dart',
  'lib/features/kundalini_science/kundalini_science_page.dart',
  'lib/features/guru_journey/guru_journey_page.dart',
  'lib/features/audio/now_playing_screen.dart',
};

/// The "renders inside a sealed host" list (rule 6b): a theme-reading
/// widget a sealed screen may instantiate, mapped to the argument that must
/// be passed `true` at the sealed call site to make the guest paint the
/// host's fixed palette instead of the theme.
const Map<String, String> sealedHostGuests = <String, String>{
  'YouTubePlaylistSection': 'fixedPalette',
};

/// Files allowed to read `Theme.of(context).brightness` (rule 3).
const Set<String> _brightnessBranchAllowed = <String>{
  'lib/features/splash/splash_screen.dart',
};

/// Files allowed to APPLY an overlay style (rule 5's first pattern), on the
/// documented condition that they restore the themed style on `dispose()`.
const Set<String> _overlayStyleAllowed = <String>{
  'lib/main.dart',
  'lib/features/audio/now_playing_screen.dart',
  'lib/features/onboarding/onboarding_screen.dart',
};

/// The one file allowed to CONSTRUCT a `SystemUiOverlayStyle` (rule 5's
/// second pattern) — what keeps `overlayStyleFor` the single producer
/// rather than merely the single caller.
const String _overlayStyleProducer = 'lib/core/theme/system_overlay.dart';

// ─────────────────────────────────────────────────────────────────────────
// Patterns
// ─────────────────────────────────────────────────────────────────────────

/// Rule 1: raw literals. Longest alternative first so `textPrimaryDark`
/// cannot be reported as `textPrimary`.
final RegExp _rawColorLiteral = RegExp(r'Color\(0x|Colors\.[a-zA-Z]+');
final RegExp _fixedPaletteConstant = RegExp(
  r'AppTheme\.('
  r'primaryButton|primary|saffron|lightSaffron|gold|cream|cardSurface|beige|'
  r'white|textPrimaryDark|textPrimary|textSecondaryDark|textSecondary|'
  r'textHint|textCaption|darkBrown|softGray|tagBg|tagBorder|inputBg|success|'
  r'badge)\b',
);
final RegExp _decorConstant = RegExp(
  r'AppTheme\.(bgGradient|primaryGradient|goldGradient|saffronGradient|'
  r'spiritualGradient|cardGradient|softShadow|cardShadow|glowShadow)\b',
);

/// Rule 2. The BARE identifier rather than a `MediaQuery`-shaped read:
/// `platformDispatcher.platformBrightness`,
/// `View.of(context).platformBrightness`,
/// `PlatformDispatcher.instance.platformBrightness` and
/// `MediaQuery.platformBrightnessOf(context)` all contain it, and all of
/// them bypass the in-app Light/Dark setting the same way.
final RegExp _platformBrightness = RegExp(r'platformBrightness');

/// Rule 3. The lookbehind keeps `SliderTheme.of(context)` and friends out:
/// an inherited *component* theme is not the app brightness.
final RegExp _brightnessBranch =
    RegExp(r'(?<![A-Za-z0-9_])Theme\.of\(context\)\.brightness');

/// Rule 4 — fills whose foreground is bound by the contract.
final RegExp _boundFill = RegExp(
  r'colors\.parchment(?![A-Za-z0-9_])|colours\.parchment(?![A-Za-z0-9_])|'
  r'parchmentPanel\(context\)|colors\.mediaControlPlate\b',
);

/// Rule 4 — foregrounds that flip independently of a bound fill.
final RegExp _unboundForeground = RegExp(
  r'textTheme\.|colorScheme\.on[A-Z]\w*|colors\.onSurfaceMuted\b|'
  r'colors\.onSurface\b|colors\.onBackground\b',
);

/// Rule 4's pre-migration form, retained so the rule still means something
/// inside the allowlisted files, where rule 1 is not checked.
final RegExp _legacyFill =
    RegExp(r'AppTheme\.(tagBg|cream|cardSurface|white|beige|inputBg)\b');
final RegExp _legacyForeground = RegExp(r'textTheme\.|colorScheme\.on');

/// Rule 5.
final RegExp _overlayStyleApplied =
    RegExp(r'setSystemUIOverlayStyle|systemOverlayStyle');
final RegExp _overlayStyleConstructed = RegExp(r'SystemUiOverlayStyle\s*\(');

/// Rule 6a. `themeManager` is deliberately absent: reading the top-level
/// manager is not a `BuildContext` color lookup, and it is how
/// `now_playing_screen.dart` obtains the style it restores on `dispose()`.
/// The lookbehind on `Theme.of` excludes component-theme lookups
/// (`SliderTheme.of(context)`, `IconTheme.of(context)`), which carry
/// geometry rather than a palette.
final RegExp _themeRead = RegExp(r'(?<![A-Za-z0-9_])Theme\.of\(context\)|'
    r'DesignTokens\.of\(|textTheme|colorScheme');

/// What makes a class "theme-reading" for rule 6b's purposes.
final RegExp _designTokenRead =
    RegExp(r'DesignTokens\.of\(|(?<![A-Za-z0-9_])Theme\.of\(context\)');

/// Any capitalised constructor invocation — the span unit rule 4 and rule
/// 6b work in.
final RegExp _constructorCall = RegExp(r'\b[A-Z][A-Za-z0-9_]*(?:\.\w+)?\s*\(');

/// A constructor argument that makes a span a *panel* rather than a paint
/// object: `BoxDecoration`/`TextStyle`/`LinearGradient` take none of these,
/// so a fill's panel is the nearest enclosing widget that actually has
/// content inside it.
final RegExp _contentArgument = RegExp(
  r'\b(child|children|title|subtitle|content|label|icon|leading|trailing|'
  r'body|header|footer)\s*:',
);

/// A `// token-exempt: <reason>` suppression. The reason must be non-empty
/// after trimming.
final RegExp _tokenExempt = RegExp(r'//\s*token-exempt:\s*(.+)');

/// A `class Foo` declaration — public or private — used to attribute theme
/// reads to the class that performs them (rule 6b).
final RegExp _classDeclaration = RegExp(
  r'(?:^|\n)\s*(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+|'
  r'mixin\s+)*class\s+([A-Za-z_][A-Za-z0-9_]*)',
);

// ─────────────────────────────────────────────────────────────────────────
// Scan
// ─────────────────────────────────────────────────────────────────────────

/// Scans one file's Dart source [content] for the six rules.
///
/// [path] is the file's repo-relative, forward-slashed path
/// (`lib/features/home/home_page.dart`). It selects which rules apply:
/// without it, only the path-independent half of the contract is checked,
/// which is what the rule-by-rule unit tests want. [themeReadingClasses] is
/// the corpus-level input to rule 6b — the public class names declared in
/// files that read the theme (see [collectThemeReadingClasses]); rule 6b is
/// inert when it is empty.
///
/// Hits are returned in line order, including suppressed ones: the report
/// has to be able to list a suppression with its reason, and the gate
/// filters on [ThemeTokenHit.isBlocking].
List<ThemeTokenHit> scanThemeTokens(
  String content, {
  String path = '',
  Set<String> themeReadingClasses = const <String>{},
}) {
  // Comments are blanked (offsets preserved) so a doc comment that merely
  // NAMES a pattern is not a hit, and so rule 6a's "outside comments" is
  // true of every rule rather than just that one.
  final String source = stripCommentsPreservingOffsets(content);
  final List<String> lines = content.split('\n');
  final hits = <ThemeTokenHit>[];

  void add(int offset, ThemeTokenRule rule, String snippet, String message) {
    final int line = lineNumber(source, offset);
    final String? reason = _suppressionReason(lines, line);
    hits.add(ThemeTokenHit(
      line: line,
      rule: rule,
      snippet: snippet,
      description: message,
      suppressionReason: reason,
    ));
  }

  final bool allowlisted = themeTokenAllowlist.containsKey(path);
  final bool isSealed = sealedScreens.contains(path);

  // ── Rule 1 — fixed colors ───────────────────────────────────────────
  if (!allowlisted) {
    for (final match in _rawColorLiteral.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.fixedColor,
        match.group(0)!,
        'Rule 1: raw color literal. A color decision belongs in '
        'AppColorTokens, read through DesignTokens.of(context).colors, so '
        'it has a light AND a dark value.',
      );
    }
    for (final match in _fixedPaletteConstant.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.fixedColor,
        match.group(0)!,
        'Rule 1: fixed-light AppTheme palette constant. AppTheme is the raw '
        'light palette — it has no dark value, so this paints a light color '
        'on the dark canvas.',
      );
    }
    for (final match in _decorConstant.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.decorConstant,
        match.group(0)!,
        'Rule 1 (warning): AppTheme gradient/shadow constant. These carry '
        'geometry the token layer does not own; check that the COLORS in it '
        'are right for both themes (shadowColor / accentGradientStops).',
      );
    }
  }

  // ── Rule 2 — platform brightness ────────────────────────────────────
  if (path != 'lib/main.dart') {
    for (final match in _platformBrightness.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.platformBrightness,
        match.group(0)!,
        'Rule 2: platformBrightness read outside main.dart. The OS '
        'brightness reaches the app in exactly one place; everything else '
        'reads the resolved theme, so the in-app Light/Dark setting cannot '
        'be bypassed.',
      );
    }
  }

  // ── Rule 3 — brightness branches ────────────────────────────────────
  if (!path.startsWith('lib/core/theme/') &&
      !_brightnessBranchAllowed.contains(path)) {
    for (final match in _brightnessBranch.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.brightnessBranch,
        match.group(0)!,
        'Rule 3: Theme.of(context).brightness branch. Branching at the call '
        'site is what let a fixed fill and a flipping foreground drift '
        'apart — read the role off DesignTokens.of(context).colors instead.',
      );
    }
  }

  // ── Rule 4 — bound-pair co-occurrence ───────────────────────────────
  hits.addAll(_coOccurrenceHits(
    source,
    lines,
    fill: _boundFill,
    foreground: _unboundForeground,
    message: 'Rule 4: a parchment/media-plate fill shares a widget span '
        'with a foreground that is not bound to it. A fixed panel carries '
        'its own text colors (onParchment/onParchmentMuted, '
        'onMediaControl) — a surface-bound foreground flips while the panel '
        'does not, which is the reported defect.',
  ));
  hits.addAll(_coOccurrenceHits(
    source,
    lines,
    fill: _legacyFill,
    foreground: _legacyForeground,
    message: 'Rule 4 (pre-migration form): a fixed-light AppTheme fill '
        'shares a widget span with a theme-derived foreground. This is the '
        'exact signature of the field-reported defect.',
  ));

  // ── Rule 5 — overlay style ──────────────────────────────────────────
  if (!_overlayStyleAllowed.contains(path)) {
    for (final match in _overlayStyleApplied.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.overlayStyle,
        match.group(0)!,
        'Rule 5: overlay style applied outside main.dart. An '
        'AppBar.systemOverlayStyle or an imperative '
        'SystemChrome.setSystemUIOverlayStyle wins over main.dart\'s '
        'ancestor AnnotatedRegion, which is how dark status-bar icons ended '
        'up on the dark canvas.',
      );
    }
  }
  if (path != _overlayStyleProducer) {
    for (final match in _overlayStyleConstructed.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.overlayStyle,
        match.group(0)!,
        'Rule 5: SystemUiOverlayStyle constructed outside '
        'system_overlay.dart. Call overlayStyleFor(brightness) instead, so '
        'the status bar comes from the same token contract as the pixels '
        'below it.',
      );
    }
  }

  // ── Rule 6 — the seal ───────────────────────────────────────────────
  if (isSealed) {
    for (final match in _themeRead.allMatches(source)) {
      add(
        match.start,
        ThemeTokenRule.seal,
        match.group(0)!,
        'Rule 6a: a sealed fixed-palette screen read a theme color. The '
        'literal exemption holds only while the file reads NO theme value; '
        'a theme read here means one half of a pair flips and the other '
        'does not. Migrate the screen properly or drop the read.',
      );
    }
    for (final span in balancedSpans(source, _constructorCall)) {
      final String invocation = source.substring(span.start, span.end + 1);
      final String className = invocation
          .substring(0, invocation.indexOf('('))
          .trim()
          .split('.')
          .first;
      if (!themeReadingClasses.contains(className)) continue;
      final String? requiredArgument = sealedHostGuests[className];
      if (requiredArgument != null &&
          RegExp('$requiredArgument\\s*:\\s*true').hasMatch(invocation)) {
        continue;
      }
      add(
        span.start,
        ThemeTokenRule.seal,
        className,
        requiredArgument == null
            ? 'Rule 6b: a sealed screen instantiates $className, which '
                'reads the theme — so this subtree flips inside a file '
                'whose seal says nothing does. Give the widget a '
                'fixed-palette path and add it to sealedHostGuests, or '
                'drop it from the sealed screen.'
            : 'Rule 6b: $className renders inside a sealed host but this '
                'call site does not pass $requiredArgument: true, so the '
                'guest paints the theme instead of the host\'s fixed '
                'palette.',
      );
    }
  }

  hits.sort((a, b) {
    final int byLine = a.line.compareTo(b.line);
    return byLine != 0 ? byLine : a.rule.index.compareTo(b.rule.index);
  });
  return hits;
}

/// Rule 4's mechanism, shared by its post- and pre-migration forms.
///
/// For each [fill] occurrence the "panel" is the INNERMOST enclosing
/// constructor span that has content inside it (an argument matching
/// [_contentArgument]). That is what makes the rule precise enough to
/// enforce: the innermost span around `color: colors.parchment` is usually
/// a `BoxDecoration(...)`, which holds no text, while the whole page's
/// `Column(children: …)` holds every sibling that is NOT on the panel.
/// Taking the nearest content-bearing ancestor lands on the `Container`/
/// `Card`/`ListTile` the fill actually paints, so a foreground found inside
/// it really does sit on that fill.
List<ThemeTokenHit> _coOccurrenceHits(
  String source,
  List<String> lines, {
  required RegExp fill,
  required RegExp foreground,
  required String message,
}) {
  final fillMatches = fill.allMatches(source).toList();
  if (fillMatches.isEmpty) return const <ThemeTokenHit>[];

  final panels = balancedSpans(source, _constructorCall)
      .where((span) =>
          _contentArgument.hasMatch(source.substring(span.start, span.end + 1)))
      .toList();

  final hits = <ThemeTokenHit>[];
  final reported = <int>{};
  for (final fillMatch in fillMatches) {
    Span? panel;
    for (final span in panels) {
      if (!span.containsStrictly(fillMatch.start)) continue;
      if (panel == null || span.start > panel.start) panel = span;
    }
    if (panel == null) continue;

    final String block = source.substring(panel.start, panel.end + 1);
    for (final match in foreground.allMatches(block)) {
      final int offset = panel.start + match.start;
      if (!reported.add(offset)) continue;
      final int line = lineNumber(source, offset);
      hits.add(ThemeTokenHit(
        line: line,
        rule: ThemeTokenRule.boundPair,
        snippet: '${fillMatch.group(0)} + ${match.group(0)}',
        description: message,
        suppressionReason: _suppressionReason(lines, line),
      ));
    }
  }
  return hits;
}

/// The reason given by a `// token-exempt:` comment covering [line]
/// (1-indexed), or `null` when the hit is live.
///
/// A hit is suppressed when the immediately preceding line, or a trailing
/// comment on the hit's own line, matches `//\s*token-exempt:\s*(.+)` with a
/// NON-EMPTY reason — an exemption without a stated reason is not an
/// exemption.
String? _suppressionReason(List<String> lines, int line) {
  String? reasonIn(int index) {
    if (index < 0 || index >= lines.length) return null;
    final match = _tokenExempt.firstMatch(lines[index]);
    if (match == null) return null;
    final String reason = match.group(1)!.trim();
    return reason.isEmpty ? null : reason;
  }

  return reasonIn(line - 1) ?? reasonIn(line - 2);
}

/// Replaces every `//` and `/* … */` comment in [content] with spaces,
/// keeping the string's length and every newline — so offsets, and
/// therefore line numbers, are unchanged.
///
/// String literals are left intact (they are scanned as-is), but their
/// contents cannot start a comment: `'https://x'` stays whole.
String stripCommentsPreservingOffsets(String content) {
  final out = StringBuffer();
  var i = 0;
  while (i < content.length) {
    final String char = content[i];
    final String next = i + 1 < content.length ? content[i + 1] : '';

    if (char == '/' && next == '/') {
      while (i < content.length && content[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    if (char == '/' && next == '*') {
      while (i < content.length) {
        if (content[i] == '*' && i + 1 < content.length && content[i + 1] == '/') {
          out.write('  ');
          i += 2;
          break;
        }
        out.write(content[i] == '\n' ? '\n' : ' ');
        i++;
      }
      continue;
    }
    if (char == "'" || char == '"') {
      final int end = _stringLiteralEnd(content, i);
      out.write(content.substring(i, end));
      i = end;
      continue;
    }
    out.write(char);
    i++;
  }
  return out.toString();
}

/// The index just past the string literal starting at [start].
int _stringLiteralEnd(String content, int start) {
  final String quote = content[start];
  final bool triple = content.startsWith(quote * 3, start);
  final String terminator = triple ? quote * 3 : quote;
  var i = start + terminator.length;
  while (i < content.length) {
    if (content[i] == r'\') {
      i += 2;
      continue;
    }
    if (content.startsWith(terminator, i)) return i + terminator.length;
    if (!triple && content[i] == '\n') return i; // unterminated — bail out
    i++;
  }
  return content.length;
}

/// The public class names whose own rendering reads the theme, collected
/// from [sourcesByPath] (repo-relative path -> source text).
///
/// Rule 6b's input: a grep scoped to the seven sealed files cannot see a
/// theme-reading *child*, so the scan re-derives the set on every run. The
/// attribution is per CLASS, not per file — `app_image.dart` holds the
/// `dimmedInDark` free function (a theme read) next to an `AppImage` widget
/// that paints fixed placeholders, and `youtube_playlist_section.dart`
/// holds a plain `PlaylistConfig` data class next to a widget that does
/// flip. A file-granular answer would call both of those theme-reading and
/// make the rule cry wolf on every sealed screen.
///
/// A class counts when (a) its own body reads the theme, (b) it references
/// another theme-reading class in the same library — which is how
/// `_YouTubePlaylistSectionState` inherits its `_SectionPalette` read — or
/// (c) it is the public half of such a class: a `StatefulWidget`'s palette
/// lives in its private `State`, so a private theme-reading class marks
/// every public class whose name it contains. Only public names are
/// returned; a private class is not visible from another library, so a
/// `_Foo(` inside a sealed file is never the `_Foo` declared elsewhere.
Set<String> collectThemeReadingClasses(Map<String, String> sourcesByPath) {
  final classes = <String>{};
  sourcesByPath.forEach((path, content) {
    if (sealedScreens.contains(path)) return;
    final Map<String, String> bodies =
        _classBodies(stripCommentsPreservingOffsets(content));
    if (bodies.isEmpty) return;

    final reading = <String>{
      for (final entry in bodies.entries)
        if (_designTokenRead.hasMatch(entry.value)) entry.key,
    };

    // (b) propagate along same-library references, to a fixpoint.
    var changed = true;
    while (changed) {
      changed = false;
      for (final entry in bodies.entries) {
        if (reading.contains(entry.key)) continue;
        final bool referencesReader = reading.any((name) =>
            RegExp('(?<![A-Za-z0-9_])${RegExp.escape(name)}(?![A-Za-z0-9_])')
                .hasMatch(entry.value));
        if (referencesReader) {
          reading.add(entry.key);
          changed = true;
        }
      }
    }

    // (c) a private State marks its public widget.
    for (final name in bodies.keys) {
      if (name.startsWith('_')) continue;
      final bool hasReadingPrivateHalf = reading
          .any((other) => other.startsWith('_') && other.contains(name));
      if (hasReadingPrivateHalf) reading.add(name);
    }

    classes.addAll(reading.where((name) => !name.startsWith('_')));
  });
  return classes;
}

/// Every class declared in [source], mapped to its `{ … }` body.
Map<String, String> _classBodies(String source) {
  final bodies = <String, String>{};
  for (final match in _classDeclaration.allMatches(source)) {
    final int brace = source.indexOf('{', match.end);
    if (brace == -1) continue;
    final int end = _matchingBraceEnd(source, brace);
    bodies[match.group(1)!] =
        source.substring(brace, end == -1 ? source.length : end);
  }
  return bodies;
}

int _matchingBraceEnd(String source, int openBraceIndex) {
  var depth = 0;
  for (var i = openBraceIndex; i < source.length; i++) {
    final String char = source[i];
    if (char == '{') {
      depth++;
    } else if (char == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

// ─────────────────────────────────────────────────────────────────────────
// Report
// ─────────────────────────────────────────────────────────────────────────

/// The hits found in one file, as the report groups them.
class ThemeTokenFileResult {
  const ThemeTokenFileResult({required this.path, required this.hits});

  final String path;
  final List<ThemeTokenHit> hits;

  List<ThemeTokenHit> get blocking =>
      hits.where((h) => h.isBlocking).toList(growable: false);
  List<ThemeTokenHit> get warnings =>
      hits.where((h) => h.isWarning && !h.isSuppressed).toList(growable: false);
  List<ThemeTokenHit> get suppressions =>
      hits.where((h) => h.isSuppressed).toList(growable: false);
}

/// Renders the scan's markdown report: the blocking hits per file, the
/// warning-only decor hits, and every suppression with its stated reason.
String renderThemeTokenReport(List<ThemeTokenFileResult> results) {
  final blocking = results.expand((r) => r.blocking).length;
  final warnings = results.expand((r) => r.warnings).length;
  final suppressions =
      results.expand((r) => r.suppressions).toList(growable: false);

  final buffer = StringBuffer()
    ..writeln('# Theme token scan')
    ..writeln()
    ..writeln('Enforcement scan for the dark-theme overhaul '
        '(`.agents/tasks/dark-theme-overhaul/design.md` > "Audit tooling"). '
        'Every row is a place a color decision escapes the token contract: '
        'a fixed fill that cannot follow the theme, a brightness branch at '
        'a call site, an overlay style applied outside its one owner, or a '
        'sealed screen that has started reading the theme.')
    ..writeln()
    ..writeln('Generated by `dart run tool/audit/theme_token_scan.dart`. '
        'This script modifies no source file.')
    ..writeln()
    ..writeln('| | Count |')
    ..writeln('|---|---|')
    ..writeln('| Blocking hits | $blocking |')
    ..writeln('| Warnings (gradient/shadow geometry) | $warnings |')
    ..writeln('| Suppressed (`// token-exempt:`) | ${suppressions.length} |')
    ..writeln('| Allowlisted files | ${themeTokenAllowlist.length} |')
    ..writeln();

  buffer
    ..writeln('## Blocking hits')
    ..writeln();
  if (blocking == 0) {
    buffer
      ..writeln('None.')
      ..writeln();
  } else {
    buffer
      ..writeln('| Location | Rule | Match | Why |')
      ..writeln('|---|---|---|---|');
    for (final result in results) {
      for (final hit in result.blocking) {
        buffer.writeln('| `${result.path}:${hit.line}` | ${hit.rule.name} | '
            '`${hit.snippet}` | ${hit.description} |');
      }
    }
    buffer.writeln();
  }

  buffer
    ..writeln('## Blocking hits per file')
    ..writeln();
  final withHits =
      results.where((r) => r.blocking.isNotEmpty).toList(growable: false)
        ..sort((a, b) => b.blocking.length.compareTo(a.blocking.length));
  if (withHits.isEmpty) {
    buffer
      ..writeln('None.')
      ..writeln();
  } else {
    buffer
      ..writeln('| Count | File |')
      ..writeln('|---|---|');
    for (final result in withHits) {
      buffer.writeln('| ${result.blocking.length} | `${result.path}` |');
    }
    buffer.writeln();
  }

  buffer
    ..writeln('## Warnings')
    ..writeln();
  if (warnings == 0) {
    buffer
      ..writeln('None.')
      ..writeln();
  } else {
    buffer
      ..writeln('| Location | Match |')
      ..writeln('|---|---|');
    for (final result in results) {
      for (final hit in result.warnings) {
        buffer.writeln(
            '| `${result.path}:${hit.line}` | `${hit.snippet}` |');
      }
    }
    buffer.writeln();
  }

  buffer
    ..writeln('## Suppressions')
    ..writeln()
    ..writeln('Line-level `// token-exempt: <reason>` exemptions. A '
        'suppression with no stated reason does not suppress.')
    ..writeln();
  if (suppressions.isEmpty) {
    buffer
      ..writeln('None.')
      ..writeln();
  } else {
    buffer
      ..writeln('| Location | Match | Reason |')
      ..writeln('|---|---|---|');
    for (final result in results) {
      for (final hit in result.suppressions) {
        buffer.writeln('| `${result.path}:${hit.line}` | `${hit.snippet}` | '
            '${hit.suppressionReason} |');
      }
    }
    buffer.writeln();
  }

  buffer
    ..writeln('## Allowlist')
    ..writeln()
    ..writeln('Files that may contain raw literals (rule 1 only — rules 2-6 '
        'still apply to them).')
    ..writeln()
    ..writeln('| File | Reason |')
    ..writeln('|---|---|');
  themeTokenAllowlist.forEach((path, reason) {
    buffer.writeln('| `$path` | $reason |');
  });
  buffer.writeln();

  return buffer.toString();
}

// ─────────────────────────────────────────────────────────────────────────
// Entry point
// ─────────────────────────────────────────────────────────────────────────

Future<void> main(List<String> args) async {
  final String repoRoot = _findRepoRoot();
  final libDir = Directory('$repoRoot/lib');
  if (!libDir.existsSync()) {
    stderr.writeln('theme_token_scan: no lib/ directory found at $repoRoot '
        '— nothing to scan.');
    exitCode = 1;
    return;
  }

  final files = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final sources = <String, String>{};
  for (final file in files) {
    sources[_relativeToRepoRoot(file.path, repoRoot)] =
        await file.readAsString();
  }

  final Set<String> themeReadingClasses = collectThemeReadingClasses(sources);
  final results = <ThemeTokenFileResult>[];
  sources.forEach((path, content) {
    final hits = scanThemeTokens(
      content,
      path: path,
      themeReadingClasses: themeReadingClasses,
    );
    if (hits.isNotEmpty) {
      results.add(ThemeTokenFileResult(path: path, hits: hits));
    }
  });

  final reportFile =
      File('$repoRoot/.agents/tasks/dark-theme-overhaul/theme-token-scan.md');
  reportFile.parent.createSync(recursive: true);
  reportFile.writeAsStringSync(renderThemeTokenReport(results));

  final int blocking = results.fold(0, (sum, r) => sum + r.blocking.length);
  final int warnings = results.fold(0, (sum, r) => sum + r.warnings.length);
  final int suppressed =
      results.fold(0, (sum, r) => sum + r.suppressions.length);
  stdout.writeln('theme_token_scan: scanned ${sources.length} file(s) under '
      'lib/, found $blocking blocking hit(s) in '
      '${results.where((r) => r.blocking.isNotEmpty).length} file(s), '
      '$warnings warning(s), $suppressed suppression(s).');
  stdout.writeln('Report written to ${reportFile.path}');
}

/// Walks upward from this script's own location to find the repo root
/// (identified by the presence of `pubspec.yaml`), so the scan behaves the
/// same regardless of the working directory `dart run` is invoked from.
String _findRepoRoot() {
  var dir = File(Platform.script.toFilePath()).parent;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) return dir.path;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('theme_token_scan: could not locate pubspec.yaml '
          'above ${Platform.script}');
    }
    dir = parent;
  }
}

String _relativeToRepoRoot(String filePath, String repoRoot) {
  final String normalizedRoot = repoRoot.endsWith(Platform.pathSeparator)
      ? repoRoot
      : '$repoRoot${Platform.pathSeparator}';
  final String relative = filePath.startsWith(normalizedRoot)
      ? filePath.substring(normalizedRoot.length)
      : filePath;
  return relative.replaceAll(r'\', '/');
}
