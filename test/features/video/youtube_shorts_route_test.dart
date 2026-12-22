import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart'
    show PlayerState;
import 'package:spiritual_app/features/home/widgets/youtube_playlist_section.dart';
import 'package:spiritual_app/features/video/youtube_shorts_player.dart';

PlaylistVideo _v(String id) =>
    PlaylistVideo(videoId: id, title: 't$id', thumbnailUrl: 'u$id');

/// Same structure as the player: top bar, video area, bottom bar. The real
/// player needs a WebView, so a placeholder box stands in for the video.
Widget _layout({
  int index = 0,
  int total = 3,
  VoidCallback? onBack,
  VoidCallback? onPrevious,
  VoidCallback? onNext,
  VoidCallback? onTogglePlay,
  EdgeInsets padding = EdgeInsets.zero,
  PlayerState state = PlayerState.playing,
}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          padding: padding,
          viewPadding: padding,
        ),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Column(
            children: [
              ShortsTopBar(
                index: index,
                total: total,
                title: 'Title',
                onBack: onBack ?? () {},
              ),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: Container(
                        key: const Key('video_area'), color: Colors.red),
                  ),
                ),
              ),
              ShortsBottomBar(
                index: index,
                total: total,
                playerState: state,
                onPrevious: onPrevious ?? () {},
                onNext: onNext ?? () {},
                onTogglePlay: onTogglePlay ?? () {},
              ),
            ],
          ),
        ),
      ),
    );

void main() {
  test('shorts playlists route to the shorts player', () {
    expect(youtubeVideoRoute(isShorts: true), '/youtube-shorts');
    expect(youtubeVideoRoute(isShorts: false), '/youtube-player');
  });

  test('PlaylistConfig is not shorts by default', () {
    const cfg = PlaylistConfig(
      title: 't',
      subtitle: 's',
      playlistId: 'PL1',
      accentColor: Color(0xFF000000),
      bgColor: Color(0xFFFFFFFF),
    );
    expect(cfg.isShorts, isFalse);
  });

  group('youtubeVideoExtra', () {
    final videos = [_v('a'), _v('b'), _v('c')];

    test('shorts carry the playlist and the tapped index', () {
      final extra =
          youtubeVideoExtra(isShorts: true, videos: videos, video: videos[2]);
      expect(extra['videoId'], 'c');
      expect(extra['index'], 2);
      expect(extra['videos'], videos);
    });

    test('regular playlists keep the original single-video extra', () {
      final extra =
          youtubeVideoExtra(isShorts: false, videos: videos, video: videos[1]);
      expect(extra, {'videoId': 'b', 'title': 'tb'});
    });
  });

  group('shorts player chrome', () {
    const screen = Rect.fromLTWH(0, 0, 390, 844);

    for (final top in [0.0, 47.0]) {
      testWidgets('back button visible, tappable, outside video (top=$top)',
          (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(_layout(padding: EdgeInsets.only(top: top)));
        final back = find.byKey(const Key('shorts_back'));
        expect(back, findsOneWidget);
        final backRect = t.getRect(back);
        final videoRect = t.getRect(find.byKey(const Key('video_area')));
        expect(screen.contains(backRect.topLeft), isTrue);
        expect(screen.contains(backRect.bottomRight), isTrue);
        expect(backRect.top, greaterThanOrEqualTo(top));
        expect(backRect.height, greaterThanOrEqualTo(48));
        expect(backRect.overlaps(videoRect), isFalse);
        for (final k in [
          'shorts_previous',
          'shorts_play_pause',
          'shorts_next'
        ]) {
          final r = t.getRect(find.byKey(Key(k)));
          expect(r.overlaps(videoRect), isFalse, reason: k);
          expect(r.bottom, lessThanOrEqualTo(screen.bottom), reason: k);
          expect(r.width, greaterThanOrEqualTo(48), reason: k);
        }
        // Hit-testable: the centre of the button hits the button itself.
        final hits = t.hitTestOnBinding(backRect.center);
        expect(
            hits.path.any((e) =>
                e.target is RenderObject &&
                find
                    .byKey(const Key('shorts_back'))
                    .evaluate()
                    .any((el) => el.renderObject == e.target)),
            isTrue);
      });
    }

    testWidgets('back button pops the route', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
              builder: (c) => Scaffold(
                body: ShortsTopBar(
                  index: 0,
                  total: 2,
                  title: '',
                  onBack: () => Navigator.of(c).maybePop(),
                ),
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('shorts_back')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('shorts_back')), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('first short: counter shown, previous disabled', (t) async {
      var next = 0;
      await t.pumpWidget(_layout(onNext: () => next++));
      expect(find.text('1 / 3'), findsOneWidget);
      expect(
          t
              .widget<IconButton>(find.byKey(const Key('shorts_previous')))
              .onPressed,
          isNull);
      await t.tap(find.byKey(const Key('shorts_next')));
      expect(next, 1);
    });

    testWidgets('last short: next disabled, previous works', (t) async {
      var prev = 0;
      await t.pumpWidget(_layout(index: 2, onPrevious: () => prev++));
      expect(find.text('3 / 3'), findsOneWidget);
      expect(
          t.widget<IconButton>(find.byKey(const Key('shorts_next'))).onPressed,
          isNull);
      await t.tap(find.byKey(const Key('shorts_previous')));
      expect(prev, 1);
    });

    testWidgets('play / pause button toggles and shows state icon', (t) async {
      var toggled = 0;
      await t.pumpWidget(_layout(onTogglePlay: () => toggled++));
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      await t.tap(find.byKey(const Key('shorts_play_pause')));
      expect(toggled, 1);
      await t.pumpWidget(_layout(state: PlayerState.paused));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });

    testWidgets('single video hides counter and prev/next', (t) async {
      await t.pumpWidget(_layout(total: 1));
      expect(find.byKey(const Key('shorts_counter')), findsNothing);
      expect(find.byKey(const Key('shorts_previous')), findsNothing);
      expect(find.byKey(const Key('shorts_next')), findsNothing);
      expect(find.byKey(const Key('shorts_back')), findsOneWidget);
      expect(find.byKey(const Key('shorts_play_pause')), findsOneWidget);
    });
  });
}
