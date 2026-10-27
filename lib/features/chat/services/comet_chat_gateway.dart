import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';

/// Thin seam over the three static [CometChatUIKit] entry points that
/// [ChatService] depends on, so login/logout error-handling can be
/// unit-tested without a real CometChat backend (no mocking framework
/// needed — just an injectable interface with a fake implementation).
///
/// The default implementation below simply forwards to the real SDK.
abstract class CometChatGateway {
  Future<void> init({
    required UIKitSettings uiKitSettings,
    required void Function(String) onSuccess,
    required void Function(CometChatException) onError,
  });

  Future<void> login({
    required String uid,
    required void Function(User) onSuccess,
    required void Function(CometChatException) onError,
  });

  Future<void> logout({
    required void Function(String) onSuccess,
    required void Function(CometChatException) onError,
  });
}

class RealCometChatGateway implements CometChatGateway {
  @override
  Future<void> init({
    required UIKitSettings uiKitSettings,
    required void Function(String) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    await CometChatUIKit.init(
      uiKitSettings: uiKitSettings,
      onSuccess: onSuccess,
      onError: onError,
    );
  }

  @override
  Future<void> login({
    required String uid,
    required void Function(User) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    await CometChatUIKit.login(uid, onSuccess: onSuccess, onError: onError);
  }

  @override
  Future<void> logout({
    required void Function(String) onSuccess,
    required void Function(CometChatException) onError,
  }) async {
    await CometChatUIKit.logout(onSuccess: onSuccess, onError: onError);
  }
}
