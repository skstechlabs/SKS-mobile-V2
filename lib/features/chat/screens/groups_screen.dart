import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';

/// "Your groups" list — wraps `CometChatGroups`.
class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key});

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
        title: const Text('Groups',
            style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: AppTheme.textPrimary),
            tooltip: 'Create group',
            onPressed: () => context.push('/chat/groups/create'),
          ),
        ],
      ),
      body: CometChatGroups(
        onItemTap: (ctx, group) {
          ctx.push('/chat/conversation', extra: {'group': group});
        },
      ),
    );
  }
}
