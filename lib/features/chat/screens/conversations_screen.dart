import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/auth_state.dart';
import '../services/chat_service.dart';
import '../widgets/chat_error_view.dart';

/// Fixed CometChat UID for the "Chat with Support" shortcut below — a
/// plain CometChat user (not Firebase-mapped) that the admin logs into
/// directly. Not a secret; safe to keep as a plain constant.
const String _supportChatUid = 'sksadmin';
const String _supportChatName = 'SKS Admin';

/// Landing screen for the Chat feature — wraps `CometChatConversations`
/// (the UI Kit's own conversation list, with built-in per-row unread
/// badges, AC #9).
class ConversationsScreen extends StatefulWidget {
  const ConversationsScreen({super.key});

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen> {
  bool _checking = true;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _checkReady();
  }

  /// SDK init alone does NOT mean a CometChat user is logged in — `init()`
  /// returns true even with empty/dummy credentials (it only configures the
  /// SDK locally, per ChatService.init()'s own doc comment). Rendering
  /// `CometChatConversations` without an actual logged-in session produces
  /// the UI Kit's own "Empty authToken in the request header" failure
  /// instead of our "Chat is unavailable" fallback, so we must positively
  /// confirm a logged-in user (and attempt one re-login first) before
  /// treating the screen as ready.
  Future<void> _checkReady() async {
    setState(() => _checking = true);
    final initOk = await ChatService().init();
    bool ready = false;
    if (initOk) {
      try {
        User? loggedInUser = await CometChat.getLoggedInUser();
        if (loggedInUser == null) {
          final uid = AuthState().uid;
          if (uid != null && uid.isNotEmpty) {
            developer.log('⚠️ ConversationsScreen: no CometChat session, retrying login for $uid');
            await ChatService().login(uid, displayName: AuthState().user?.name);
            loggedInUser = await CometChat.getLoggedInUser();
          }
        }
        ready = loggedInUser != null;
      } catch (e) {
        developer.log('❌ ConversationsScreen: getLoggedInUser check failed: $e');
        ready = false;
      }
    }
    if (!mounted) return;
    setState(() {
      _ready = ready;
      _checking = false;
    });
  }

  void _openConversation(Conversation conversation) {
    final entity = conversation.conversationWith;
    context.push('/chat/conversation', extra: {
      'user': entity is User ? entity : null,
      'group': entity is Group ? entity : null,
    });
  }

  bool _openingSupportChat = false;

  /// "Chat with Support" shortcut — the easy 1:1 entry point, no need to
  /// search the user picker for the admin account. [_supportChatUid] is a
  /// plain CometChat UID (not Firebase-mapped), so unlike every other user
  /// in this app it may not exist yet if the admin has never logged into
  /// CometChat with it directly — provision it defensively first (safe,
  /// idempotent — same "treat already-exists as success" logic used for
  /// every regular user's first login).
  Future<void> _openSupportChat() async {
    if (_openingSupportChat) return;
    setState(() => _openingSupportChat = true);
    final ok = await ChatService().ensureUserExists(_supportChatUid, name: _supportChatName);
    if (!mounted) return;
    setState(() => _openingSupportChat = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open support chat. Please try again.')),
      );
      return;
    }
    if (!mounted) return;
    context.push('/chat/conversation', extra: {
      'user': User(uid: _supportChatUid, name: _supportChatName),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(
        backgroundColor: AppTheme.cream,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppTheme.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: const Text('Chats',
            style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.group_outlined, color: AppTheme.textPrimary),
            tooltip: 'Groups',
            onPressed: () => context.push('/chat/groups'),
          ),
          IconButton(
            icon: const Icon(Icons.person_add_alt_outlined, color: AppTheme.textPrimary),
            tooltip: 'New chat',
            onPressed: () => context.push('/chat/new'),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: AppTheme.textPrimary),
            onSelected: (value) {
              if (value == 'blocked') context.push('/chat/blocked');
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'blocked', child: Text('Blocked users')),
            ],
          ),
        ],
      ),
      body: _checking
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : !_ready
              ? ChatErrorView(
                  message: 'Chat is unavailable right now.',
                  onRetry: _checkReady,
                )
              : Column(
                  children: [
                    _buildSupportBanner(context),
                    Expanded(
                      child: CometChatConversations(
                        onItemTap: _openConversation,
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildSupportBanner(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Material(
        color: AppTheme.tagBg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _openingSupportChat ? null : _openSupportChat,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.tagBorder, width: 1.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.primary,
                  ),
                  child: const Center(
                    child: Icon(Icons.support_agent, color: Colors.white, size: 22),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Chat with Support',
                          style: TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                      Text('Get help directly, start a conversation',
                          style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                    ],
                  ),
                ),
                if (_openingSupportChat)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
                  )
                else
                  const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
