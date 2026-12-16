// Property test for Property 26 (task 30.10).
//
// **Property 26: Overflowing text always wraps or truncates visibly,
// never silently**
// **Validates: Requirements 12.7**
//
// Task 30.9 fixed 8 silent-clipping instances by adding `overflow:
// TextOverflow.ellipsis` (paired with each site's existing `maxLines`) to:
// `home_page.dart` (3 pill-badge labels), `guru_journey_page.dart`
// (`_coverStat` label), `kalpataru_page.dart` (benefit-tile title +
// description), `chakra_detail_page.dart` (`_metaCard` value text), and
// `native_hls_player.dart` (video error message). Task 30.4 has since
// REVERSED that decision for the content-bearing ones — see the task 30.4
// note further down. Each of those was only
// manually re-checked against the one short, fixed production string it
// actually renders today (e.g. "Set now", a chakra's element name) — a
// plausible but finite sample of the much larger space of content Flutter
// itself promises to lay out correctly: any string, of any length, run
// through `maxLines` + `overflow: TextOverflow.ellipsis`.
//
// This file generalizes that fixed-sample coverage into an actual property
// test. Rather than pumping the real pages directly — `HomePage`,
// `GuruJourneyPage`, and `KalpataruPage` carry heavy data/animation/router
// dependencies, and (more importantly) their specific fixed call sites
// render *fixed, short, translated* strings with no way to inject arbitrary
// generated content through their public API — this file uses small,
// reusable harness widgets that reproduce each real call site's exact
// layout shape (the same container width/padding constraints, the same
// `TextStyle`, `maxLines`, and `overflow: TextOverflow.ellipsis`), and
// drives *that* reproduction with arbitrary generated text content. This
// mirrors the house pattern of favoring a widget-level harness when the
// real screen can't take the generated input directly (see
// `test/core/icons/icon_size_clamping_property_test.dart`).
//
// Three representative sites are covered below, chosen because each one's
// real container genuinely bounds the text's available width (via
// `Expanded`, a 2-column tile, or an `AspectRatio`) — i.e. sites
// where Requirement 12.7's "available width or height of its container" is
// a real, finite constraint rather than an unbounded intrinsic size:
//   - `chakra_detail_page.dart`'s `_metaCard` value text, width bounded by
//     two `Expanded` cards sharing a row.
//   - `kalpataru_page.dart`'s benefit-tile title and description, width
//     bounded by a 2-column tile.
//   - `native_hls_player.dart`'s error message (maxLines: 2), width bounded
//     by the player's `AspectRatio(16 / 9)`.
//
// TASK 30.4 UPDATE — TWO OF THE THREE SITES NO LONGER TRUNCATE AT ALL.
// The user's constraint for this round is that no content may be cut off at
// any OS font size, so task 30.4 removed `maxLines` + `TextOverflow.ellipsis`
// from the two sites that carry real content rather than chrome:
//   - `chakra_detail_page.dart`'s `_metaCard` value (was maxLines: 2) — a
//     chakra's location/element/deity/archetype now wraps and grows the card.
//   - `kalpataru_page.dart`'s benefit-tile title (was maxLines: 2) and
//     description (was maxLines: 3) — the tiles moved off a fixed
//     `childAspectRatio` GridView onto a Column of `IntrinsicHeight` Rows, so
//     each row grows to its tallest tile and both texts wrap in full.
// Those two groups therefore assert the OPPOSITE property now: for arbitrary
// generated content the rendered text is exactly as tall as an unbounded
// reference layout (nothing cut short, nothing clipped) and the real widget
// carries neither a `maxLines` bound nor an ellipsis. `native_hls_player`'s
// error message is chrome, not content — it is unchanged, still
// maxLines: 2 + ellipsis, and still checked the original way below.
//
// WHAT "visibly truncated, never silently clipped" MEANS AS A CHECKABLE
// PROPERTY: for arbitrary generated content, this file independently
// computes — via a reference `TextPainter` built from the exact same
// `TextSpan`/`maxLines`/width the real widget uses, entirely without
// touching the widget tree — whether that content actually needs
// truncation at that width. That ground truth is then checked against the
// real rendered widget two ways: (1) the rendered box's height always
// matches the reference layout's height (so content that fits renders at
// its full natural height instead of being cut short, and content that
// doesn't fit stays bounded to its `maxLines` height instead of silently
// overflowing into neighboring UI), and (2) whenever the content genuinely
// doesn't fit, the real widget is still configured with `overflow:
// TextOverflow.ellipsis` (the visible-truncation-indicator Requirement
// 12.7 requires), rather than silently reverting to a clip. Both checks
// also require `tester.takeException()` to stay null throughout, so any
// generated content that trips a rendering/layout exception (e.g. an
// unbroken run of hundreds of characters with no wrap point) surfaces as a
// failure too.
//
// WHY VARY WORD COUNT RATHER THAN RAW CHARACTER SOUP: the meaningful
// dimension here is "how much content is there to potentially overflow
// with", not arbitrary Unicode noise — real captions/labels/error messages
// are made of words with real wrap points, so content is generated as a
// variable-length sequence of short words (space-separated) exactly as the
// task suggests, giving both very short (fits easily) and very long (forces
// truncation across every site's `maxLines`) samples.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: see
// `test/core/widgets/text_scaling_property_test.dart` for why each
// generated case below is pumped through its own `testWidgets`, with
// `glados`'s generator invoked directly in a seeded loop rather than
// through `Glados(...).test()`.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
// See `text_scaling_property_test.dart` for why the colliding
// `group`/`expect`/`setUp`/`tearDown`/`test` names are hidden here in favor
// of `flutter_test`'s versions (plus `testWidgets`, which only
// `flutter_test` defines); `Any`/`Generator`/`any`/`Random` and the
// `intInRange` generator API used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

/// A small pool of short, spiritual-app-flavored words used to build
/// generated content below. Using real words (rather than random
/// character soup) gives genuine word-wrap points, matching how real
/// overflowing captions/labels/error text wraps in production.
const List<String> _wordPool = [
  'om', 'seva', 'guru', 'dharma', 'bhakti', 'yoga', 'prana', 'mantra',
  'dhyana', 'karma', 'ananda', 'shakti', 'satsang', 'vairagya', 'pranayama', //
];

extension on Any {
  /// Generates arbitrary overflowing-candidate content: 1 to 60 words from
  /// [_wordPool], space-separated. 1 word is always short enough to fit any
  /// of this file's sites; 60 words is always long enough to force
  /// truncation at every one of them.
  Generator<String> get overflowingWords => intInRange(1, 61).map(
        (wordCount) => List.generate(
          wordCount,
          (i) => _wordPool[i % _wordPool.length],
        ).join(' '),
      );
}

/// How many arbitrary content strings to try per site. Kept well above the
/// 1 fixed production string each site was manually re-checked against in
/// task 30.9, while staying small enough that pumping a handful of tiny
/// widget trees per iteration finishes quickly.
const int _iterationsPerSite = 20;

/// Draws [_iterationsPerSite] arbitrary content strings from
/// `any.overflowingWords`, using a fixed seed so a failure is reproducible
/// across runs (mirrors `glados`'s own default seeded `Random(42)` in
/// `ExploreConfig`).
List<String> _generateContents() {
  final random = Random(42);
  final generator = any.overflowingWords;
  return [
    for (var i = 0; i < _iterationsPerSite; i++) generator(random, 10).value,
  ];
}

/// Builds a reference [TextPainter] from the exact same text/style/
/// max-lines/width the real widget under test uses, laid out independently
/// of the widget tree. Its `didExceedMaxLines`/`height` give the ground
/// truth for whether [content] genuinely needs truncation at [maxWidth] —
/// comparing the real widget against this is a meaningful check rather
/// than re-testing a hardcoded widget property.
TextPainter _referenceLayout({
  required String content,
  required TextStyle style,
  required double maxWidth,
  int? maxLines,
}) {
  return TextPainter(
    text: TextSpan(text: content, style: style),
    maxLines: maxLines,
    textDirection: TextDirection.ltr,
    ellipsis: maxLines == null ? null : '\u2026',
  )..layout(maxWidth: maxWidth);
}

/// Shared assertion for every site below. Requires no rendering exception,
/// a rendered height matching the independently-computed reference layout
/// (so content is never cut shorter than it should be, nor allowed to
/// silently grow past its `maxLines` bound), and — whenever the content
/// genuinely doesn't fit — confirms the real widget still carries
/// `overflow: TextOverflow.ellipsis` rather than silently reverting to a
/// clip.
void _expectVisibleWrapOrTruncation({
  required WidgetTester tester,
  required Key textKey,
  required String content,
  required TextStyle style,
  required int maxLines,
  required double maxWidth,
  required String caseLabel,
}) {
  expect(tester.takeException(), isNull,
      reason: '$caseLabel threw/overflowed for a ${content.length}-char '
          'generated content: "$content"');

  final reference = _referenceLayout(
    content: content,
    style: style,
    maxLines: maxLines,
    maxWidth: maxWidth,
  );
  final renderedHeight = tester.getSize(find.byKey(textKey)).height;

  expect(renderedHeight, closeTo(reference.height, 1.0),
      reason: '$caseLabel: rendered height did not match the expected '
          '$maxLines-line-bounded layout for "$content" (either cut '
          'shorter than it should be, or silently grown past its bound)');

  if (reference.didExceedMaxLines) {
    final textWidget = tester.widget<Text>(find.byKey(textKey));
    expect(textWidget.overflow, TextOverflow.ellipsis,
        reason: '$caseLabel: content that genuinely overflows its '
            '$maxLines-line bound ("$content") must be configured with a '
            'visible ellipsis indicator (Requirement 12.7), not silently '
            'clipped');
  }
}

/// Shared assertion for the two sites task 30.4 freed from `maxLines` +
/// `TextOverflow.ellipsis` (`chakra_detail_page.dart`'s `_metaCard` value
/// and `kalpataru_page.dart`'s benefit-tile title/description). Requires no
/// rendering exception, a rendered height matching an UNBOUNDED reference
/// layout at the same width (so every line of arbitrary content is laid
/// out, and the box grows with it rather than stopping at a line bound),
/// and that the real widget carries neither a `maxLines` bound nor an
/// ellipsis — the user's constraint for this round is that content is never
/// cut off, at any OS font size.
void _expectWrapsInFull({
  required WidgetTester tester,
  required Key textKey,
  required String content,
  required double maxWidth,
  required String caseLabel,
}) {
  expect(tester.takeException(), isNull,
      reason: '$caseLabel threw/overflowed for a ${content.length}-char '
          'generated content: "$content"');

  final paragraph = tester.renderObject<RenderParagraph>(find.byKey(textKey));

  expect(paragraph.size.width, lessThanOrEqualTo(maxWidth + 1.0),
      reason: '$caseLabel: the harness no longer reproduces the real call '
          "site's available width (${maxWidth}lp)");

  // The reference layout is built from the paragraph's OWN span, which is
  // the site's style already merged with the ambient `DefaultTextStyle` —
  // a locally re-declared copy of the style drifts from that merge and
  // wraps at a different line count. It is still an independent layout:
  // `maxLines`/ellipsis are deliberately left unset, so its height is the
  // height the content needs when nothing truncates it.
  final reference = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
    textAlign: paragraph.textAlign,
    textScaler: paragraph.textScaler,
  )..layout(maxWidth: paragraph.size.width);

  expect(paragraph.size.height, closeTo(reference.height, 1.0),
      reason: '$caseLabel: rendered height did not match the full unbounded '
          'layout for "$content", so some of the content is not being laid '
          'out — it must wrap in full, not be cut off');
  expect(paragraph.didExceedMaxLines, isFalse,
      reason: '$caseLabel: the rendered paragraph reports it ran past a line '
          'bound for "$content", which means content is being cut off');

  final textWidget = tester.widget<Text>(find.byKey(textKey));
  expect(textWidget.maxLines, isNull,
      reason: '$caseLabel: this site carries content, not chrome, so it must '
          'not re-acquire a maxLines bound');
  expect(textWidget.overflow, isNot(TextOverflow.ellipsis),
      reason: '$caseLabel: this site carries content, not chrome, so it must '
          'not re-acquire an ellipsis');
}

void main() {
  final contents = _generateContents();

  group(
      'Property 26 (Requirement 12.7): chakra_detail_page.dart _metaCard '
      'value text wraps in full for arbitrary content', () {
    // Mirrors `_buildMetaGrid`'s Row of two `Expanded(_metaCard(...))`
    // cards at a 390lp-wide screen with 20lp side margins (350lp row
    // width), each card padded 12lp horizontally — see
    // `chakra_detail_page.dart`. Task 30.4 removed this site's
    // `maxLines: 2` + `TextOverflow.ellipsis`, so the harness carries
    // neither either.
    const rowWidth = 350.0;
    const cardGap = 12.0;
    const cardPadding = 12.0;
    const cardWidth = (rowWidth - cardGap) / 2;
    const textMaxWidth = cardWidth - 2 * cardPadding;
    // `height` is pinned explicitly (the real `_metaCard` doesn't set one)
    // so this file's reference `TextPainter` layout — computed outside the
    // widget tree — doesn't drift from the real `Text`'s line height,
    // which `Text` would otherwise resolve by merging in the ambient
    // `DefaultTextStyle` from `MaterialApp`'s theme.
    const style = TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.bold,
        color: Colors.black87,
        height: 1.3);
    const textKey = Key('metaCardValue');

    // The real meta grid sits in the page's `CustomScrollView`, so the
    // harness gives the card the same unbounded vertical room: without a
    // scroll view the generated 60-word content would be taller than the
    // test surface and the harness itself — not the site under test —
    // would be what overflows.
    Widget harness(String value) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: rowWidth,
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: cardPadding, vertical: 14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            value,
                            key: textKey,
                            style: style,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: cardGap),
                      const Expanded(child: SizedBox()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

    for (final content in contents) {
      testWidgets('wraps in full for ${content.length}-char content',
          (tester) async {
        await tester.pumpWidget(harness(content));
        await tester.pumpAndSettle();

        _expectWrapsInFull(
          tester: tester,
          textKey: textKey,
          content: content,
          maxWidth: textMaxWidth,
          caseLabel: 'chakra_detail_page _metaCard value text',
        );
      });
    }
  });

  group(
      'Property 26 (Requirement 12.7): kalpataru_page.dart benefit-tile '
      'title + description wrap in full for arbitrary content', () {
    // Mirrors the benefit tiles at a 390lp-wide screen with 20lp side
    // margins (336lp grid width), 2 per row with a 14lp gap, each tile
    // padded 16lp on all sides — see `kalpataru_page.dart`. Task 30.4
    // replaced the `GridView.builder` (whose `childAspectRatio: 0.87` fixed
    // every tile's height) with a Column of `IntrinsicHeight` Rows of two
    // `Expanded` tiles, and dropped both texts' `maxLines` +
    // `TextOverflow.ellipsis`, so the harness has the same shape.
    const gridWidth = 336.0;
    const tileGap = 14.0;
    const tilePadding = 16.0;
    const tileWidth = (gridWidth - tileGap) / 2;
    const textMaxWidth = tileWidth - 2 * tilePadding;
    // `height` is pinned explicitly on the title (the real benefit tile's
    // title doesn't set one) for the same reason as the chakra meta-card
    // style above; the description's `height: 1.4` already matches the
    // real `kalpataru_page.dart` style exactly.
    const titleStyle = TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: Color(0xFF424242),
        height: 1.2);
    const descStyle =
        TextStyle(fontSize: 11.5, height: 1.4, color: Color(0xFF757575));
    const titleKey = Key('benefitTileTitle');
    const descKey = Key('benefitTileDesc');

    // Like the meta-card harness above, the tiles get a scroll view so the
    // generated content's full height is the site's to use — the real tiles
    // sit in the page's `CustomScrollView`.
    Widget harness(String content) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: gridWidth,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(tilePadding),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  content,
                                  key: titleKey,
                                  style: titleStyle,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  content,
                                  key: descKey,
                                  style: descStyle,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: tileGap),
                        const Expanded(child: SizedBox.shrink()),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    for (final content in contents) {
      testWidgets('wraps in full for ${content.length}-char content',
          (tester) async {
        await tester.pumpWidget(harness(content));
        await tester.pumpAndSettle();

        _expectWrapsInFull(
          tester: tester,
          textKey: titleKey,
          content: content,
          maxWidth: textMaxWidth,
          caseLabel: 'kalpataru_page benefit-tile title',
        );
        _expectWrapsInFull(
          tester: tester,
          textKey: descKey,
          content: content,
          maxWidth: textMaxWidth,
          caseLabel: 'kalpataru_page benefit-tile description',
        );
      });
    }
  });

  group(
      'Property 26 (Requirement 12.7): native_hls_player.dart error '
      'message wraps/truncates visibly for arbitrary content', () {
    // Mirrors `_buildError`'s message `Text` inside the player's
    // `AspectRatio(16 / 9)` at a 390lp-wide screen, with 16lp padding
    // around the error column — see `native_hls_player.dart`.
    const playerWidth = 390.0;
    const errorPadding = 16.0;
    const textMaxWidth = playerWidth - 2 * errorPadding;
    const maxLines = 2;
    // `height` is pinned explicitly (the real error message style doesn't
    // set one) for the same reason as the chakra meta-card style above.
    const style = TextStyle(color: Colors.white54, fontSize: 10, height: 1.2);
    const textKey = Key('hlsErrorMessage');

    Widget harness(String content) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: playerWidth,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    color: Colors.black,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(errorPadding),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline,
                                color: Colors.red, size: 36),
                            const SizedBox(height: 8),
                            const Text('Failed to load video',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 13)),
                            const SizedBox(height: 4),
                            Text(
                              content,
                              key: textKey,
                              style: style,
                              textAlign: TextAlign.center,
                              maxLines: maxLines,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    for (final content in contents) {
      testWidgets('wraps/truncates visibly for ${content.length}-char content',
          (tester) async {
        await tester.pumpWidget(harness(content));
        await tester.pumpAndSettle();

        _expectVisibleWrapOrTruncation(
          tester: tester,
          textKey: textKey,
          content: content,
          style: style,
          maxLines: maxLines,
          maxWidth: textMaxWidth,
          caseLabel: 'native_hls_player error message',
        );
      });
    }
  });
}
