// Asserts the native (pre-Flutter / behind-Flutter) theme configuration, which
// has no Dart representation: the Android window background and auto-dark
// opt-out on NormalTheme, the window_background color resources, the two
// artifacts flutter_native_splash generates from `color_dark`, and the absence
// of an iOS UIUserInterfaceStyle pin (which would freeze platformBrightness and
// break the in-app System option).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _resDir = 'android/app/src/main/res';

/// Extracts the `<style name="NormalTheme">…</style>` substring, so an
/// assertion about NormalTheme cannot be satisfied by LaunchTheme's copy of the
/// same item.
String normalThemeBlock(String styles) {
  const String open = '<style name="NormalTheme"';
  final int start = styles.indexOf(open);
  expect(start, isNot(-1), reason: 'no NormalTheme block');
  final int end = styles.indexOf('</style>', start);
  expect(end, isNot(-1), reason: 'unterminated NormalTheme block');
  return styles.substring(start, end);
}

/// The value of `<color name="$name">` in `$_resDir/$path`.
String colorValue(String path, String name) {
  final String xml = File('$_resDir/$path').readAsStringSync();
  final RegExpMatch? match =
      RegExp('<color name="$name">([^<]+)</color>').firstMatch(xml);
  expect(match, isNotNull, reason: 'no color "$name" in $path');
  return match!.group(1)!;
}

/// Decodes the single pixel of a 1x1 colortype-2 (RGB) PNG as 0xAARRGGBB.
/// On a one-pixel row every PNG filter predicts 0, so the inflated scanline is
/// the filter byte followed by the literal R, G, B.
int decodeSinglePixel(String path) {
  final List<int> bytes = File(path).readAsBytesSync();
  int beUint32(int at) =>
      (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) |
      bytes[at + 3];
  int offset = 8; // PNG signature
  while (offset < bytes.length) {
    final int length = beUint32(offset);
    final String type =
        String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
    if (type == 'IHDR') {
      expect(beUint32(offset + 8), 1, reason: '$path is not 1 pixel wide');
      expect(beUint32(offset + 12), 1, reason: '$path is not 1 pixel tall');
      expect(bytes[offset + 16], 8,
          reason: '$path is not 8 bits per channel');
      expect(bytes[offset + 17], 2,
          reason: '$path is not colortype 2 (RGB)');
    } else if (type == 'IDAT') {
      final List<int> scanline = ZLibDecoder()
          .convert(bytes.sublist(offset + 8, offset + 8 + length));
      expect(scanline, hasLength(4));
      return 0xFF000000 |
          (scanline[1] << 16) |
          (scanline[2] << 8) |
          scanline[3];
    }
    offset += 12 + length; // length + type + data + crc
  }
  fail('no IDAT chunk in $path');
}

void main() {
  group('Android NormalTheme', () {
    for (final String dir in <String>[
      'values',
      'values-night',
      'values-v31',
      'values-night-v31',
    ]) {
      test('$dir/styles.xml paints window_background and opts out of auto-dark',
          () {
        final String block = normalThemeBlock(
          File('$_resDir/$dir/styles.xml').readAsStringSync(),
        );
        expect(
          block,
          contains(
            '<item name="android:colorBackground">@color/window_background</item>',
          ),
        );
        expect(
          block,
          contains('<item name="android:forceDarkAllowed">false</item>'),
        );
      });
    }
  });

  group('window_background color resource', () {
    test('light is the light background token', () {
      expect(colorValue('values/colors.xml', 'window_background'), '#FEFAF4');
    });

    test('night is the dark background token', () {
      expect(
        colorValue('values-night/colors.xml', 'window_background'),
        '#151210',
      );
    });
  });

  group('generated splash artifacts follow color_dark', () {
    test('flutter_native_splash.yaml declares the dark background token', () {
      expect(
        File('flutter_native_splash.yaml').readAsStringSync(),
        contains('color_dark: "#151210"'),
      );
    });

    test('drawable-night/background.png is a single #151210 pixel', () {
      expect(
        decodeSinglePixel('$_resDir/drawable-night/background.png'),
        0xFF151210,
      );
    });

    test('values-night-v31 windowSplashScreenBackground is #151210', () {
      expect(
        File('$_resDir/values-night-v31/styles.xml').readAsStringSync(),
        contains(
          '<item name="android:windowSplashScreenBackground">#151210</item>',
        ),
      );
    });
  });

  test('iOS does not pin UIUserInterfaceStyle', () {
    // Pinning it would freeze platformBrightness and break the System option.
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      isNot(contains('UIUserInterfaceStyle')),
    );
  });
}
