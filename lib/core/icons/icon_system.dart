import 'package:flutter/material.dart';

import 'icon_mapping.dart';
import 'icon_registry.dart';

export 'app_icon_button.dart' show AppIconButton;
export 'icon_mapping.dart'
    show AppIconId, IconLibrary, IconMapping, IconSizeException, ResolvedIconSelection;
export 'icon_registry.dart' show IconRegistry;

/// One centralized entry point for every vector icon in the app
/// (Requirement 3.1) — every migrated call site should import only this file
/// and reference icons by their [AppIconId], never by raster asset path or
/// raw `IconData`.
///
/// Resolution (which library/icon renders, fallback order, size clamping,
/// selection color) is delegated to [IconRegistry.instance]; see
/// `icon_registry.dart` for what is and is not implemented yet.
///
/// For an icon-only button, FAB, or navigation item — i.e. any interactive
/// control whose only visible content is an icon — prefer `AppIconButton`
/// (`app_icon_button.dart`) over composing a bare `IconButton`/[AppIcon] by
/// hand. [AppIcon] alone only carries a semantic label when a
/// `semanticLabel` or matching [IconMapping] is present; `AppIconButton`
/// additionally guarantees that label is non-empty before rendering
/// (Requirements 3.8, 13.2).
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.id, {
    super.key,
    this.selected,
    this.size,
    this.semanticLabel,
    this.color,
  });

  /// Stable identifier from the Icon_Mapping_Report, e.g. `"nav.home"`.
  final AppIconId id;

  /// The icon's selection state, if it has one. `null` means
  /// state-independent (Requirements 3.6, 3.7).
  final bool? selected;

  /// Requested rendering size in logical pixels. Defaults to the
  /// Icon_System's standard size (20-24lp); clamping to that range is
  /// implemented in task 9.4.
  final double? size;

  /// Semantic label describing the control's action. Required by lint rule
  /// when `this` is the sole content of an icon-only control
  /// (Requirement 3.8).
  final String? semanticLabel;

  /// Explicit color override, bypassing the normal Design_Tokens
  /// selected/unselected color resolution. Only for a one-off case where an
  /// icon sits on a fixed-color surface (e.g. a solid badge) and must stay
  /// legible regardless of selection state — most call sites should leave
  /// this `null` and let the token-based color apply.
  final Color? color;

  @override
  Widget build(BuildContext context) => IconRegistry.instance.resolve(
        id,
        context: context,
        selected: selected,
        size: size,
        semanticLabel: semanticLabel,
        color: color,
      );
}
