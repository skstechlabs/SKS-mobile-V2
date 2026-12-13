import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';
import '../services/chat_service.dart';
import '../theme/chat_theme.dart';
import '../widgets/chat_error_view.dart';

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

  Future<void> _checkReady() async {
    setState(() => _checking = true);
    final ok = await ChatService().init();
    if (!mounted) return;
    setState(() {
      _ready = ok;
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

  @override
  Widget build(BuildContext context) {
    final backgroundColor = DesignTokens.of(context).colors.background;
    final textColor = chatScreenTextPrimary(context);
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
        title: Text('Chats',
            style:
                TextStyle(color: textColor, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(Icons.group_outlined, color: textColor),
            tooltip: 'Groups',
            onPressed: () => context.push('/chat/groups'),
          ),
          IconButton(
            icon: Icon(Icons.person_add_alt_outlined, color: textColor),
            tooltip: 'New chat',
            onPressed: () => context.push('/chat/new'),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: textColor),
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
          ? Center(
              child: CircularProgressIndicator(
                color: DesignTokens.of(context).colors.primary,
              ),
            )
          : !_ready
              ? ChatErrorView(
                  message: 'Chat is unavailable right now.',
                  onRetry: _checkReady,
                )
              : CometChatConversations(
                  onItemTap: _openConversation,
                ),
    );
  }
}
