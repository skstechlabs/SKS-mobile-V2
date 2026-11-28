import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';

/// Group member management — wraps `CometChatGroupMembers`.
///
/// Kick/ban/promote actions happen via the widget's own built-in long-press
/// menu, gated by the viewing member's own CometChat group scope and
/// enforced server-side by CometChat (Requirement 8) — no app-level role
/// system is layered on top.
class GroupInfoScreen extends StatelessWidget {
  final Group group;

  const GroupInfoScreen({super.key, required this.group});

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
        title: Text(group.name,
            style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_1_outlined, color: AppTheme.textPrimary),
            tooltip: 'Add members',
            onPressed: () => context.push('/chat/group-info/add-members', extra: {'group': group}),
          ),
        ],
      ),
      body: CometChatGroupMembers(group: group),
    );
  }
}
