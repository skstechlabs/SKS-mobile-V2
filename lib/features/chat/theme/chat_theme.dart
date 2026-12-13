import 'package:flutter/material.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/design_tokens.dart';

/// Maps this app's [DesignTokens] palette onto the CometChat UI
/// Kit's own [CometChatColorPalette] theme extension (Requirement 9: CometChat
/// screens must reuse `AppTheme` colors/typography wherever the UI Kit's
/// theming hooks allow it; Requirement 14.7: every modernized screen —
/// including the chat route subtree — must render correctly in both light
/// and dark Design_Tokens palettes).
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
///
/// Every field is a PURE token lookup — the light/dark pair lives in
/// `AppColorTokens`, where the contrast matrix measures it, so no
/// brightness branch survives in this file. The UI Kit's three background
/// shades map onto the app's elevation ladder
/// (`background` -> `surface` -> `surfaceElevated`), its border roles onto
/// `divider` (decorative hairlines) and `outline` (anything a user must see
/// to operate), and its text roles onto `onSurface`/`onSurfaceMuted`.
///
/// The button triples are bound pairs rather than brand-fixed literals:
/// a filled accent plate takes `accentFill` + `onAccent`, and the
/// secondary pill takes `parchment` + `onParchment`, so a plate can never
/// end up carrying a foreground that flips while it does not.
CometChatColorPalette buildAppCometChatColorPalette(BuildContext context) {
  final AppColorTokens colors = DesignTokens.of(context).colors;

  return CometChatColorPalette(
    primary: colors.primary,
    background1: colors.background,
    background2: colors.surface,
    background3: colors.surfaceElevated,
    background4: colors.divider,
    textPrimary: colors.onSurface,
    textSecondary: colors.onSurfaceMuted,
    textTertiary: colors.onSurfaceMuted,
    textWhite: colors.onAccent,
    textHighlight: colors.accentText,
    borderLight: colors.divider,
    borderDefault: colors.divider,
    borderDark: colors.outline,
    borderHighlight: colors.primary,
    // These icon colors sit directly against background1/background2, so
    // they take the same on-surface roles as the text.
    iconPrimary: colors.onSurface,
    iconSecondary: colors.onSurfaceMuted,
    iconHighlight: colors.primary,
    iconWhite: colors.onAccent,
    buttonBackground: colors.accentFill,
    buttonText: colors.onAccent,
    buttonIconColor: colors.onAccent,
    secondaryButtonBackground: colors.parchment,
    secondaryButtonText: colors.onParchment,
    secondaryButtonIcon: colors.onParchment,
  );
}

/// Primary text/icon color for the chat feature's own bare `Scaffold`/
/// `AppBar` chrome — i.e. the screens under `lib/features/chat/screens/`
/// that wrap a single CometChat UI Kit widget in their own Material
/// scaffold rather than relying on [ChatThemeScope]'s
/// [buildAppCometChatColorPalette] (which only styles the UI Kit widgets
/// themselves, not the surrounding `Scaffold`/`AppBar`).
///
/// A pure token lookup, like every other color in this file.
Color chatScreenTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

/// Secondary/muted text or icon color for the same bare-`Scaffold` chat
/// screens (e.g. [ChatErrorView]'s message/icon).
///
/// [light] is the grey literal the call site used to pass and is ignored;
/// the color is `onSurfaceMuted` in both themes. The parameter stays so
/// those call sites keep compiling until they read the token directly.
Color chatScreenTextSecondary(BuildContext context, {required Color light}) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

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
      [buildAppCometChatColorPalette(context)],
    );
    return Theme(
      data: ambientTheme.copyWith(extensions: mergedExtensions),
      child: child,
    );
  }
}
