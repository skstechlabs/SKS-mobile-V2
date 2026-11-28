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
  /// from [firebaseUid]. [displayName] is only used if the UID needs to be
  /// auto-provisioned (see below) — pass the user's real display name when
  /// available so group/conversation lists show a readable name instead of
  /// the raw UID. Never throws — returns `false` on any failure so callers
  /// can fire-and-forget without risking the Firebase login/logout flow
  /// (Requirement 2, AC #5).
  Future<bool> login(String firebaseUid, {String? displayName}) async {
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
      return await _loginUid(cometChatUid, displayName: displayName);
    } catch (e) {
      developer.log('❌ ChatService.login threw: $e');
      return false;
    }
  }

  /// Public wrapper around [_provisionUser] for callers that need to make
  /// sure a CometChat user exists before *messaging* it (not logging in as
  /// it) — e.g. the fixed "Chat with Support" target in the Chat tab,
  /// which is a plain CometChat UID (not Firebase-mapped) that may not
  /// exist yet if nobody has ever logged into CometChat with it directly.
  /// Treats "already exists" as success, same as [login]'s own retry path.
  Future<bool> ensureUserExists(String uid, {String? name}) async {
    if (!_initialized) {
      await _waitForInit();
      if (!_initialized) return false;
    }
    return _provisionUser(uid, name);
  }

  /// Attempts login for [cometChatUid]. On `ERR_UID_NOT_FOUND` — CometChat
  /// never auto-creates a user on first login — provisions the user
  /// client-side via the Auth Key (there is no backend to do this
  /// server-side) and retries login exactly once. [displayName] is reused
  /// here via the enclosing [login] call's parameter.
  Future<bool> _loginUid(String cometChatUid, {String? displayName, bool isRetry = false}) async {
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
      onError: (CometChatException e) async {
        developer.log('❌ ChatService login failed: ${e.code} ${e.message}');
        if (!isRetry && e.code == 'ERR_UID_NOT_FOUND') {
          final created = await _provisionUser(cometChatUid, displayName);
          if (created) {
            final retryOk = await _loginUid(cometChatUid, displayName: displayName, isRetry: true);
            if (!completer.isCompleted) completer.complete(retryOk);
            return;
          }
        }
        if (!completer.isCompleted) completer.complete(false);
      },
    );
    return await completer.future;
  }

  /// Creates a CometChat user with UID [cometChatUid] using the Auth Key.
  /// Treats "user already exists" as success (a harmless race between two
  /// near-simultaneous logins for the same UID, e.g. splash + login screen).
  Future<bool> _provisionUser(String cometChatUid, String? displayName) async {
    final name = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : cometChatUid;
    final completer = Completer<bool>();
    try {
      await gateway.createUser(
        user: User(uid: cometChatUid, name: name),
        authKey: AppEnv.cometChatAuthKey,
        onSuccess: (User user) {
          developer.log('✅ ChatService: provisioned CometChat user ${user.uid}');
          if (!completer.isCompleted) completer.complete(true);
        },
        onError: (CometChatException e) {
          final alreadyExists = e.code == 'ERR_UID_ALREADY_EXISTS' ||
              (e.message?.toLowerCase().contains('already exist') ?? false);
          if (alreadyExists) {
            developer.log('ℹ️ ChatService: user $cometChatUid already exists, proceeding to login');
          } else {
            developer.log('❌ ChatService: createUser failed: ${e.code} ${e.message}');
          }
          if (!completer.isCompleted) completer.complete(alreadyExists);
        },
      );
    } catch (e) {
      developer.log('❌ ChatService: createUser threw: $e');
      if (!completer.isCompleted) completer.complete(false);
    }
    return await completer.future;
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

    final addOutcome =
        await _addMembersWithRetry(createdGroup.guid, initialMembers, maxMemberAddRetries);
    return GroupCreationResult(
      group: createdGroup,
      unaddedMembers: addOutcome.unadded,
      error: addOutcome.unadded.isEmpty ? null : addOutcome.error,
    );
  }

  /// Adds [members] to an *already-existing* group [guid] — the same
  /// retry-on-partial-failure logic as [createGroupWithMembers]'s own
  /// member-add step, exposed separately for `GroupInfoScreen`'s "Add
  /// members" action (adding members to a group after creation, not just
  /// at creation time).
  Future<AddMembersResult> addExistingGroupMembers({
    required String guid,
    required List<GroupMember> members,
    int maxRetries = 2,
  }) async {
    final outcome = await _addMembersWithRetry(guid, members, maxRetries);
    return AddMembersResult(unaddedMembers: outcome.unadded, error: outcome.error);
  }

  Future<_AddMembersOutcome> _addMembersWithRetry(
      String guid, List<GroupMember> initialMembers, int maxRetries) async {
    List<GroupMember> remaining = initialMembers;
    CometChatException? lastError;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      if (remaining.isEmpty) break;
      final addCompleter = Completer<_AddMembersOutcome>();
      await CometChat.addMembersToGroup(
        guid: guid,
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
      if (attempt < maxRetries) {
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }
    return _AddMembersOutcome(unadded: remaining, error: remaining.isEmpty ? null : lastError);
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

/// Result of [ChatService.addExistingGroupMembers].
class AddMembersResult {
  final List<GroupMember> unaddedMembers;
  final CometChatException? error;
  AddMembersResult({required this.unaddedMembers, this.error});

  bool get isFullSuccess => unaddedMembers.isEmpty;
}
