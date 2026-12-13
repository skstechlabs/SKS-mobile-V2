import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';
import '../theme/chat_theme.dart';
import '../widgets/chat_error_view.dart';

/// Self-service block/unblock list (Requirement 8's "any authorized actor
/// can block/unblock a CometChat user"). Not a UI Kit widget — no ready-made
/// "blocked users" screen ships with the UI Kit — built directly on
/// `BlockedUsersRequest`/`CometChat.unblockUser`.
///
/// Reachable only from inside the chat feature (conversations overflow
/// menu), per the design doc's file-scope reconciliation — not from
/// `profile_screen.dart`.
class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  List<User> _blockedUsers = [];
  bool _loading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    final request = BlockedUsersRequestBuilder().setLimit(100).build();
    await request.fetchNext(
      onSuccess: (users) {
        if (!mounted) return;
        setState(() {
          _blockedUsers = users;
          _loading = false;
        });
      },
      onError: (e) {
        if (!mounted) return;
        setState(() {
          _errorMessage = e.message ?? 'Could not load blocked users.';
          _loading = false;
        });
      },
    );
  }

  /// A snackbar's content row.
  ///
  /// These used to paint their own saffron/red plate under the themed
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

  Future<void> _unblock(User user) async {
    await CometChat.unblockUser(
      [user.uid],
      onSuccess: (_) {
        if (!mounted) return;
        setState(() => _blockedUsers.removeWhere((u) => u.uid == user.uid));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.check_circle_outline,
              DesignTokens.of(context).colors.success,
              '${user.name} unblocked',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
      onError: (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: _snackContent(
              Icons.error_outline,
              DesignTokens.of(context).colors.error,
              'Could not unblock ${user.name}: ${e.message ?? e.code}',
            ),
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
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
        title: Text('Blocked Users',
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
      ),
      body: _loading
          ? Center(
              child: CircularProgressIndicator(
                color: DesignTokens.of(context).colors.primary,
              ),
            )
          : _errorMessage != null
              ? ChatErrorView(message: _errorMessage!, onRetry: _load)
              : _blockedUsers.isEmpty
                  ? const Center(child: Text('No blocked users.'))
                  : ListView.builder(
                      itemCount: _blockedUsers.length,
                      itemBuilder: (context, index) {
                        final user = _blockedUsers[index];
                        return ListTile(
                          title: Text(user.name),
                          subtitle: Text(user.uid),
                          trailing: TextButton(
                            onPressed: () => _unblock(user),
                            child: const Text('Unblock'),
                          ),
                        );
                      },
                    ),
    );
  }
}
