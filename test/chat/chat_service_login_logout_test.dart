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
  bool throwOnCreateUser;
  bool initSucceeds;
  bool createUserSucceeds;
  // Error code returned by login(). Defaults to a generic code so existing
  // tests don't accidentally exercise the auto-provision-on-UID-not-found
  // path below — only tests that explicitly set this to
  // 'ERR_UID_NOT_FOUND' do.
  String loginErrorCode;
  int loginCallCount = 0;
  int createUserCallCount = 0;

  _ThrowingGateway({
    this.throwOnInit = false,
    this.throwOnLogin = false,
    this.throwOnLogout = false,
    this.throwOnCreateUser = false,
    this.initSucceeds = true,
    this.createUserSucceeds = true,
    this.loginErrorCode = 'ERR',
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
    loginCallCount++;
    if (throwOnLogin) throw Exception('simulated login failure');
    // Second attempt (after ChatService provisions the user) succeeds,
    // simulating a real UID-not-found-then-created-then-logged-in flow.
    if (loginErrorCode == 'ERR_UID_NOT_FOUND' && loginCallCount > 1) {
      onSuccess(User(uid: uid, name: uid));
      return;
    }
    onError(CometChatException(loginErrorCode, 'simulated', 'simulated login error'));
  }

  @override
  Future<void> createUser({
    required User user,
    required String authKey,
    required void Function(User) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    createUserCallCount++;
    if (throwOnCreateUser) throw Exception('simulated createUser failure');
    if (createUserSucceeds) {
      onSuccess(user);
    } else {
      onError(CometChatException('ERR_UID_ALREADY_EXISTS', 'simulated', 'simulated create error'));
    }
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

    test('login() auto-provisions and retries once on ERR_UID_NOT_FOUND, then succeeds', () async {
      final service = ChatService();
      final gateway = _ThrowingGateway(loginErrorCode: 'ERR_UID_NOT_FOUND');
      service.gateway = gateway;
      await service.init();

      final result = await service.login('some-firebase-uid', displayName: 'Jane Doe');

      expect(result, isTrue);
      expect(gateway.createUserCallCount, 1);
      expect(gateway.loginCallCount, 2);
    });

    test('login() returns false if createUser genuinely fails after ERR_UID_NOT_FOUND', () async {
      final service = ChatService();
      final gateway = _ThrowingGateway(
        loginErrorCode: 'ERR_UID_NOT_FOUND',
        throwOnCreateUser: true,
      );
      service.gateway = gateway;
      await service.init();

      final result = await service.login('some-firebase-uid');

      expect(result, isFalse);
      expect(gateway.createUserCallCount, 1); // attempted, then threw
      expect(gateway.loginCallCount, 1); // never retried — provision failed
    });

    test('login() treats createUser "already exists" as success and retries once', () async {
      final service = ChatService();
      final gateway = _ThrowingGateway(
        loginErrorCode: 'ERR_UID_NOT_FOUND',
        createUserSucceeds: false, // onError fires with ERR_UID_ALREADY_EXISTS
      );
      service.gateway = gateway;
      await service.init();

      final result = await service.login('some-firebase-uid');

      // "Already exists" is treated as a successful provision, so the retry
      // proceeds and the gateway's second login call succeeds.
      expect(result, isTrue);
      expect(gateway.createUserCallCount, 1);
      expect(gateway.loginCallCount, 2);
    });

    test('login() with ERR_UID_NOT_FOUND does not loop more than one retry', () async {
      final service = ChatService();
      final gateway = _ThrowingGateway(loginErrorCode: 'ERR_UID_NOT_FOUND');
      service.gateway = gateway;
      await service.init();

      await service.login('some-firebase-uid');

      // Exactly one retry (2 total login calls), never more — the
      // _retrying guard prevents a third attempt even if the retried
      // login somehow also came back as ERR_UID_NOT_FOUND.
      expect(gateway.loginCallCount, 2);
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
