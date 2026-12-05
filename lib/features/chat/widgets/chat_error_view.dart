import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../theme/chat_theme.dart';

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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              size: 64,
              color: chatScreenTextSecondary(context, light: Colors.grey[400]!),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(
                fontSize: 16,
                color: chatScreenTextSecondary(context, light: Colors.grey[600]!),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
