import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/features/learnings/widgets/native_hls_player.dart';

void main() {
  testWidgets('error state does not overflow at 2.0x text scale',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 320,
                child: NativeHLSPlayer(
                  hlsUrl: 'https://invalid.example/video.m3u8',
                  onProgress: (_, __, ___) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.text('failed_to_load_video'), findsOneWidget);
    expect(find.text('retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
