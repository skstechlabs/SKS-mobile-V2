import 'package:flutter/material.dart';
import '../../../core/theme/design_tokens.dart';

/// Inline error + retry view, matching the convention used by
/// `events_page.dart` elsewhere in this app (no crashes, no dialogs —
/// just an icon, a message, and a retry button).
class ChatErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const ChatErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              size: 64,
              color: colors.unselectedIconColor,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(
                fontSize: 16,
                color: colors.onSurfaceMuted,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accentFill,
                foregroundColor: colors.onAccent,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
