import 'package:flutter/material.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';

/// Maps this app's [AppTheme] palette onto the CometChat UI Kit's own
/// [CometChatColorPalette] theme extension (Requirement 9: CometChat
/// screens must reuse `AppTheme` colors/typography wherever the UI Kit's
/// theming hooks allow it).
///
/// Every stock CometChat UI Kit widget reads its colors via
/// `CometChatThemeHelper.getColorPalette(context)`, which in turn reads
/// `Theme.of(context).extension<CometChatColorPalette>()` — so providing
/// this extension once, for the whole chat route subtree, is enough for
/// every widget used in `lib/features/chat/` (`CometChatConversations`,
/// `CometChatMessageList`, `CometChatMessageHeader`,
/// `CometChatMessageComposer`, `CometChatUsers`, `CometChatGroups`,
/// `CometChatGroupMembers`) to pick it up automatically, with no
/// per-widget styling needed.
CometChatColorPalette buildAppCometChatColorPalette() {
  return CometChatColorPalette(
    primary: AppTheme.primary,
    background1: AppTheme.cream,
    background2: AppTheme.cardSurface,
    background3: AppTheme.beige,
    background4: AppTheme.softGray,
    textPrimary: AppTheme.textPrimary,
    textSecondary: AppTheme.textSecondary,
    textTertiary: AppTheme.textHint,
    textWhite: Colors.white,
    textHighlight: AppTheme.primary,
    borderLight: AppTheme.softGray,
    borderDefault: AppTheme.softGray,
    borderDark: AppTheme.textHint,
    borderHighlight: AppTheme.primary,
    iconPrimary: AppTheme.textPrimary,
    iconSecondary: AppTheme.textSecondary,
    iconHighlight: AppTheme.primary,
    iconWhite: Colors.white,
    buttonBackground: AppTheme.primary,
    buttonText: Colors.white,
    buttonIconColor: Colors.white,
    secondaryButtonBackground: AppTheme.beige,
    secondaryButtonText: AppTheme.textPrimary,
    secondaryButtonIcon: AppTheme.textPrimary,
  );
}

/// Wraps [child] with a [Theme] that merges [buildAppCometChatColorPalette]
/// into the ambient theme's extensions.
///
/// This only affects the subtree under it — it never touches the app's
/// global `MaterialApp.theme` (so no existing screen's `Theme.of(context)`
/// changes), which keeps this additive per the NFR. Applied once per chat
/// route in `router.dart`, exactly where design.md's theming section calls
/// for it ("the chat route subtree").
class ChatThemeScope extends StatelessWidget {
  final Widget child;
  const ChatThemeScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final ambientTheme = Theme.of(context);
    final mergedExtensions = CometChatTheme.mergeThemeExtensions(
      context,
      [buildAppCometChatColorPalette()],
    );
    return Theme(
      data: ambientTheme.copyWith(extensions: mergedExtensions),
      child: child,
    );
  }
}
