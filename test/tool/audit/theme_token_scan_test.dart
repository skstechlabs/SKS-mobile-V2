// Unit tests for the pure scanning/rendering logic in
// tool/audit/theme_token_scan.dart — the enforcement scan for the
// dark-theme overhaul (.agents/tasks/dark-theme-overhaul/design.md >
// "Audit tooling").
//
// Every rule is exercised against an inline source fixture, so the cases
// stay precise and do not depend on the real lib/ tree's contents. Rule 4
// is covered in BOTH of its forms (the post-migration `colors.parchment`
// pattern and the legacy `AppTheme.tagBg` one, which is the only rule still
// biting inside an allowlisted file) and rule 6 in both of its clauses.
//
// The live lib/-wide zero-hit assertion is deliberately NOT here: the tail
// of the migration is still outstanding (see FEAT-006), and a gate that
// cannot pass yet is a red suite rather than a gate.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/theme_token_scan.dart';

/// A migrating feature file — no allowlist entry, no seal.
const String _featurePath = 'lib/features/learnings/learnings_page.dart';

List<ThemeTokenHit> _blocking(
  String source, {
  String path = _featurePath,
  Set<String> themeReadingClasses = const <String>{},
}) =>
    scanThemeTokens(source,
            path: path, themeReadingClasses: themeReadingClasses)
        .where((hit) => hit.isBlocking)
        .toList();

void main() {
  group('rule 1 — fixed colors', () {
    test('flags a raw Color(0x…) literal', () {
      const source = '''
Widget build(BuildContext context) {
  return Container(color: const Color(0xFFFFF3E8));
}
''';

      final hits = _blocking(source);

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.fixedColor);
      expect(hits.single.line, 2);
    });

    test('flags a Colors.<named> literal', () {
      final hits = _blocking('final c = Colors.white;');

      expect(hits.single.rule, ThemeTokenRule.fixedColor);
      expect(hits.single.snippet, 'Colors.white');
    });

    test('flags a fixed-light AppTheme palette constant', () {
      final hits = _blocking('final c = AppTheme.cream;');

      expect(hits.single.rule, ThemeTokenRule.fixedColor);
      expect(hits.single.snippet, 'AppTheme.cream');
    });

    test('reports AppTheme.textPrimaryDark as itself, not as textPrimary',
        () {
      final hits = _blocking('final c = AppTheme.textPrimaryDark;');

      expect(hits.single.snippet, 'AppTheme.textPrimaryDark');
    });

    test('does not flag a token read', () {
      const source = '''
Widget build(BuildContext context) {
  final colors = DesignTokens.of(context).colors;
  return Container(color: colors.parchment);
}
''';

      expect(_blocking(source), isEmpty);
    });

    test('does not flag an allowlisted file', () {
      final hits = _blocking(
        'final c = Colors.white;',
        path: 'lib/core/theme/app_theme.dart',
      );

      expect(hits, isEmpty);
    });

    test('gradient/shadow constants warn rather than block', () {
      final hits = scanThemeTokens(
        'final s = AppTheme.softShadow;',
        path: _featurePath,
      );

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.decorConstant);
      expect(hits.single.isWarning, isTrue);
      expect(hits.single.isBlocking, isFalse);
    });

    test('ignores a literal named inside a comment', () {
      const source = '''
// The old fill was AppTheme.cream and Colors.white.
/* Colors.black too. */
final colors = DesignTokens.of(context).colors;
''';

      expect(_blocking(source), isEmpty);
    });
  });

  group('rule 2 — platform brightness', () {
    test('flags the bare identifier outside main.dart', () {
      const source = '''
final b = View.of(context).platformBrightness;
''';

      final hits = _blocking(source);

      expect(hits.single.rule, ThemeTokenRule.platformBrightness);
    });

    test('allows it in main.dart', () {
      const source = '''
final b = PlatformDispatcher.instance.platformBrightness;
''';

      expect(_blocking(source, path: 'lib/main.dart'), isEmpty);
    });
  });

  group('rule 3 — brightness branches', () {
    test('flags Theme.of(context).brightness in a feature file', () {
      const source = '''
final dark = Theme.of(context).brightness == Brightness.dark;
''';

      final hits = _blocking(source);

      expect(hits.single.rule, ThemeTokenRule.brightnessBranch);
    });

    test('allows it under lib/core/theme/ and in splash_screen.dart', () {
      const source = '''
final dark = Theme.of(context).brightness == Brightness.dark;
''';

      expect(_blocking(source, path: 'lib/core/theme/design_tokens.dart'),
          isEmpty);
      expect(_blocking(source, path: 'lib/features/splash/splash_screen.dart'),
          isEmpty);
    });

    test('does not mistake a component theme for the app brightness', () {
      const source = '''
final b = SliderTheme.of(context).brightness;
''';

      expect(_blocking(source), isEmpty);
    });
  });

  group('rule 4 — bound-pair co-occurrence, post-migration form', () {
    test('flags a surface foreground inside a parchment panel', () {
      const source = '''
Container(
  decoration: BoxDecoration(color: colors.parchment),
  child: Text(
    'body',
    style: TextStyle(color: colors.onSurface),
  ),
);
''';

      final hits = _blocking(source);

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.boundPair);
      expect(hits.single.line, 5);
      expect(hits.single.snippet, 'colors.parchment + colors.onSurface');
    });

    test('flags a textTheme read inside a parchmentPanel(context) panel',
        () {
      const source = '''
Container(
  color: parchmentPanel(context),
  child: Text('x', style: Theme.of(context).textTheme.bodyMedium),
);
''';

      final hits = _blocking(source);

      expect(hits.single.rule, ThemeTokenRule.boundPair);
      expect(hits.single.snippet,
          'parchmentPanel(context) + textTheme.');
    });

    test('flags a colorScheme.on* read inside a media-control plate', () {
      const source = '''
Container(
  color: colors.mediaControlPlate,
  child: Icon(Icons.play_arrow,
      color: Theme.of(context).colorScheme.onSurface),
);
''';

      final hits = _blocking(source);

      expect(hits.single.rule, ThemeTokenRule.boundPair);
    });

    test('accepts the foregrounds the contract measures against parchment',
        () {
      const source = '''
Container(
  decoration: BoxDecoration(color: colors.parchment),
  child: Column(
    children: [
      Text('title', style: TextStyle(color: colors.onParchment)),
      Text('body', style: TextStyle(color: onParchmentMuted(context))),
      Text('link', style: TextStyle(color: colors.accentText)),
    ],
  ),
);
''';

      expect(_blocking(source), isEmpty);
    });

    test('does not flag a surface foreground on a SIBLING of the panel', () {
      // The panel is the nearest content-bearing ancestor of the fill, so a
      // Text next to the panel is not "on" it.
      const source = '''
Column(
  children: [
    Container(
      decoration: BoxDecoration(color: colors.parchment),
      child: Text('on the panel',
          style: TextStyle(color: colors.onParchment)),
    ),
    Text('on the page', style: TextStyle(color: colors.onSurface)),
  ],
);
''';

      expect(_blocking(source), isEmpty);
    });

    test('does not flag colors.parchmentBorder as a parchment FILL', () {
      const source = '''
Container(
  decoration: BoxDecoration(
    border: Border.all(color: colors.parchmentBorder),
  ),
  child: Text('x', style: TextStyle(color: colors.onSurface)),
);
''';

      expect(_blocking(source), isEmpty);
    });
  });

  group('rule 4 — pre-migration form', () {
    test('bites inside an allowlisted file, where rule 1 is not checked',
        () {
      const source = '''
Container(
  decoration: const BoxDecoration(color: AppTheme.tagBg),
  child: Text('x', style: Theme.of(context).textTheme.bodyMedium),
);
''';

      final hits = _blocking(
        source,
        path: 'lib/features/learnings/widgets/native_hls_player.dart',
      );

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.boundPair);
      expect(hits.single.snippet, 'AppTheme.tagBg + textTheme.');
    });

    test('flags a colorScheme foreground on a cardSurface fill', () {
      const source = '''
Card(
  color: AppTheme.cardSurface,
  child: Text('x',
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
);
''';

      final hits = _blocking(
        source,
        path: 'lib/features/video/youtube_player.dart',
      );

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.boundPair);
    });
  });

  group('rule 5 — overlay style', () {
    test('flags an applied overlay style in a feature file', () {
      const source = '''
SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
''';

      final hits = _blocking(source);

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.overlayStyle);
    });

    test('allows the two full-bleed-media screens to APPLY one', () {
      const source = '''
SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
''';

      expect(
          _blocking(source,
              path: 'lib/features/onboarding/onboarding_screen.dart'),
          isEmpty);
      expect(
          _blocking(source,
              path: 'lib/features/audio/now_playing_screen.dart'),
          isEmpty);
    });

    test('flags the CONSTRUCTOR even in a screen allowed to apply a style',
        () {
      const source = '''
SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
  statusBarIconBrightness: Brightness.light,
));
''';

      final hits = _blocking(source,
          path: 'lib/features/onboarding/onboarding_screen.dart');

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.overlayStyle);
      expect(hits.single.snippet, startsWith('SystemUiOverlayStyle('));
    });

    test('allows the constructor in system_overlay.dart only', () {
      const source = '''
SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
  return SystemUiOverlayStyle(statusBarBrightness: brightness);
}
''';

      expect(_blocking(source, path: 'lib/core/theme/system_overlay.dart'),
          isEmpty);
    });

    test('does not treat SystemUiOverlayStyle.light as a constructor', () {
      const source = '''
const style = SystemUiOverlayStyle.light;
''';

      expect(_blocking(source, path: 'lib/main.dart'), isEmpty);
    });
  });

  group('rule 6a — the seal', () {
    const String sealed = 'lib/features/kalpataru/kalpataru_page.dart';

    test('flags a DesignTokens read in a sealed screen', () {
      const source = '''
Widget build(BuildContext context) {
  final colors = DesignTokens.of(context).colors;
  return Container(color: colors.surface);
}
''';

      final hits = _blocking(source, path: sealed);

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.seal);
    });

    test('flags a textTheme or colorScheme read in a sealed screen', () {
      const source = '''
final a = Theme.of(context).textTheme.bodyMedium;
final b = Theme.of(context).colorScheme.onSurface;
''';

      final hits = _blocking(source, path: sealed);

      expect(hits.where((h) => h.rule == ThemeTokenRule.seal), isNotEmpty);
    });

    test('permits reading the top-level themeManager', () {
      // How now_playing_screen.dart obtains the style it restores on
      // dispose(): not a BuildContext color lookup.
      const source = '''
@override
void initState() {
  super.initState();
  _restoreStyle = overlayStyleFor(themeManager.resolvedBrightness);
}
''';

      expect(
          _blocking(source,
              path: 'lib/features/audio/now_playing_screen.dart'),
          isEmpty);
    });

    test('does not apply to a file that is not sealed', () {
      const source = '''
final colors = DesignTokens.of(context).colors;
''';

      expect(_blocking(source), isEmpty);
    });
  });

  group('rule 6b — a sealed host may not render a theme-reading child', () {
    const String sealed = 'lib/features/kalpataru/kalpataru_page.dart';

    test('flags the guest when the fixed-palette argument is missing', () {
      const source = '''
Widget _slide() {
  return YouTubePlaylistSection(
    config: const PlaylistConfig(
      title: 'Experiences',
      playlistId: 'PL5n5',
    ),
  );
}
''';

      final hits = _blocking(
        source,
        path: sealed,
        themeReadingClasses: const {'YouTubePlaylistSection'},
      );

      expect(hits, hasLength(1));
      expect(hits.single.rule, ThemeTokenRule.seal);
      expect(hits.single.description, contains('fixedPalette: true'));
    });

    test('accepts the guest when the call site passes fixedPalette: true',
        () {
      const source = '''
Widget _slide() {
  return YouTubePlaylistSection(
    config: const PlaylistConfig(
      title: 'Experiences',
      playlistId: 'PL5n5',
      fixedPalette: true,
    ),
  );
}
''';

      expect(
          _blocking(
            source,
            path: sealed,
            themeReadingClasses: const {'YouTubePlaylistSection'},
          ),
          isEmpty);
    });

    test('flags a theme-reading child that is not on the guest list at all',
        () {
      const source = '''
Widget _slide() {
  return SomeTokenizedCard(title: 'x');
}
''';

      final hits = _blocking(
        source,
        path: sealed,
        themeReadingClasses: const {'SomeTokenizedCard'},
      );

      expect(hits, hasLength(1));
      expect(hits.single.snippet, 'SomeTokenizedCard');
      expect(hits.single.description, contains('sealedHostGuests'));
    });

    test('does not flag a child that reads no theme value', () {
      const source = '''
Widget _slide() {
  return KalpataruExperiencesWidget();
}
''';

      expect(
          _blocking(
            source,
            path: sealed,
            themeReadingClasses: const {'YouTubePlaylistSection'},
          ),
          isEmpty);
    });
  });

  group('collectThemeReadingClasses', () {
    test('attributes a private State\'s token read to its public widget',
        () {
      const source = '''
class PlaylistConfig {
  const PlaylistConfig({required this.title});
  final String title;
}

class YouTubePlaylistSection extends StatefulWidget {
  const YouTubePlaylistSection({super.key, required this.config});
  final PlaylistConfig config;
  @override
  State<YouTubePlaylistSection> createState() =>
      _YouTubePlaylistSectionState();
}

class _YouTubePlaylistSectionState extends State<YouTubePlaylistSection> {
  @override
  Widget build(BuildContext context) {
    final palette = _SectionPalette.of(context, widget.config);
    return Container(color: palette.cardSurface);
  }
}

class _SectionPalette {
  factory _SectionPalette.of(BuildContext context, PlaylistConfig cfg) {
    final colors = DesignTokens.of(context).colors;
    return _SectionPalette(cardSurface: colors.surface);
  }
  const _SectionPalette({required this.cardSurface});
  final Color cardSurface;
}
''';

      final classes = collectThemeReadingClasses({
        'lib/features/home/widgets/youtube_playlist_section.dart': source,
      });

      expect(classes, contains('YouTubePlaylistSection'));
      expect(classes, isNot(contains('PlaylistConfig')));
    });

    test('does not call a widget theme-reading for a free function beside it',
        () {
      // app_image.dart: dimmedInDark() reads the theme; AppImage paints
      // fixed placeholders. A file-granular answer would flag AppImage on
      // every sealed screen.
      const source = '''
Widget dimmedInDark(BuildContext context, Widget child) {
  final colors = DesignTokens.of(context).colors;
  return ColorFiltered(colorFilter: ColorFilter.mode(
      colors.mediaDimPhoto!, BlendMode.modulate), child: child);
}

class AppImage extends StatelessWidget {
  const AppImage({super.key, required this.path});
  final String path;
  @override
  Widget build(BuildContext context) => Image.asset(path);
}
''';

      final classes = collectThemeReadingClasses({
        'lib/core/widgets/app_image.dart': source,
      });

      expect(classes, isEmpty);
    });

    test('skips the sealed screens themselves', () {
      const source = '''
class KalpataruPage extends StatelessWidget {
  const KalpataruPage({super.key});
  @override
  Widget build(BuildContext context) =>
      Container(color: DesignTokens.of(context).colors.surface);
}
''';

      final classes = collectThemeReadingClasses({
        'lib/features/kalpataru/kalpataru_page.dart': source,
      });

      expect(classes, isEmpty);
    });
  });

  group('line-level suppression', () {
    test('a reason on the immediately preceding line suppresses the hit',
        () {
      const source = '''
// token-exempt: player chrome over video, correct in both themes
color: Colors.black54,
''';

      final all = scanThemeTokens(source, path: _featurePath);

      expect(all, hasLength(1));
      expect(all.single.isSuppressed, isTrue);
      expect(all.single.suppressionReason,
          'player chrome over video, correct in both themes');
      expect(_blocking(source), isEmpty);
    });

    test('a trailing comment on the hit\'s own line suppresses it', () {
      const source = '''
color: Colors.red.shade700, // token-exempt: third-party brand mark
''';

      final all = scanThemeTokens(source, path: _featurePath);

      expect(all.single.isSuppressed, isTrue);
      expect(all.single.suppressionReason, 'third-party brand mark');
    });

    test('an EMPTY reason does not suppress', () {
      const source = '''
// token-exempt:
color: Colors.white,
''';

      final hits = _blocking(source);

      expect(hits, hasLength(1));
      expect(hits.single.isSuppressed, isFalse);
    });

    test('a suppression two lines above does not reach the hit', () {
      const source = '''
// token-exempt: a real reason
const double radius = 12;
color: Colors.white,
''';

      expect(_blocking(source), hasLength(1));
    });

    test('suppresses a rule-4 hit as well as a rule-1 one', () {
      const source = '''
Container(
  decoration: BoxDecoration(color: colors.parchment),
  // token-exempt: typography reuse only — the color is overridden below
  child: Text('x', style: Theme.of(context).textTheme.bodyMedium
      ?.copyWith(color: colors.onParchment)),
);
''';

      expect(_blocking(source), isEmpty);
    });
  });

  group('renderThemeTokenReport', () {
    test('reports "None." for a clean scan', () {
      final report = renderThemeTokenReport(const []);

      expect(report, contains('# Theme token scan'));
      expect(report, contains('| Blocking hits | 0 |'));
    });

    test('lists every hit with file:line, and every suppression with its '
        'reason', () {
      const results = [
        ThemeTokenFileResult(
          path: 'lib/features/learnings/learnings_page.dart',
          hits: [
            ThemeTokenHit(
              line: 42,
              rule: ThemeTokenRule.fixedColor,
              snippet: 'Colors.white',
              description: 'Rule 1: raw color literal.',
            ),
            ThemeTokenHit(
              line: 77,
              rule: ThemeTokenRule.fixedColor,
              snippet: 'Colors.black54',
              description: 'Rule 1: raw color literal.',
              suppressionReason: 'player chrome over video',
            ),
          ],
        ),
      ];

      final report = renderThemeTokenReport(results);

      expect(report, contains('| Blocking hits | 1 |'));
      expect(report, contains('| Suppressed (`// token-exempt:`) | 1 |'));
      expect(report,
          contains('`lib/features/learnings/learnings_page.dart:42`'));
      expect(report,
          contains('`lib/features/learnings/learnings_page.dart:77`'));
      expect(report, contains('player chrome over video'));
    });

    test('renders the allowlist with a reason per file', () {
      final report = renderThemeTokenReport(const []);

      for (final entry in themeTokenAllowlist.entries) {
        expect(report, contains('`${entry.key}`'));
      }
      expect(report, contains('The raw palette'));
    });
  });

  group('stripCommentsPreservingOffsets', () {
    test('keeps the string length and every newline, so lines do not move',
        () {
      const source = '''
final a = 1; // Colors.white
/* AppTheme.cream */
final b = 2;
''';

      final stripped = stripCommentsPreservingOffsets(source);

      expect(stripped.length, source.length);
      expect(stripped.split('\n').length, source.split('\n').length);
      expect(stripped, isNot(contains('Colors.white')));
      expect(stripped, isNot(contains('AppTheme.cream')));
      expect(stripped, contains('final a = 1;'));
    });

    test('does not treat a URL inside a string as a comment', () {
      const source = "const url = 'https://example.com'; final c = 1;";

      final stripped = stripCommentsPreservingOffsets(source);

      expect(stripped, contains('https://example.com'));
      expect(stripped, contains('final c = 1;'));
    });
  });
}
