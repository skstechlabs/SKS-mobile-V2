import 'package:flutter_test/flutter_test.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import 'package:spiritual_app/features/chat/services/chat_service.dart';
import 'package:spiritual_app/features/chat/services/comet_chat_gateway.dart';

/// Fake gateway whose three methods can each be made to throw, so the test
/// can assert that `ChatService` swallows the exception and degrades to a
/// `false`/no-throw result instead of propagating — the exact behavior
/// Requirement 2 / AC #3 and AC #5 require (CometChat failures must never
/// block or crash the Firebase login/logout flow).
class _ThrowingGateway implements CometChatGateway {
  bool throwOnInit;
  bool throwOnLogin;
  bool throwOnLogout;
  bool initSucceeds;

  _ThrowingGateway({
    this.throwOnInit = false,
    this.throwOnLogin = false,
    this.throwOnLogout = false,
    this.initSucceeds = true,
  });

  @override
  Future<void> init({
    required UIKitSettings uiKitSettings,
    required void Function(String) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    if (throwOnInit) throw Exception('simulated init failure');
    if (initSucceeds) {
      onSuccess('ok');
    } else {
      onError(CometChatException('ERR', 'simulated', 'simulated init error'));
    }
  }

  @override
  Future<void> login({
    required String uid,
    required void Function(User) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    if (throwOnLogin) throw Exception('simulated login failure');
    onError(CometChatException('ERR', 'simulated', 'simulated login error'));
  }

  @override
  Future<void> logout({
    required void Function(String) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    if (throwOnLogout) throw Exception('simulated logout failure');
    onError(CometChatException('ERR', 'simulated', 'simulated logout error'));
  }
}

void main() {
  group('ChatService login/logout error-swallowing', () {
    // ChatService is a true singleton (matches this codebase's
    // ApiService/OneSignalService convention), so each test must reset
    // its state to avoid leaking init/login state across tests.
    setUp(() => ChatService().resetForTest());

    test('login() returns false (never throws) when the gateway throws', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway(throwOnLogin: true);
      final initOk = await service.init();
      expect(initOk, isTrue);

      final result = await service.login('some-firebase-uid');
      expect(result, isFalse);
    });

    test('login() returns false (never throws) when the gateway reports onError', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway();
      await service.init();

      final result = await service.login('some-firebase-uid');
      expect(result, isFalse);
    });

    test('login() returns false without calling the SDK when firebaseUid is empty', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway();
      await service.init();

      final result = await service.login('');
      expect(result, isFalse);
    });

    test('logout() never throws when the gateway throws', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway(throwOnLogout: true);
      await service.init();

      await expectLater(service.logout(), completes);
    });

    test('logout() never throws when the gateway reports onError', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway();
      await service.init();

      await expectLater(service.logout(), completes);
    });

    test('init() returns false (never throws) when the gateway throws', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway(throwOnInit: true);

      final result = await service.init();
      expect(result, isFalse);
    });

    test('init() returns false when the SDK reports onError (e.g. dummy credentials)', () async {
      final service = ChatService();
      service.gateway = _ThrowingGateway(initSucceeds: false);

      final result = await service.init();
      expect(result, isFalse);
    });
  });
}
