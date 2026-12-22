import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/localization_service.dart';
import '../../core/theme/design_tokens.dart';

/// Shows the "Classes are arriving soon" popup.
///
/// Controlled by [AppConstants.kClassesReleased]: when the feature is
/// released this does nothing and returns `false`. Otherwise it shows the
/// dialog and returns `true`. [released] exists only so tests can exercise
/// both states of the flag.
///
/// Callers that guard a tap can use the return value:
/// `if (showClassesComingSoonDialog(context)) return;`
bool showClassesComingSoonDialog(
  BuildContext context, {
  bool released = AppConstants.kClassesReleased,
}) {
  if (released) return false;
  showDialog<void>(
    context: context,
    builder: (_) => const _ClassesComingSoonDialog(),
  );
  return true;
}

class _ClassesComingSoonDialog extends StatelessWidget {
  const _ClassesComingSoonDialog();

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.hourglass_top_rounded, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(context.tr('classes_coming_soon_title'))),
        ],
      ),
      content: Text(context.tr('classes_coming_soon_message')),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.accentFill,
            foregroundColor: colors.onAccent,
          ),
          child: Text(context.tr('classes_coming_soon_ok')),
        ),
      ],
    );
  }
}
