// Widget tests for `YouTubePlaylistSection`'s two palettes (dark-theme
// overhaul, `.agents/tasks/dark-theme-overhaul/design.md` >
// "`PlaylistConfig.fixedPalette` — the sealed host, tokenized guest
// problem"). No test existed for this widget before.
//
// The widget has three construction sites: the two home sections, which
// must track the theme, and `kalpataru_page.dart`'s slide 7, which sits
// inside a SEALED immersive screen — a fixed white card on a fixed
// `#1A1208` backdrop — and must therefore NOT track it. One file, two
// palettes, selected by the caller rather than by the ambient theme.
//
// `fetchPlaylistVideos` tries YouTube's RSS feed first. Under
// `TestWidgetsFlutterBinding` every HTTP request resolves to a 400, so the
// fetch falls through to the bundled static list for a known playlist id
// on the next frame — which is what puts real video cards on screen here
// without any network.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/theme/app_theme.dart';
import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/home/widgets/youtube_playlist_section.dart';

import '../../../core/theme/rendered_contrast.dart';

void main() {
  // One of the three ids the bundled fallback data covers.
  const String knownPlaylistId = 'PL5n5gvsTFZLyL154q7-4Bp51EnACr2Kcr';

  PlaylistConfig config({required bool fixedPalette}) => PlaylistConfig(
        title: 'Energy and Aura',
        subtitle: 'Pictures of Pujya Gurudev',
        playlistId: knownPlaylistId,
        accentColor: const Color(0xFFE65100),
        bgColor: const Color(0xFFFFF3EE),
        fixedPalette: fixedPalette,
      );

  Widget buildApp({required bool dark, required bool fixedPalette}) {
    final ThemeManager manager = ThemeManager();
    return MaterialApp(
      theme: manager.light,
      darkTheme: manager.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: YouTubePlaylistSection(
            config: config(fixedPalette: fixedPalette),
          ),
        ),
      ),
    );
  }

  Future<void> pumpSection(
    WidgetTester tester, {
    required bool dark,
    required bool fixedPalette,
  }) async {
    await tester.pumpWidget(buildApp(dark: dark, fixedPalette: fixedPalette));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The decoration colors of every `Container`/`DecoratedBox` on screen,
  /// which is the cheapest faithful "did any pixel move" signal available
  /// to a widget test.
  Set<int> paintedColors(WidgetTester tester) {
    final Set<int> colors = <int>{};
    for (final Widget widget in tester.allWidgets) {
      Decoration? decoration;
      if (widget is Container) {
        decoration = widget.decoration;
        if (widget.color != null) colors.add(widget.color!.toARGB32());
      } else if (widget is DecoratedBox) {
        decoration = widget.decoration;
      }
      if (decoration is BoxDecoration) {
        if (decoration.color != null) colors.add(decoration.color!.toARGB32());
        final Gradient? gradient = decoration.gradient;
        if (gradient != null) {
          colors.addAll(gradient.colors.map((Color c) => c.toARGB32()));
        }
        final BoxBorder? border = decoration.border;
        if (border is Border) colors.add(border.top.color.toARGB32());
      }
    }
    return colors;
  }

  Finder findText(String text) => find.text(text);

  group('fixedPalette: false — the two home sections read role tokens', () {
    for (final bool dark in <bool>[false, true]) {
      final String theme = dark ? 'dark' : 'light';
      final AppColorTokens tokens =
          dark ? AppColorTokens.dark : AppColorTokens.light;

      testWidgets('the section header binds to the page canvas in $theme',
          (tester) async {
        await pumpSection(tester, dark: dark, fixedPalette: false);

        final Color title = renderedTextColor(tester, findText('Energy and Aura'));
        final Color subtitle =
            renderedTextColor(tester, findText('Pictures of Pujya Gurudev'));
        expect(title, tokens.onBackground);
        expect(subtitle, tokens.onSurfaceMuted);
        expect(contrastRatio(title, tokens.background),
            greaterThanOrEqualTo(4.5));
        expect(contrastRatio(subtitle, tokens.background),
            greaterThanOrEqualTo(4.5));
      });

      testWidgets('the "View All" chip label is accent-as-text in $theme',
          (tester) async {
        await pumpSection(tester, dark: dark, fixedPalette: false);
        final Finder chipLabel = findText('yt_view_all');
        final Color label = renderedTextColor(tester, chipLabel);
        expect(label, tokens.accentText);
        // The chip sits in the section header on the PAGE CANVAS, so the
        // tint it carries is measured over `background` — which is why its
        // alpha is 0.08 rather than the 0.10 cap (0.10 over the canvas
        // measures 4.446).
        // The chip's fill is translucent, so it is composited over the
        // canvas it floats on before being measured.
        final Color tint = Color.alphaBlend(
            requireFlatBackground(tester, chipLabel), tokens.background);
        expect(contrastRatio(label, tint), greaterThanOrEqualTo(4.5),
            reason: 'the chip label measured '
                '${contrastRatio(label, tint).toStringAsFixed(3)}:1 on its '
                'own tint');
      });

      testWidgets('the video card and its title bind to the card surface in '
          '$theme', (tester) async {
        await pumpSection(tester, dark: dark, fixedPalette: false);
        final Finder cardTitle = findText(
            'First time in human history..AURA captured in a Video');
        expect(cardTitle, findsOneWidget);
        final Color fg = renderedTextColor(tester, cardTitle);
        final Color bg = requireFlatBackground(tester, cardTitle);
        expect(fg, tokens.onSurface);
        expect(bg, tokens.surface);
        expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
      });

      testWidgets('the play disc over a thumbnail is the FIXED media pair in '
          '$theme', (tester) async {
        await pumpSection(tester, dark: dark, fixedPalette: false);
        final Set<int> painted = paintedColors(tester);
        expect(painted, contains(tokens.mediaControlPlate.toARGB32()),
            reason: 'a control plate sitting on a photo cannot flip, so it '
                'must not resolve to a theme surface');
        final Icon glyph = tester.widget<Icon>(find
            .byWidgetPredicate(
                (Widget w) => w is Icon && w.icon == Icons.play_arrow_rounded)
            .first);
        expect(glyph.color, tokens.onMediaControl);
      });

      testWidgets('the placeholder gradient is rotated from the themed base '
          'in $theme', (tester) async {
        await pumpSection(tester, dark: dark, fixedPalette: false);
        final HSLColor base = HSLColor.fromColor(tokens.thumbnailPlaceholderBase);
        final Iterable<Gradient> gradients = tester
            .widgetList<Container>(find.byType(Container))
            .map((Container c) => c.decoration)
            .whereType<BoxDecoration>()
            .map((BoxDecoration d) => d.gradient)
            .whereType<Gradient>();
        final bool rotatedFromBase = gradients.any((Gradient g) =>
            g.colors.any((Color c) =>
                (HSLColor.fromColor(c).lightness - base.lightness).abs() <
                0.11));
        expect(rotatedFromBase, isTrue,
            reason: 'rotating a LIGHT terracotta in dark mode is what '
                'produced the bright blocks behind the thumbnails');
      });

      testWidgets('no brightness branch decides anything in $theme',
          (tester) async {
        await pumpSection(tester, dark: dark, fixedPalette: false);
        // The section's own hue is never consulted on this path.
        expect(paintedColors(tester),
            isNot(contains(const Color(0xFFE65100).toARGB32())));
      });
    }
  });

  group('fixedPalette: true — the sealed Kalpataru host', () {
    testWidgets('renders identically under themeManager.light and '
        'themeManager.dark', (tester) async {
      await pumpSection(tester, dark: false, fixedPalette: true);
      final Set<int> light = paintedColors(tester);
      final Color lightTitle =
          renderedTextColor(tester, findText('Energy and Aura'));

      await pumpSection(tester, dark: true, fixedPalette: true);
      final Set<int> dark = paintedColors(tester);
      final Color darkTitle =
          renderedTextColor(tester, findText('Energy and Aura'));

      expect(dark, light,
          reason: 'slide 7 sits on a sealed screen: every painted color has '
              'to be the same in both themes');
      expect(darkTitle, lightTitle);
      expect(lightTitle, AppTheme.textPrimary);
    });

    testWidgets('paints the section hue and a fixed white card', (tester) async {
      await pumpSection(tester, dark: true, fixedPalette: true);
      final Set<int> painted = paintedColors(tester);
      expect(painted, contains(const Color(0xFFE65100).toARGB32()));
      expect(painted, contains(const Color(0xFFFFFFFF).toARGB32()));
      expect(painted, isNot(contains(AppColorTokens.dark.surface.toARGB32())));
    });
  });
}
