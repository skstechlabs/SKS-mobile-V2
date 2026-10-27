import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/features/chat/services/chat_uid_mapper.dart';

void main() {
  group('ChatUidMapper.mapFirebaseUidToCometChatUid', () {
    final legalUid = RegExp(r'^[a-z0-9_-]{1,100}$');

    test('typical Firebase UID maps to an fb_-prefixed, lowercased output', () {
      const firebaseUid = 'AbC123XyZ';
      final result = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      expect(result, 'fb_abc123xyz');
      expect(legalUid.hasMatch(result), isTrue);
    });

    test('same input twice produces identical output (determinism)', () {
      const firebaseUid = 'some-firebase-uid-123';
      final first = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      final second = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      expect(first, second);
    });

    test('input already containing only [a-z0-9_-] only gets the prefix added', () {
      const firebaseUid = 'already-legal_uid123';
      final result = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      expect(result, 'fb_already-legal_uid123');
    });

    test('uppercase/mixed-case input is fully lowercased', () {
      const firebaseUid = 'MiXeDCaSe123';
      final result = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      expect(result, result.toLowerCase());
    });

    test('disallowed characters are replaced with underscore', () {
      const firebaseUid = 'user@example.com with spaces!';
      final result = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      expect(legalUid.hasMatch(result), isTrue);
    });

    test('pathologically long input truncates to <=100 chars deterministically', () {
      final longUid = 'a' * 500;
      final first = ChatUidMapper.mapFirebaseUidToCometChatUid(longUid);
      final second = ChatUidMapper.mapFirebaseUidToCometChatUid(longUid);
      expect(first.length, lessThanOrEqualTo(100));
      expect(legalUid.hasMatch(first), isTrue);
      expect(first, second);
    });

    test('two different long inputs that truncate the same way do not collide', () {
      final longUidA = 'a' * 500;
      final longUidB = '${'a' * 499}b';
      final resultA = ChatUidMapper.mapFirebaseUidToCometChatUid(longUidA);
      final resultB = ChatUidMapper.mapFirebaseUidToCometChatUid(longUidB);
      expect(resultA, isNot(equals(resultB)));
    });

    test('empty input is still mapped to a legal, non-empty UID', () {
      final result = ChatUidMapper.mapFirebaseUidToCometChatUid('');
      expect(result, 'fb_');
    });
  });
}
