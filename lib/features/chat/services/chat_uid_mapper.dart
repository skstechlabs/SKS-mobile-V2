import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Pure, deterministic mapping from a Firebase UID to a CometChat UID.
///
/// No SDK or platform dependency — fully unit-testable.
///
/// CometChat UIDs must only contain letters, numbers, underscore and hyphen,
/// and are capped at 100 characters. Firebase UIDs are already safe in the
/// overwhelming majority of cases, but this mapping is defensive and total
/// regardless, per the chat feature's design doc (§3.4).
class ChatUidMapper {
  ChatUidMapper._();

  static const String _prefix = 'fb_';
  static const int _cometChatMaxUidLength = 100;

  /// Maps [firebaseUid] to a CometChat-legal UID:
  ///  - lowercased
  ///  - every character outside `[a-z0-9_-]` replaced with `_`
  ///  - prefixed with `fb_` so CometChat UIDs are visually distinguishable
  ///    from CometChat's own test/demo UIDs during support/debugging
  ///  - truncated to 100 chars if ever necessary, with a short stable
  ///    content hash appended so truncation never creates a collision
  ///    between two different source UIDs
  static String mapFirebaseUidToCometChatUid(String firebaseUid) {
    final sanitized =
        firebaseUid.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
    final candidate = '$_prefix$sanitized';
    if (candidate.length <= _cometChatMaxUidLength) return candidate;

    // Defensive path — not expected with real Firebase UIDs (~28 chars),
    // but keeps the mapping total and collision-safe for any input length.
    final hash =
        sha256.convert(utf8.encode(firebaseUid)).toString().substring(0, 8);
    final keep = _cometChatMaxUidLength - _prefix.length - 1 - hash.length;
    return '$_prefix${sanitized.substring(0, keep)}_$hash';
  }
}
