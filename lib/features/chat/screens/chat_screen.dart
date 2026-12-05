import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_tokens.dart';
import '../theme/chat_theme.dart';

/// 1:1 or group chat screen — exactly one of [user]/[group] must be set.
/// Composed from stock UI Kit widgets (header + message list + composer),
/// matching this app's "don't replace the UI Kit's own navigation/behavior
/// where avoidable" convention.
class ChatScreen extends StatelessWidget {
  final User? user;
  final Group? group;

  const ChatScreen({super.key, this.user, this.group});

  Future<void> _blockUser(BuildContext context, User target) async {
    await CometChat.blockUser(
      [target.uid],
      onSuccess: (_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${target.name} blocked'),
            backgroundColor: AppTheme.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
        context.pop();
      },
      onError: (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text('Could not block ${target.name}: ${e.message ?? e.code}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = DesignTokens.of(context).colors.background;
    final textColor = chatScreenTextPrimary(context);
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: CometChatMessageHeader(
        user: user,
        group: group,
        onBack: () => context.pop(),
        trailingView: (headerUser, headerGroup, ctx) => [
          if (headerGroup != null)
            IconButton(
              icon: Icon(Icons.info_outline, color: textColor),
              tooltip: 'Group info',
              onPressed: () =>
                  ctx.push('/chat/group-info', extra: {'group': headerGroup}),
            ),
          if (headerUser != null)
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: textColor),
              onSelected: (value) {
                if (value == 'block') _blockUser(ctx, headerUser);
                if (value == 'blocked_list') ctx.push('/chat/blocked');
              },
              itemBuilder: (menuCtx) => [
                const PopupMenuItem(value: 'block', child: Text('Block user')),
                const PopupMenuItem(
                    value: 'blocked_list', child: Text('Blocked users')),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: CometChatMessageList(
              user: user,
              group: group,
            ),
          ),
          CometChatMessageComposer(
            user: user,
            group: group,
          ),
        ],
      ),
    );
  }
}
