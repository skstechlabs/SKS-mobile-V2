import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import '../../../core/constants/app_env.dart';
import 'chat_uid_mapper.dart';
import 'chat_unread_count_service.dart';
import 'comet_chat_gateway.dart';

/// Singleton facade over the CometChat SDK/UI Kit — mirrors the role
/// `ApiService` plays for the REST backend and `OneSignalService` plays
/// for OneSignal in this codebase.
///
/// Every public method here is "fail open, log, continue": a CometChat
/// failure must never block or crash the rest of the app (Requirement 2).
class ChatService {
  static final ChatService _instance = ChatService._internal();
  factory ChatService() => _instance;
  ChatService._internal();

  /// Swappable only for tests (see test/chat/chat_service_login_logout_test.dart).
  CometChatGateway gateway = RealCometChatGateway();

  bool _initialized = false;
  bool _initializing = false;
  Completer<void>? _initCompleter;

  bool get isInitialized => _initialized;

  /// Resets this singleton's state. Only meant for tests — `ChatService`
  /// is a true app-lifetime singleton in production, matching this
  /// codebase's `ApiService`/`OneSignalService` convention.
  @visibleForTesting
  void resetForTest() {
    _initialized = false;
    _initializing = false;
    _initCompleter = null;
    _pushObserverRegistered = false;
    gateway = RealCometChatGateway();
  }

  /// Initializes the CometChat SDK/UI Kit. Safe to call once per process;
  /// safe to call even when [AppEnv.cometChatAppId] is empty/dummy — the
  /// SDK will simply reject it and this degrades to "chat unavailable"
  /// rather than crashing (AC #4).
  Future<bool> init() async {
    if (_initialized) return true;
    if (_initializing) {
      await _initCompleter?.future;
      return _initialized;
    }
    _initializing = true;
    _initCompleter = Completer<void>();

    final completer = Completer<bool>();
    try {
      final uiKitSettings = (UIKitSettingsBuilder()
            ..appId = AppEnv.cometChatAppId
            ..region = AppEnv.cometChatRegion
            ..authKey = AppEnv.cometChatAuthKey
            ..subscriptionType = CometChatSubscriptionType.allUsers
            ..autoEstablishSocketConnection = true)
          .build();

      await gateway.init(
        uiKitSettings: uiKitSettings,
        onSuccess: (String message) {
          _initialized = true;
          developer.log('✅ ChatService initialized: $message');
          if (!completer.isCompleted) completer.complete(true);
        },
        onError: (CometChatException e) {
          _initialized = false;
          developer.log('❌ ChatService init failed: ${e.code} ${e.message}');
          if (!completer.isCompleted) completer.complete(false);
        },
      );
    } catch (e) {
      developer.log('❌ ChatService init threw: $e');
      if (!completer.isCompleted) completer.complete(false);
    } finally {
      _initializing = false;
      _initCompleter?.complete();
    }
    return completer.future;
  }

  Future<void> _waitForInit() async {
    if (_initialized) return;
    if (_initializing) {
      await _initCompleter?.future;
    }
  }

  /// Logs in to CometChat with the CometChat UID deterministically mapped
  /// from [firebaseUid]. Never throws — returns `false` on any failure so
  /// callers can fire-and-forget without risking the Firebase login/logout
  /// flow (Requirement 2, AC #5).
  Future<bool> login(String firebaseUid) async {
    if (firebaseUid.isEmpty) {
      developer.log('⚠️ ChatService.login: empty firebaseUid, skipping');
      return false;
    }
    try {
      await _waitForInit();
      if (!_initialized) {
        developer.log('⚠️ ChatService.login: SDK not initialized, skipping');
        return false;
      }
      final cometChatUid = ChatUidMapper.mapFirebaseUidToCometChatUid(firebaseUid);
      final completer = Completer<bool>();
      await gateway.login(
        uid: cometChatUid,
        onSuccess: (User user) {
          developer.log('✅ ChatService login success: ${user.uid}');
          // Global, service-level listener — not scoped to any UI Kit
          // widget — so the unread badge updates from any tab (§4).
          ChatUnreadCountService().start();
          // Best-effort push token registration, reusing the existing
          // OneSignal device token (§5). Never blocks or throws.
          try {
            registerForPushNotifications(OneSignal.User.pushSubscription.token);
          } catch (e) {
            developer.log('⚠️ ChatService: push token registration (post-login) skipped: $e');
          }
          if (!completer.isCompleted) completer.complete(true);
        },
        onError: (CometChatException e) {
          developer.log('❌ ChatService login failed: ${e.code} ${e.message}');
          if (!completer.isCompleted) completer.complete(false);
        },
      );
      return await completer.future;
    } catch (e) {
      developer.log('❌ ChatService.login threw: $e');
      return false;
    }
  }

  /// Logs out of CometChat. Never throws.
  Future<void> logout() async {
    try {
      if (!_initialized) return;
      final completer = Completer<void>();
      await gateway.logout(
        onSuccess: (String message) {
          developer.log('✅ ChatService logout: $message');
          ChatUnreadCountService().stop();
          if (!completer.isCompleted) completer.complete();
        },
        onError: (CometChatException e) {
          developer.log('⚠️ ChatService logout error: ${e.code} ${e.message}');
          if (!completer.isCompleted) completer.complete();
        },
      );
      await completer.future;
    } catch (e) {
      developer.log('⚠️ ChatService.logout threw: $e');
    }
  }

  // ── Push token registration (best-effort, Requirement 7 / §5) ───────────

  bool _pushObserverRegistered = false;

  /// Registers whatever OneSignal device token is currently available with
  /// CometChat, and arranges to re-register whenever that token changes.
  /// Best-effort: failures here never surface to the user and never block
  /// chat functionality (foreground delivery does not depend on this).
  void registerForPushNotifications(String? currentToken) {
    if (!_initialized) return;
    if (currentToken != null && currentToken.isNotEmpty) {
      _registerToken(currentToken);
    }
    if (!_pushObserverRegistered) {
      _pushObserverRegistered = true;
      try {
        OneSignal.User.pushSubscription.addObserver((state) {
          final token = state.current.token;
          if (token != null && token.isNotEmpty) _registerToken(token);
        });
      } catch (e) {
        developer.log('⚠️ ChatService: could not observe push token: $e');
      }
    }
  }

  void _registerToken(String token) {
    CometChat.registerTokenForPushNotification(
      token,
      onSuccess: (response) {
        developer.log('✅ ChatService: push token registered');
      },
      onError: (e) {
        developer.log('⚠️ ChatService: push token registration failed: ${e.code} ${e.message}');
      },
    );
  }

  // ── Group creation — explicit createGroup + addMembersToGroup ───────────
  //
  // Deliberately NOT CometChat.createGroupWithMembers: reading that method's
  // actual implementation shows it swallows addMembersToGroup failures
  // internally (logs and continues), so a caller has no way to detect or
  // retry a partial failure — members can silently fail to be added with
  // onSuccess still firing. Calling the two APIs explicitly here gives this
  // app control over retrying the member-add step on partial failure.

  /// Creates a group and adds [initialMembers] to it.
  ///
  /// If group creation fails, returns a failure with no group created.
  /// If group creation succeeds but adding members fails, retries the
  /// member-add step up to [maxMemberAddRetries] times before giving up —
  /// the group itself is never rolled back (CometChat has no delete-on-
  /// partial-failure primitive), but the caller is told exactly which
  /// members (if any) could not be added so it can surface that and let
  /// the user retry from the group's own member-management screen.
  Future<GroupCreationResult> createGroupWithMembers({
    required Group group,
    required List<GroupMember> initialMembers,
    int maxMemberAddRetries = 2,
  }) async {
    final createCompleter = Completer<_GroupCreateOutcome>();
    await CometChat.createGroup(
      group: group,
      onSuccess: (createdGroup) {
        if (!createCompleter.isCompleted) {
          createCompleter.complete(_GroupCreateOutcome(group: createdGroup));
        }
      },
      onError: (e) {
        if (!createCompleter.isCompleted) {
          createCompleter.complete(_GroupCreateOutcome(error: e));
        }
      },
    );
    final createOutcome = await createCompleter.future;
    if (createOutcome.group == null) {
      return GroupCreationResult(
        group: null,
        unaddedMembers: initialMembers,
        error: createOutcome.error,
      );
    }

    final createdGroup = createOutcome.group!;
    if (initialMembers.isEmpty) {
      return GroupCreationResult(group: createdGroup, unaddedMembers: const []);
    }

    List<GroupMember> remaining = initialMembers;
    CometChatException? lastError;
    for (int attempt = 0; attempt <= maxMemberAddRetries; attempt++) {
      if (remaining.isEmpty) break;
      final addCompleter = Completer<_AddMembersOutcome>();
      await CometChat.addMembersToGroup(
        guid: createdGroup.guid,
        groupMembers: remaining,
        onSuccess: (result) {
          final stillFailing = <GroupMember>[];
          result.forEach((uid, status) {
            if (status != 'success') {
              final member = remaining.firstWhere(
                (m) => m.uid == uid,
                orElse: () => remaining.first,
              );
              stillFailing.add(member);
            }
          });
          if (!addCompleter.isCompleted) {
            addCompleter.complete(_AddMembersOutcome(unadded: stillFailing));
          }
        },
        onError: (e) {
          if (!addCompleter.isCompleted) {
            addCompleter.complete(_AddMembersOutcome(unadded: remaining, error: e));
          }
        },
      );
      final outcome = await addCompleter.future;
      remaining = outcome.unadded;
      lastError = outcome.error ?? lastError;
      if (remaining.isEmpty) break;
      if (attempt < maxMemberAddRetries) {
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }

    return GroupCreationResult(
      group: createdGroup,
      unaddedMembers: remaining,
      error: remaining.isEmpty ? null : lastError,
    );
  }
}

class _GroupCreateOutcome {
  final Group? group;
  final CometChatException? error;
  _GroupCreateOutcome({this.group, this.error});
}

class _AddMembersOutcome {
  final List<GroupMember> unadded;
  final CometChatException? error;
  _AddMembersOutcome({required this.unadded, this.error});
}

/// Result of [ChatService.createGroupWithMembers].
///
/// [group] is non-null as long as group creation itself succeeded, even if
/// some members ended up in [unaddedMembers] after retries.
class GroupCreationResult {
  final Group? group;
  final List<GroupMember> unaddedMembers;
  final CometChatException? error;
  GroupCreationResult({required this.group, required this.unaddedMembers, this.error});

  bool get isFullSuccess => group != null && unaddedMembers.isEmpty;
}
