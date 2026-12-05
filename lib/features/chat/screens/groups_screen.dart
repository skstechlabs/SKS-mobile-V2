import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';
import '../theme/chat_theme.dart';

/// "Your groups" list — wraps `CometChatGroups`.
class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key});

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
        title: Text('Groups',
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(Icons.add, color: textColor),
            tooltip: 'Create group',
            onPressed: () => context.push('/chat/groups/create'),
          ),
        ],
      ),
      body: CometChatGroups(
        // joinedOnly: true — without it this widget lists every public
        // group in the CometChat app, not just the ones this user has
        // actually joined, contradicting this screen's "your groups" doc
        // comment and letting any user discover/browse groups they were
        // never added to.
        groupsRequestBuilder: GroupsRequestBuilder()..setJoinedOnly(true),
        onItemTap: (ctx, group) {
          ctx.push('/chat/conversation', extra: {'group': group});
        },
      ),
    );
  }
}
