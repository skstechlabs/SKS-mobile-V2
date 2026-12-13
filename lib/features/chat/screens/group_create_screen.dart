import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';
import '../services/chat_service.dart';
import '../theme/chat_theme.dart';

/// Group creation form — name field + `CometChatUsers` multi-select for
/// initial members.
///
/// Uses explicit `CometChat.createGroup` + `CometChat.addMembersToGroup`
/// (via `ChatService.createGroupWithMembers`) with inline retry-on-partial-
/// failure, not `CometChat.createGroupWithMembers` — that SDK method
/// swallows member-add failures internally (confirmed by reading its
/// source), giving the caller no way to detect or retry a partial failure.
class GroupCreateScreen extends StatefulWidget {
  const GroupCreateScreen({super.key});

  @override
  State<GroupCreateScreen> createState() => _GroupCreateScreenState();
}

class _GroupCreateScreenState extends State<GroupCreateScreen> {
  final TextEditingController _nameController = TextEditingController();
  final ChatService _chatService = ChatService();
  List<User> _selectedUsers = [];
  bool _creating = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _createGroup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorMessage = 'Group name is required.');
      return;
    }

    setState(() {
      _creating = true;
      _errorMessage = null;
    });

    final guid = const Uuid().v4();
    final members = _selectedUsers
        .map((u) => GroupMember.fromUid(
              scope: CometChatMemberScope.participant,
              uid: u.uid,
              name: u.name,
            ))
        .toList();

    // CometChatGroupType.private — not public — so membership stays
    // admin/creator-controlled: public groups allow any authenticated user
    // to self-join a known GUID, and a kicked (not banned) member could
    // simply rejoin, undermining the admin-controlled membership model
    // required by Requirement 8.
    final result = await _chatService.createGroupWithMembers(
      group: Group(guid: guid, name: name, type: CometChatGroupType.private),
      initialMembers: members,
    );

    if (!mounted) return;

    if (result.group == null) {
      setState(() {
        _creating = false;
        _errorMessage = result.error?.message ??
            'Could not create the group. Please try again.';
      });
      return;
    }

    if (result.unaddedMembers.isNotEmpty) {
      // Group was created but some members could not be added after retries.
      // Surface this but still navigate — the user can retry from the
      // group's own member-management screen (group_info_screen.dart).
      setState(() => _creating = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: _snackContent(
            Icons.warning_amber_rounded,
            DesignTokens.of(context).colors.warning,
            'Group created, but ${result.unaddedMembers.length} member(s) '
                'could not be added. You can retry from the group\'s member '
                'list.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      context.pushReplacement('/chat/conversation',
          extra: {'group': result.group});
      return;
    }

    setState(() => _creating = false);
    context
        .pushReplacement('/chat/conversation', extra: {'group': result.group});
  }

  /// A snackbar's content row.
  ///
  /// These used to paint their own saffron plate under the themed
  /// `snackBarTheme` content color. They now take the themed plate and
  /// carry their severity in a leading [icon] tinted with the matching
  /// status token.
  Widget _snackContent(IconData icon, Color tint, String message) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: tint),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final Color backgroundColor = colors.background;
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
        title: Text('Create Group',
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: 'Group name',
                    filled: true,
                    fillColor: colors.inputFillColor,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(_errorMessage!,
                      style: TextStyle(color: colors.error, fontSize: 13)),
                ],
                const SizedBox(height: 12),
                Text('Add members (optional)',
                    style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
          Expanded(
            child: CometChatUsers(
              selectionMode: SelectionMode.multiple,
              onSelection: (selected, context) {
                setState(() => _selectedUsers = selected ?? []);
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _creating ? null : _createGroup,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.accentFill,
                    foregroundColor: colors.onAccent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _creating
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              color: colors.onAccent, strokeWidth: 2.5),
                        )
                      : Text('Create group',
                          style: TextStyle(
                              color: colors.onAccent,
                              fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
