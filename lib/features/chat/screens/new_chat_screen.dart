import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';

/// Pick a user to start a new 1:1 conversation with — wraps `CometChatUsers`.
class NewChatScreen extends StatelessWidget {
  const NewChatScreen({super.key});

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
        title: const Text('New Chat',
            style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold)),
      ),
      body: CometChatUsers(
        onItemTap: (ctx, user) {
          ctx.push('/chat/conversation', extra: {'user': user});
        },
      ),
    );
  }
}
