// The one place a token is registered as either a FOREGROUND (with the
// backgrounds it is legal on and the WCAG floor that applies) or as exempt
// from being a foreground (with the reason).
//
// `dark_mode_contrast_test.dart` and `design_tokens_contrast_property_test
// .dart` both generate their pair tables from this file and both assert
// that it covers `AppColorTokens.tokenMap` exactly — so a token added to
// the contract without a contrast row, or without a stated reason for not
// needing one, fails those tests rather than slipping through unmeasured.

import 'package:flutter/material.dart';

import 'package:spiritual_app/core/theme/design_tokens.dart';

/// WCAG AA thresholds (Requirement 13.3).
const double normalTextThreshold = 4.5;
const double iconOrLargeTextThreshold = 3.0;

/// A foreground token and one background it renders on.
class TokenPair {
  const TokenPair(
    this.description,
    this.foreground,
    this.background,
    this.threshold,
  );

  final String description;
  final Color foreground;
  final Color background;
  final double threshold;
}

/// How a foreground token is measured: the backgrounds it may legally
/// appear on, and the floor that applies to it.
class _ForegroundRole {
  const _ForegroundRole(this.backgrounds, this.threshold);

  /// Background token names, resolved against the same palette.
  final List<String> backgrounds;
  final double threshold;
}

/// Every token that carries content, with the backgrounds it is paired
/// with. Backgrounds are named rather than resolved so the same table reads
/// against either palette.
const Map<String, _ForegroundRole> _foregroundRoles =
    <String, _ForegroundRole>{
  // Text.
  'onBackground': _ForegroundRole(<String>['background'], normalTextThreshold),
  'onSurface': _ForegroundRole(
      <String>['surface', 'surfaceElevated', 'inputFillColor'],
      normalTextThreshold),
  'onSurfaceMuted': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated', 'inputFillColor'],
      normalTextThreshold),
  'onParchment': _ForegroundRole(<String>['parchment'], normalTextThreshold),
  'onParchmentMuted':
      _ForegroundRole(<String>['parchment'], normalTextThreshold),
  'accentText': _ForegroundRole(
      <String>[
        'background',
        'surface',
        'surfaceElevated',
        'parchment',
        'inputFillColor',
      ],
      normalTextThreshold),
  'secondaryText': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated', 'inputFillColor'],
      normalTextThreshold),
  // Status text/glyphs.
  'success': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated', 'parchment'],
      normalTextThreshold),
  'warning': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated', 'parchment'],
      normalTextThreshold),
  'error': _ForegroundRole(
      <String>[
        'background',
        'surface',
        'surfaceElevated',
        'parchment',
        'inputFillColor',
      ],
      normalTextThreshold),
  // Bound on-colors: each is legal on exactly one plate.
  'onAccent': _ForegroundRole(<String>['accentFill'], normalTextThreshold),
  'onBadge': _ForegroundRole(<String>['badge'], normalTextThreshold),
  'onInverseSurface':
      _ForegroundRole(<String>['inverseSurface'], normalTextThreshold),
  // Icons, strokes and anything that identifies a control.
  'primary': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated', 'parchment'],
      iconOrLargeTextThreshold),
  'selectedIconColor': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated'],
      iconOrLargeTextThreshold),
  'unselectedIconColor': _ForegroundRole(
      <String>['background', 'surface', 'surfaceElevated'],
      iconOrLargeTextThreshold),
  'outline': _ForegroundRole(
      <String>[
        'background',
        'surface',
        'surfaceElevated',
        'parchment',
        'inputFillColor',
      ],
      iconOrLargeTextThreshold),
};

/// Tokens that are never a content foreground, each with the reason it
/// needs no pair row. `token_contrast_matrix_test.dart` still measures the
/// decorative ones; they are simply not held to a floor.
const Map<String, String> foregroundExemptions = <String, String>{
  'background': 'a canvas, measured as a background',
  'surface': 'a surface, measured as a background',
  'surfaceElevated': 'a surface, measured as a background',
  'parchment': 'a fixed panel, measured as a background',
  'inputFillColor': 'a field fill, measured as a background',
  'accentFill': 'a fill; its bound foreground is onAccent',
  'badge': 'a plate; its bound foreground is onBadge',
  'inverseSurface': 'a plate; its bound foreground is onInverseSurface',
  'mediaControlPlate': 'a plate; its bound glyph is onMediaControl',
  'parchmentBorder': 'decorative panel border (WCAG 1.4.11)',
  'divider': 'decorative hairline between list rows (WCAG 1.4.11)',
  'secondary': 'decorative gold rules and gradients; secondaryText is the '
      'text role',
  'accentGradientStops': 'a fill; its bound foreground is onAccent, '
      'measured against the worst-case stop in the matrix test',
  'scrim': 'an alpha layer over media, measured composited in the matrix '
      'test',
  'shadowColor': 'a shadow, never a content color',
  'mediaDimArtwork': 'a BlendMode.modulate multiplier, measured as a '
      'composite in the matrix test',
  'mediaDimPhoto': 'a BlendMode.modulate multiplier, measured as a '
      'composite in the matrix test',
  'onMediaControl': 'measured against its composited plate in the matrix '
      'test, since the plate is translucent over a photo',
  'thumbnailPlaceholderBase': 'an HSL base rotated per video, behind an '
      'image; decorative',
};

/// Resolves a token name to its value in [colors].
Color _resolve(AppColorTokens colors, String name) {
  final Object? value = colors.tokenMap[name];
  if (value is Color) return value;
  throw ArgumentError('token "$name" is not a Color in this palette');
}

/// Every foreground/background pair for one palette, generated from the
/// token list.
List<TokenPair> pairsFor(String paletteName, AppColorTokens colors) {
  final List<TokenPair> pairs = <TokenPair>[];
  _foregroundRoles.forEach((String foreground, _ForegroundRole role) {
    for (final String background in role.backgrounds) {
      pairs.add(
        TokenPair(
          '$paletteName $foreground vs $background',
          _resolve(colors, foreground),
          _resolve(colors, background),
          role.threshold,
        ),
      );
    }
  });
  return pairs;
}

/// The token names this file registers, as foregrounds or as exemptions.
Set<String> get registeredTokens =>
    <String>{..._foregroundRoles.keys, ...foregroundExemptions.keys};
