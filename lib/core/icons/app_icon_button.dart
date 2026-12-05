import 'package:flutter/material.dart';

import 'icon_system.dart';

/// Icon-only interactive control (button, FAB tap target, or navigation
/// item) built on [AppIcon] that guarantees the rendered control always
/// exposes a non-empty, discoverable semantic label to screen readers
/// (Requirements 3.8, 13.2).
///
/// [AppIcon] by itself only carries a semantic label when either an
/// explicit `semanticLabel` is supplied to it, or the requested [AppIconId]
/// has a registered [IconMapping] (whose constructor already requires a
/// `defaultSemanticLabel`). Composing a bare `IconButton`/[AppIcon] by hand
/// can still silently ship an icon-only control with no label at all — e.g.
/// an [id] with no registry entry and no explicit [semanticLabel]. This
/// should be rare, since every [IconMapping] registered through the
/// Icon_Mapping_Report already carries a `defaultSemanticLabel`, but
/// [AppIconButton] closes the gap for the remaining case: it resolves the
/// effective label the same way [IconRegistry.resolve] does, and fails
/// loudly in debug mode with an [AssertionError] — the standard Dart/Flutter
/// convention, matching [IconMapping]'s own constructor assertion — instead
/// of silently shipping an unlabeled control.
///
/// Use this instead of composing a raw `IconButton`/[AppIcon] pair for any
/// control whose only visible content is an icon.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.id,
    required this.onPressed,
    this.semanticLabel,
    this.selected,
    this.size,
    this.tooltip,
  });

  /// Stable identifier from the Icon_Mapping_Report, e.g. `"nav.home"`.
  final AppIconId id;

  /// Invoked when the control is tapped. `null` disables the control, same
  /// as the standard [IconButton].
  final VoidCallback? onPressed;

  /// Overrides the icon's registered `defaultSemanticLabel`, if supplied
  /// (Requirement 3.8).
  final String? semanticLabel;

  /// The icon's selection state, if it has one. `null` means
  /// state-independent (Requirements 3.6, 3.7).
  final bool? selected;

  /// Requested icon size in logical pixels, forwarded to both the rendered
  /// [AppIcon] and the tap target's `iconSize`.
  final double? size;

  /// Optional visible tooltip shown on long-press/hover, forwarded to the
  /// underlying [IconButton].
  final String? tooltip;

  /// The label that will actually be attached to the rendered control:
  /// [semanticLabel] if supplied, otherwise the registered
  /// [IconMapping.defaultSemanticLabel] for [id].
  String? get _effectiveLabel =>
      semanticLabel ?? IconRegistry.instance.entries[id]?.defaultSemanticLabel;

  @override
  Widget build(BuildContext context) {
    final label = _effectiveLabel;
    assert(
      label != null && label.trim().isNotEmpty && label.length <= 100,
      'AppIconButton("$id") has no usable semantic label. An icon-only '
      'control must expose a non-empty semantic label between 1 and 100 '
      'characters (Requirements 3.8, 13.2). Either pass an explicit '
      'semanticLabel to AppIconButton, or register an IconMapping for '
      '"$id" with a defaultSemanticLabel before using it in an icon-only '
      'control.',
    );

    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      iconSize: size,
      icon: AppIcon(
        id,
        selected: selected,
        size: size,
        semanticLabel: label,
      ),
    );
  }
}
