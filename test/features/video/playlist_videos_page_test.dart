import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/features/video/playlist_videos_page.dart';

String _page(Object data) =>
    '<script>var ytInitialData = ${jsonEncode(data)};</script>';

void main() {
  group('parsePlaylistPageHtml', () {
    test('reads current lockupViewModel layout with duration', () {
      final videos = parsePlaylistPageHtml(_page({
        'items': [
          for (final id in ['a1', 'b2', 'a1'])
            {
              'lockupViewModel': {
                'contentId': id,
                'metadata': {
                  'lockupMetadataViewModel': {
                    'title': {'content': 'Title $id'}
                  }
                },
                'contentImage': {
                  'x': [
                    {
                      'thumbnailBadgeViewModel': {'text': '1:25'}
                    }
                  ]
                },
              }
            }
        ]
      }));
      expect(videos.map((v) => v.videoId), ['a1', 'b2']);
      expect(videos.first.title, 'Title a1');
      expect(videos.first.duration, '1:25');
    });

    test('reads legacy playlistVideoRenderer layout', () {
      final videos = parsePlaylistPageHtml(_page({
        'items': [
          {
            'playlistVideoRenderer': {
              'videoId': 'z9',
              'title': {
                'runs': [
                  {'text': 'Legacy'}
                ]
              },
              'lengthText': {'simpleText': '10:31'},
            }
          }
        ]
      }));
      expect(videos.single.videoId, 'z9');
      expect(videos.single.duration, '10:31');
    });

    test('returns empty for unrelated html', () {
      expect(parsePlaylistPageHtml('<html></html>'), isEmpty);
    });
  });
}
