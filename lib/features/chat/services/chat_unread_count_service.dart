import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';

/// `ChangeNotifier` singleton holding the total unread-message count across
/// every 1:1 and group conversation — same shape as `AuthState` in this
/// codebase. Used to render a badge on the Chat nav entry point in
/// `MainScaffold`, kept separate from the existing bell-icon notification
/// badge (Requirement 6 / AC #9).
class ChatUnreadCountService extends ChangeNotifier with MessageListener {
  static final ChatUnreadCountService _instance =
      ChatUnreadCountService._internal();
  factory ChatUnreadCountService() => _instance;
  ChatUnreadCountService._internal();

  static const String _listenerId = 'chat_unread_count_service';

  int _unreadCount = 0;
  int get unreadCount => _unreadCount;

  bool _listenerRegistered = false;

  /// Registers a global CometChat message listener (not scoped to any
  /// widget) so the badge updates from any tab, and performs an initial
  /// refresh. Safe to call multiple times.
  void start() {
    if (!_listenerRegistered) {
      _listenerRegistered = true;
      try {
        CometChat.addMessageListener(_listenerId, this);
      } catch (e) {
        developer.log('⚠️ ChatUnreadCountService: could not add listener: $e');
      }
    }
    refresh();
  }

  void stop() {
    if (_listenerRegistered) {
      try {
        CometChat.removeMessageListener(_listenerId);
      } catch (_) {}
      _listenerRegistered = false;
    }
    _unreadCount = 0;
    notifyListeners();
  }

  /// Re-fetches the total unread count from CometChat (a single call that
  /// covers every conversation — not paginated, no cap). Never throws;
  /// keeps the last-known count on failure.
  Future<void> refresh() async {
    try {
      await CometChat.getUnreadMessageCount(
        onSuccess: (Map<String, Map<String, int>> counts) {
          int total = 0;
          for (final subMap in counts.values) {
            for (final count in subMap.values) {
              total += count;
            }
          }
          _unreadCount = total;
          notifyListeners();
        },
        onError: (e) {
          developer.log('⚠️ ChatUnreadCountService.refresh failed: ${e.code} ${e.message}');
        },
      );
    } catch (e) {
      developer.log('⚠️ ChatUnreadCountService.refresh threw: $e');
    }
  }

  // ── MessageListener overrides — any of these means counts may have
  //    changed, so re-fetch from CometChat (source of truth, not a local
  //    increment) ───────────────────────────────────────────────────────
  @override
  void onTextMessageReceived(TextMessage textMessage) => refresh();

  @override
  void onMediaMessageReceived(MediaMessage mediaMessage) => refresh();

  @override
  void onCustomMessageReceived(CustomMessage customMessage) => refresh();

  @override
  void onMessagesRead(MessageReceipt messageReceipt) => refresh();

  @override
  void onMessagesReadByAll(MessageReceipt messageReceipt) => refresh();
}
