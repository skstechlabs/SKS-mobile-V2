import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';
import '../services/chat_service.dart';

/// Adds members to an *already-existing* group — closes the gap where
/// `GroupCreateScreen`'s `CometChatUsers` picker only lets you add members
/// at creation time. Mirrors that screen's picker + retry-on-partial-
/// failure pattern via `ChatService.addExistingGroupMembers`.
class AddGroupMembersScreen extends StatefulWidget {
  final Group group;

  const AddGroupMembersScreen({super.key, required this.group});

  @override
  State<AddGroupMembersScreen> createState() => _AddGroupMembersScreenState();
}

class _AddGroupMembersScreenState extends State<AddGroupMembersScreen> {
  final ChatService _chatService = ChatService();
  List<User> _selectedUsers = [];
  bool _adding = false;
  String? _errorMessage;

  Future<void> _addMembers() async {
    if (_selectedUsers.isEmpty) {
      setState(() => _errorMessage = 'Select at least one person to add.');
      return;
    }
    setState(() {
      _adding = true;
      _errorMessage = null;
    });

    final members = _selectedUsers
        .map((u) => GroupMember.fromUid(
              scope: CometChatMemberScope.participant,
              uid: u.uid,
              name: u.name,
            ))
        .toList();

    final result = await _chatService.addExistingGroupMembers(
      guid: widget.group.guid,
      members: members,
    );

    if (!mounted) return;
    setState(() => _adding = false);

    if (result.isFullSuccess) {
      context.pop();
      return;
    }

    if (result.unaddedMembers.length == members.length) {
      // Nothing was added — treat as a hard failure, let the user retry.
      setState(() {
        _errorMessage =
            result.error?.message ?? 'Could not add members. Please try again.';
      });
      return;
    }

    // Partial success — some were added, tell the user and go back.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '${members.length - result.unaddedMembers.length} of ${members.length} member(s) added. The rest could not be added — try again from here.'),
        backgroundColor: AppTheme.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
    context.pop();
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
        title: const Text('Add Members',
            style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 13)),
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
                  onPressed: _adding ? null : _addMembers,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _adding
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                      : const Text('Add',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
