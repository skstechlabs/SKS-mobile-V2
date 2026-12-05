// Unit tests for the pure PNG/GIF/JPEG/WEBP header decoding in
// `tool/audit/image_dimensions.dart`, used by the Requirement 15.9
// oversized-asset scan to read an asset's actual pixel dimensions.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/image_dimensions.dart';

/// Builds a minimal, otherwise-empty PNG byte buffer with the given
/// [width]/[height] encoded in its IHDR chunk.
Uint8List _buildPng(int width, int height) {
  final bytes = Uint8List(24);
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (var i = 0; i < signature.length; i++) {
    bytes[i] = signature[i];
  }
  // 4-byte chunk length (unused by the decoder) + 'IHDR' tag.
  bytes[12] = 0x49; // I
  bytes[13] = 0x48; // H
  bytes[14] = 0x44; // D
  bytes[15] = 0x52; // R
  void writeUint32BE(int offset, int value) {
    bytes[offset] = (value >> 24) & 0xFF;
    bytes[offset + 1] = (value >> 16) & 0xFF;
    bytes[offset + 2] = (value >> 8) & 0xFF;
    bytes[offset + 3] = value & 0xFF;
  }

  writeUint32BE(16, width);
  writeUint32BE(20, height);
  return bytes;
}

Uint8List _buildGif(int width, int height) {
  final bytes = Uint8List(10);
  bytes.setRange(0, 3, 'GIF'.codeUnits);
  bytes[6] = width & 0xFF;
  bytes[7] = (width >> 8) & 0xFF;
  bytes[8] = height & 0xFF;
  bytes[9] = (height >> 8) & 0xFF;
  return bytes;
}

/// Builds a minimal baseline JPEG byte buffer (SOI, then a single SOF0
/// segment encoding [width]/[height], with no further segments/scan data).
Uint8List _buildJpeg(int width, int height) {
  final bytes = <int>[
    0xFF, 0xD8, // SOI
    0xFF, 0xC0, // SOF0
    0x00, 0x0B, // segment length = 11 (includes these 2 length bytes)
    0x08, // sample precision
    (height >> 8) & 0xFF, height & 0xFF,
    (width >> 8) & 0xFF, width & 0xFF,
    0x01, // number of components
    0x00, 0x11, 0x00, // one component descriptor
  ];
  return Uint8List.fromList(bytes);
}

void main() {
  group('readImageDimensions', () {
    // Validates: Requirements 15.9
    test('decodes a PNG IHDR width/height', () {
      final dims = readImageDimensions(_buildPng(120, 340));

      expect(dims, isNotNull);
      expect(dims!.width, 120);
      expect(dims.height, 340);
    });

    // Validates: Requirements 15.9
    test('decodes a GIF logical-screen width/height', () {
      final dims = readImageDimensions(_buildGif(64, 48));

      expect(dims, isNotNull);
      expect(dims!.width, 64);
      expect(dims.height, 48);
    });

    // Validates: Requirements 15.9
    test('decodes a baseline JPEG SOF0 width/height', () {
      final dims = readImageDimensions(_buildJpeg(800, 600));

      expect(dims, isNotNull);
      expect(dims!.width, 800);
      expect(dims.height, 600);
    });

    // Validates: Requirements 15.9
    test('returns null (never fabricates a size) for unrecognized bytes', () {
      final dims = readImageDimensions(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));

      expect(dims, isNull);
    });

    // Validates: Requirements 15.9
    test('returns null for a truncated/corrupt PNG signature', () {
      final truncated = _buildPng(100, 100).sublist(0, 10);

      expect(readImageDimensions(Uint8List.fromList(truncated)), isNull);
    });
  });
}
