import 'package:flutter/material.dart';
import 'package:cometchat_chat_uikit/cometchat_chat_uikit.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_tokens.dart';

/// Maps this app's [AppTheme]/[DesignTokens] palette onto the CometChat UI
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
/// [context] is only used to resolve [Theme.of(context).brightness] and
/// [DesignTokens.of(context)]; in light mode every field below resolves to
/// the exact literal it did before this function took a `context`, so
/// light-mode rendering is unchanged.
///
/// Brand/accent fields (`primary`, the `*Highlight` fields, and the
/// primary/secondary button triples) are intentionally left brand-fixed:
/// `buttonBackground`/`buttonText`/`buttonIconColor` are the saffron button
/// with white text/icon, which reads correctly against either background by
/// design, and `secondaryButtonBackground`/`secondaryButtonText`/
/// `secondaryButtonIcon` are a self-contained beige pill with dark-brown
/// text chosen for contrast against *its own* background rather than the
/// app's ambient one — neither needs to track `Theme.of(context).brightness`.
CometChatColorPalette buildAppCometChatColorPalette(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final darkColors = DesignTokens.of(context).colors;

  // Dark-palette equivalents for the surface/border/text fields that do
  // need to track brightness. There is no dedicated third/fourth dark
  // background shade, so `background3` reuses `surface` (both the light
  // `beige` and `cardSurface` values serve the same "raised surface" role)
  // and `background4`/`borderLight`/`borderDefault` reuse `divider` (the
  // light `softGray` value backs both the background4 and border roles
  // already — see `AppColorTokens.light.divider == AppTheme.softGray`).
  final background1 = isDark ? darkColors.background : AppTheme.cream;
  final background2 = isDark ? darkColors.surface : AppTheme.cardSurface;
  final background3 = isDark ? darkColors.surface : AppTheme.beige;
  final background4 = isDark ? darkColors.divider : AppTheme.softGray;
  final textPrimary = isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimary;
  final textSecondary =
      isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondary;
  // `textHint` already backs `AppColorTokens.dark.unselectedIconColor` and
  // is verified to clear a 3:1 contrast ratio against the dark
  // background/surface colors, so it is left unchanged for both palettes.
  const textTertiary = AppTheme.textHint;
  final borderLight = isDark ? darkColors.divider : AppTheme.softGray;
  final borderDefault = isDark ? darkColors.divider : AppTheme.softGray;
  // Same rationale as `textTertiary` — already dark-mode-appropriate.
  const borderDark = AppTheme.textHint;

  return CometChatColorPalette(
    primary: AppTheme.primary,
    background1: background1,
    background2: background2,
    background3: background3,
    background4: background4,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    textTertiary: textTertiary,
    textWhite: Colors.white,
    textHighlight: AppTheme.primary,
    borderLight: borderLight,
    borderDefault: borderDefault,
    borderDark: borderDark,
    borderHighlight: AppTheme.primary,
    // Mirror textPrimary/textSecondary (as they did before this function
    // took a context): these icon colors sit directly against
    // background1/background2, so they need the same dark-mode contrast
    // fix or icons would render near-invisible against a dark background.
    iconPrimary: textPrimary,
    iconSecondary: textSecondary,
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

/// Primary text/icon color for the chat feature's own bare `Scaffold`/
/// `AppBar` chrome — i.e. the screens under `lib/features/chat/screens/`
/// that wrap a single CometChat UI Kit widget in their own Material
/// scaffold rather than relying on [ChatThemeScope]'s
/// [buildAppCometChatColorPalette] (which only styles the UI Kit widgets
/// themselves, not the surrounding `Scaffold`/`AppBar`).
///
/// Mirrors the `_appTextPrimary` helper pattern already established in
/// `home_page.dart`/`all_songs_page.dart`: byte-identical to
/// [AppTheme.textPrimary] in light mode, [AppTheme.textPrimaryDark] in dark
/// mode.
Color chatScreenTextPrimary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

/// Secondary/muted text or icon color for the same bare-`Scaffold` chat
/// screens (e.g. [ChatErrorView]'s message/icon). Byte-identical to the
/// caller's own light-mode literal when [light] is passed; resolves to
/// [AppTheme.textSecondaryDark] in dark mode.
Color chatScreenTextSecondary(BuildContext context, {required Color light}) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : light;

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
