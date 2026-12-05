/// Pure (no I/O, no external package) image-dimension decoding for
/// PNG/JPEG/GIF/WEBP file bytes.
///
/// Used by `perf_scan.dart`'s oversized-asset I/O layer (Requirement 15.9)
/// to read an asset's actual pixel dimensions without adding an image
/// decoding dependency. [readImageDimensions] operates purely on an
/// already-read byte buffer — it does no file I/O itself — so it is unit
/// testable against small hand-built byte arrays.
library;

import 'dart:typed_data';

/// A decoded pixel width/height pair.
class ImageDimensions {
  final int width;
  final int height;

  const ImageDimensions(this.width, this.height);

  @override
  String toString() => '${width}x$height';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImageDimensions && width == other.width && height == other.height;

  @override
  int get hashCode => Object.hash(width, height);
}

/// Returns the pixel [ImageDimensions] encoded in [bytes], or `null` when
/// [bytes] does not match a recognized PNG/GIF/JPEG/WEBP header (including
/// when [bytes] is too short, truncated, or corrupt). A `null` result means
/// "could not determine" — callers must not substitute a guessed value.
ImageDimensions? readImageDimensions(Uint8List bytes) {
  return _readPng(bytes) ?? _readGif(bytes) ?? _readJpeg(bytes) ?? _readWebp(bytes);
}

const List<int> _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// PNG: an 8-byte signature, then the first chunk, which is always a 4-byte
/// length + 4-byte `IHDR` tag + an 8-byte width/height (big-endian uint32
/// each) payload.
ImageDimensions? _readPng(Uint8List bytes) {
  if (bytes.length < 24) return null;
  for (var i = 0; i < _pngSignature.length; i++) {
    if (bytes[i] != _pngSignature[i]) return null;
  }
  final isIhdr = bytes[12] == 0x49 && bytes[13] == 0x48 && bytes[14] == 0x44 && bytes[15] == 0x52;
  if (!isIhdr) return null;

  final width = _readUint32BE(bytes, 16);
  final height = _readUint32BE(bytes, 20);
  return ImageDimensions(width, height);
}

/// GIF: a 6-byte `GIF87a`/`GIF89a` signature, then width/height as
/// little-endian uint16 each.
ImageDimensions? _readGif(Uint8List bytes) {
  if (bytes.length < 10) return null;
  final isGif = bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46; // 'GIF'
  if (!isGif) return null;

  final width = bytes[6] | (bytes[7] << 8);
  final height = bytes[8] | (bytes[9] << 8);
  return ImageDimensions(width, height);
}

/// JPEG: walks the marker segments following the SOI (`0xFFD8`) marker
/// until a Start-Of-Frame marker (`0xFFC0`-`0xFFCF`, excluding the
/// reserved/non-frame `0xFFC4` DHT, `0xFFC8` JPG, and `0xFFCC` DAC markers)
/// is found; that segment's payload holds the height then width, each as a
/// big-endian uint16, after a 1-byte sample precision.
ImageDimensions? _readJpeg(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;

  var offset = 2;
  while (offset + 1 < bytes.length) {
    if (bytes[offset] != 0xFF) {
      offset++;
      continue;
    }
    final marker = bytes[offset + 1];
    offset += 2;

    // Standalone markers with no length/payload: TEM (0x01) and the RSTn
    // restart markers (0xD0-0xD9, which also covers EOI/0xD9).
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD9)) {
      continue;
    }

    if (offset + 1 >= bytes.length) return null;
    final segmentLength = (bytes[offset] << 8) | bytes[offset + 1];
    if (segmentLength < 2) return null;

    final isStartOfFrame =
        marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
    if (isStartOfFrame) {
      if (offset + 7 >= bytes.length) return null;
      final height = (bytes[offset + 3] << 8) | bytes[offset + 4];
      final width = (bytes[offset + 5] << 8) | bytes[offset + 6];
      return ImageDimensions(width, height);
    }

    offset += segmentLength;
  }
  return null;
}

/// WEBP: a 12-byte `RIFF....WEBP` container header, then one of the
/// `VP8X`/`VP8L`/`VP8 ` chunk layouts described in the WebP Container
/// Specification (https://developers.google.com/speed/webp/docs/riff_container)
/// and RFC 6386 (lossy `VP8 ` frame header).
ImageDimensions? _readWebp(Uint8List bytes) {
  if (bytes.length < 30) return null;
  final isRiff = bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46; // 'RIFF'
  final isWebp = bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50; // 'WEBP'
  if (!isRiff || !isWebp) return null;

  final chunkId = String.fromCharCodes(bytes.sublist(12, 16));
  switch (chunkId) {
    case 'VP8X':
      // Extended format: 1 byte flags + 3 bytes reserved at offset 20,
      // then 24-bit little-endian (width-1) at offset 24, (height-1) at 27.
      final width = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
      final height = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
      return ImageDimensions(width, height);

    case 'VP8L':
      // Lossless: 1-byte signature (0x2F) at offset 20, then a 4-byte
      // little-endian bitstream packing 14-bit (width-1) / (height-1).
      if (bytes[20] != 0x2F) return null;
      final b0 = bytes[21], b1 = bytes[22], b2 = bytes[23], b3 = bytes[24];
      final width = 1 + (((b1 & 0x3F) << 8) | b0);
      final height = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6));
      return ImageDimensions(width, height);

    case 'VP8 ':
      // Lossy: a 3-byte frame tag at offset 20, then the key-frame start
      // code 0x9D 0x01 0x2A at offset 23, then 14-bit little-endian width
      // (with a 2-bit horizontal-scale prefix) and height likewise.
      final startCodeOk = bytes[23] == 0x9D && bytes[24] == 0x01 && bytes[25] == 0x2A;
      if (!startCodeOk) return null;
      final width = (bytes[26] | (bytes[27] << 8)) & 0x3FFF;
      final height = (bytes[28] | (bytes[29] << 8)) & 0x3FFF;
      return ImageDimensions(width, height);

    default:
      return null;
  }
}

int _readUint32BE(Uint8List bytes, int offset) {
  return (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3];
}
