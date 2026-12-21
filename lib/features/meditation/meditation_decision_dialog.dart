import 'package:flutter/material.dart';

import '../../core/services/localization_service.dart';
import '../../core/theme/design_tokens.dart';
import 'meditation_session_controller.dart';

/// The post-session dialogs.
///
/// All three are non-dismissible in both directions — `barrierDismissible:
/// false` on the `showDialog` call **and** a `PopScope(canPop: false)` around
/// the `AlertDialog` so Android's back gesture cannot drop them either. A tap
/// outside must never cost the user a finished session.

/// Formats a duration the same way the timer page does.
String _formatDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final secs = seconds % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:'
      '${secs.toString().padLeft(2, '0')}';
}

/// Save / Discard, shown to a logged-in user after a session ends.
///
/// Save keeps the dialog open until the POST actually succeeds: the button
/// disables with a spinner while in flight (the double-submit guard) and a
/// failure leaves the session intact with an inline retry line.
class MeditationDecisionDialog extends StatefulWidget {
  final SessionResult result;

  const MeditationDecisionDialog({super.key, required this.result});

  @override
  State<MeditationDecisionDialog> createState() =>
      _MeditationDecisionDialogState();
}

class _MeditationDecisionDialogState extends State<MeditationDecisionDialog> {
  final MeditationSessionController _controller = MeditationSessionController();
  bool _saving = false;
  bool _failed = false;

  Future<void> _onDiscard() async {
    await _controller.discard();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _onSave() async {
    final notes = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const MeditationJournalDialog(),
    );
    if (!mounted || notes == null) return; // journal dismissed → stay open

    setState(() {
      _saving = true;
      _failed = false;
    });
    final ok = await _controller.save(notes: notes);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final completed = widget.result.completed;
    final durationText = _formatDuration(widget.result.durationSeconds);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, __) {},
      child: AlertDialog(
        title: Row(
          children: [
            Icon(completed ? Icons.check_circle : Icons.stop_circle,
                color: completed ? colors.success : colors.primary),
            const SizedBox(width: 12),
            Expanded(
                child: Text(
                    completed ? 'Meditation Complete! 🎉' : 'End Meditation?')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('You meditated for $durationText.\n'
                'Would you like to save this session?'),
            if (_failed) ...[
              const SizedBox(height: 12),
              Text(
                context.tr('meditation_save_failed'),
                style: TextStyle(color: colors.warning, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                context.tr('meditation_save_retry'),
                style: TextStyle(color: colors.onSurfaceMuted, fontSize: 13),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _onDiscard,
            child: Text(context.tr('discard')),
          ),
          ElevatedButton(
            onPressed: _saving ? null : _onSave,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.accentFill,
              foregroundColor: colors.onAccent,
            ),
            child: _saving
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: colors.onAccent),
                  )
                : Text(context.tr('save')),
          ),
        ],
      ),
    );
  }
}

/// Shown to a guest after a session ends: Skip discards, Login leaves the
/// session pending so the decision is re-offered on the next page entry.
class MeditationGuestDialog extends StatelessWidget {
  final SessionResult result;
  final VoidCallback onLogin;

  const MeditationGuestDialog({
    super.key,
    required this.result,
    required this.onLogin,
  });

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final completed = result.completed;
    final durationText = _formatDuration(result.durationSeconds);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, __) {},
      child: AlertDialog(
        title: Row(
          children: [
            Icon(completed ? Icons.check_circle : Icons.info_outline,
                color: completed ? colors.success : colors.primary),
            const SizedBox(width: 12),
            Expanded(
                child: Text(
                    completed ? 'Meditation Complete! 🎉' : 'End Meditation?')),
          ],
        ),
        content: Text(
          'You meditated for $durationText.\n\n'
          'Login to save your sessions and track your progress.',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await MeditationSessionController().discard();
              if (context.mounted) Navigator.pop(context);
            },
            child: Text(context.tr('skip')),
          ),
          ElevatedButton(
            onPressed: () {
              // The session stays in awaitingDecision; the timer page re-offers
              // it (as Save/Discard) once the user is authenticated.
              Navigator.pop(context);
              onLogin();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.accentFill,
              foregroundColor: colors.onAccent,
            ),
            child: Text(context.tr('login')),
          ),
        ],
      ),
    );
  }
}

/// The optional journal note collected before a save. Owns and disposes its
/// own [TextEditingController] — the previous inline version created one in
/// the dialog builder and leaked it on every rebuild.
class MeditationJournalDialog extends StatefulWidget {
  const MeditationJournalDialog({super.key});

  @override
  State<MeditationJournalDialog> createState() =>
      _MeditationJournalDialogState();
}

class _MeditationJournalDialogState extends State<MeditationJournalDialog> {
  final TextEditingController _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, __) {},
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.edit_note, color: colors.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(context.tr('your_experiences'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('meditation_experience_prompt'),
              style: TextStyle(fontSize: 14, color: colors.onSurfaceMuted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              maxLines: 4,
              maxLength: 500,
              decoration: InputDecoration(
                hintText: context.tr('meditation_experience_hint'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: colors.primary, width: 2),
                ),
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(context.tr('skip')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, _notes.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.accentFill,
              foregroundColor: colors.onAccent,
            ),
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
  }
}
