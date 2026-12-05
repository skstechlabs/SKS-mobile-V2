import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';
import '../theme/chat_theme.dart';

/// Pick a user to start a new 1:1 conversation with — wraps `CometChatUsers`.
class NewChatScreen extends StatelessWidget {
  const NewChatScreen({super.key});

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
        title: Text('New Chat',
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
      ),
      body: CometChatUsers(
        onItemTap: (ctx, user) {
          ctx.push('/chat/conversation', extra: {'user': user});
        },
      ),
    );
  }
}
