import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';
import '../theme/chat_theme.dart';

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
        title: Text(group.name,
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
      ),
      body: CometChatGroupMembers(group: group),
    );
  }
}
