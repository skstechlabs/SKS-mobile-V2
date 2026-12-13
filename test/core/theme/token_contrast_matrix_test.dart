// The contract's contrast matrix: every foreground/background pair the
// token set forms, computed with `contrast_ratio.dart` and asserted against
// the threshold that applies to it.
//
// Source of the rows and of every expected ratio:
// `.agents/tasks/dark-theme-overhaul/design.md` (revision 4) — the four
// contrast tables ("Content on surfaces", "Parchment panel", "Accent, brand,
// and content on accent", "Lines, icons, status"), the three elevation
// steps, the scrim rows against the three stated worst-case image pixels,
// the `mediaDim` rows, the media-control rows, the accent-tint rows at the
// 0.10 cap, and the two rows re-asserted under their `ColorScheme` names.
//
// Each row carries BOTH the WCAG target and the ratio design.md states, and
// both are asserted: the target is the requirement, and the stated ratio is
// the measurement the design was approved on, so a token hex that drifts
// while still clearing its floor fails here rather than silently rewriting
// the design's figures. Composited rows (scrim over an image pixel, an
// accent tint over a surface) are asserted against their target only — the
// compositing arithmetic rounds per channel, so a stated two-decimal figure
// is not a stable expectation there. Which rows are which is visible in the
// dump: a composited row's "stated" cell reads `—`.
//
// WCAG targets: 4.5:1 for body text; 3:1 for large text (>=18.66px bold /
// >=24px regular) and for non-text UI that identifies a control. Rows
// marked `decor` are exempt under WCAG 1.4.11 — decorative hairlines, brand
// gradients carrying no content, and surface-to-surface elevation steps —
// and are recorded with their measured ratio but no floor.
//
// The test also writes the whole computed matrix, and its row count, to
// `.agents/tasks/dark-theme-overhaul/contrast-dump.md`. The count is
// written by the test rather than stated in prose so the two cannot
// disagree.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

const double _bodyText = 4.5;
const double _largeTextOrControl = 3.0;

/// Tolerance on a stated two-decimal ratio.
const double _statedTolerance = 0.005;

/// design.md's three stated worst-case underlying image pixels: a blown
/// highlight, a bright warm region, and a mid-tone.
const Color _blownHighlight = Color(0xFFFFFFFF);
const Color _brightWarm = Color(0xFFC8C2BA);
const Color _midTone = Color(0xFF767270);

/// The accent-tint alpha cap: any accent tint, text-bearing or not.
const double _tintCap = 0.10;

/// `BlendMode.modulate`: multiply every channel. [dim] of `null` (the light
/// palette) leaves [base] untouched.
Color _modulate(Color base, Color? dim) {
  if (dim == null) return base;
  return Color.fromARGB(
    255,
    (base.r * dim.r * 255).round(),
    (base.g * dim.g * 255).round(),
    (base.b * dim.b * 255).round(),
  );
}

/// An accent tint at the cap, over [over].
Color _tint(AppColorTokens colors, Color over) =>
    Color.alphaBlend(colors.primary.withValues(alpha: _tintCap), over);

/// One row of the matrix: a foreground and a background, each resolved from
/// the palette being measured, so the row holds in both themes by
/// construction.
class _Row {
  const _Row({
    required this.group,
    required this.foreground,
    required this.background,
    required this.resolveForeground,
    required this.resolveBackground,
    this.target,
    this.statedLight,
    this.statedDark,
  });

  final String group;
  final String foreground;
  final String background;
  final Color Function(AppColorTokens) resolveForeground;
  final Color Function(AppColorTokens) resolveBackground;

  /// `null` for a `decor` row: measured and recorded, but exempt.
  final double? target;

  /// The ratio design.md states for this row, or `null` where compositing
  /// makes a two-decimal expectation unstable.
  final double? statedLight;
  final double? statedDark;

  double ratioFor(AppColorTokens colors) =>
      contrastRatio(resolveForeground(colors), resolveBackground(colors));

  double? statedFor(Brightness brightness) =>
      brightness == Brightness.dark ? statedDark : statedLight;

  String get label => '$foreground on $background';
}

/// Shorthand for the common case: both sides are plain token reads.
_Row _row(
  String group,
  String foreground,
  Color Function(AppColorTokens) resolveForeground,
  String background,
  Color Function(AppColorTokens) resolveBackground, {
  double? target,
  double? light,
  double? dark,
}) =>
    _Row(
      group: group,
      foreground: foreground,
      background: background,
      resolveForeground: resolveForeground,
      resolveBackground: resolveBackground,
      target: target,
      statedLight: light,
      statedDark: dark,
    );

final List<_Row> _matrix = <_Row>[
  // ── Content on surfaces ────────────────────────────────────────────────
  _row('Content', 'onBackground', (c) => c.onBackground, 'background',
      (c) => c.background, target: _bodyText, light: 16.22, dark: 14.61),
  _row('Content', 'onSurface', (c) => c.onSurface, 'surface',
      (c) => c.surface, target: _bodyText, light: 16.86, dark: 13.54),
  _row('Content', 'onSurface', (c) => c.onSurface, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 15.02, dark: 12.46),
  _row('Content', 'onSurface', (c) => c.onSurface, 'inputFillColor',
      (c) => c.inputFillColor, target: _bodyText, light: 15.73, dark: 13.97),
  _row('Content', 'onSurfaceMuted', (c) => c.onSurfaceMuted, 'background',
      (c) => c.background, target: _bodyText, light: 6.26, dark: 7.60),
  _row('Content', 'onSurfaceMuted', (c) => c.onSurfaceMuted, 'surface',
      (c) => c.surface, target: _bodyText, light: 6.51, dark: 7.04),
  _row('Content', 'onSurfaceMuted', (c) => c.onSurfaceMuted, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 5.80, dark: 6.48),
  _row('Content', 'onSurfaceMuted', (c) => c.onSurfaceMuted, 'inputFillColor',
      (c) => c.inputFillColor, target: _bodyText, light: 6.08, dark: 7.27),
  // The three rows below exist because a filled field is a TEXT background:
  // `errorText`, accent labels and gold labels all render on it.
  _row('Content', 'error', (c) => c.error, 'inputFillColor',
      (c) => c.inputFillColor, target: _bodyText, light: 5.25, dark: 7.42),
  _row('Content', 'accentText', (c) => c.accentText, 'inputFillColor',
      (c) => c.inputFillColor, target: _bodyText, light: 4.85, dark: 8.90),
  _row('Content', 'secondaryText', (c) => c.secondaryText, 'inputFillColor',
      (c) => c.inputFillColor, target: _bodyText, light: 5.02, dark: 8.88),

  // ── Parchment panel (the defect class, closed) ──────────────────────────
  _row('Parchment', 'onParchment', (c) => c.onParchment, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 15.45, dark: 11.88),
  _row('Parchment', 'onParchmentMuted', (c) => c.onParchmentMuted, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 5.97, dark: 7.44),
  _row('Parchment', 'accentText', (c) => c.accentText, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 4.76, dark: 7.57),
  _row('Parchment', 'secondaryText', (c) => c.secondaryText, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 4.93, dark: 7.55),
  _row('Parchment', 'success', (c) => c.success, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 4.70, dark: 6.77),
  _row('Parchment', 'warning', (c) => c.warning, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 5.50, dark: 7.58),
  _row('Parchment', 'error', (c) => c.error, 'parchment', (c) => c.parchment,
      target: _bodyText, light: 5.15, dark: 6.31),
  _row('Parchment', 'outline', (c) => c.outline, 'parchment',
      (c) => c.parchment, target: _largeTextOrControl, light: 3.56, dark: 3.23),
  _row('Parchment', 'parchmentBorder (decor)', (c) => c.parchmentBorder,
      'parchment', (c) => c.parchment, light: 1.30, dark: 1.22),
  _row('Parchment', 'parchment (decor)', (c) => c.parchment, 'surface',
      (c) => c.surface, light: 1.09, dark: 1.14),
  _row('Parchment', 'parchment (decor)', (c) => c.parchment, 'background',
      (c) => c.background, light: 1.05, dark: 1.23),

  // ── Accent, brand, and content on accent ───────────────────────────────
  _row('Accent', 'onAccent', (c) => c.onAccent, 'accentFill',
      (c) => c.accentFill, target: _bodyText, light: 5.20, dark: 6.39),
  // The worst-case stop is the LIGHTER one in light and the DARKER one in
  // dark, because `onAccent` itself flips from white to near-black.
  _row('Accent', 'onAccent', (c) => c.onAccent,
      'accentGradientStops worst-case stop',
      (c) => c.accentGradientStops[1],
      target: _bodyText, light: 4.57, dark: 5.00),
  _row('Accent', 'accentText', (c) => c.accentText, 'background',
      (c) => c.background, target: _bodyText, light: 5.00, dark: 9.31),
  _row('Accent', 'accentText', (c) => c.accentText, 'surface',
      (c) => c.surface, target: _bodyText, light: 5.20, dark: 8.62),
  _row('Accent', 'accentText', (c) => c.accentText, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 4.63, dark: 7.93),
  _row('Accent', 'accentText', (c) => c.accentText, 'parchment',
      (c) => c.parchment, target: _bodyText, light: 4.76, dark: 7.57),
  _row('Accent', 'primary (icon)', (c) => c.primary, 'background',
      (c) => c.background, target: _largeTextOrControl, light: 3.93, dark: 6.45),
  _row('Accent', 'primary (icon)', (c) => c.primary, 'surface',
      (c) => c.surface, target: _largeTextOrControl, light: 4.09, dark: 5.97),
  _row('Accent', 'primary (icon)', (c) => c.primary, 'surfaceElevated',
      (c) => c.surfaceElevated,
      target: _largeTextOrControl, light: 3.64, dark: 5.50),
  _row('Accent', 'primary (icon)', (c) => c.primary, 'parchment',
      (c) => c.parchment, target: _largeTextOrControl, light: 3.75, dark: 5.24),
  _row('Accent', 'secondaryText', (c) => c.secondaryText, 'background',
      (c) => c.background, target: _bodyText, light: 5.18, dark: 9.29),
  _row('Accent', 'secondaryText', (c) => c.secondaryText, 'surface',
      (c) => c.surface, target: _bodyText, light: 5.38, dark: 8.60),
  _row('Accent', 'secondaryText', (c) => c.secondaryText, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 4.79, dark: 7.92),
  _row('Accent', 'secondary 2px rule (decor)', (c) => c.secondary, 'surface',
      (c) => c.surface, light: 2.38, dark: 8.60),

  // ── Lines, icons, status ───────────────────────────────────────────────
  _row('Lines', 'divider (decor)', (c) => c.divider, 'surface',
      (c) => c.surface, light: 1.34, dark: 1.16),
  _row('Lines', 'divider (decor)', (c) => c.divider, 'background',
      (c) => c.background, light: 1.29, dark: 1.25),
  _row('Lines', 'outline', (c) => c.outline, 'background',
      (c) => c.background, target: _largeTextOrControl, light: 3.74, dark: 3.98),
  _row('Lines', 'outline', (c) => c.outline, 'surface', (c) => c.surface,
      target: _largeTextOrControl, light: 3.88, dark: 3.69),
  _row('Lines', 'outline', (c) => c.outline, 'surfaceElevated',
      (c) => c.surfaceElevated,
      target: _largeTextOrControl, light: 3.46, dark: 3.39),
  _row('Lines', 'outline', (c) => c.outline, 'inputFillColor',
      (c) => c.inputFillColor,
      target: _largeTextOrControl, light: 3.62, dark: 3.80),
  _row('Lines', 'selectedIconColor', (c) => c.selectedIconColor, 'background',
      (c) => c.background, target: _largeTextOrControl, light: 3.93, dark: 9.29),
  _row('Lines', 'selectedIconColor', (c) => c.selectedIconColor, 'surface',
      (c) => c.surface, target: _largeTextOrControl, light: 4.09, dark: 8.60),
  _row('Lines', 'selectedIconColor', (c) => c.selectedIconColor,
      'surfaceElevated', (c) => c.surfaceElevated,
      target: _largeTextOrControl, light: 3.64, dark: 7.92),
  _row('Lines', 'unselectedIconColor', (c) => c.unselectedIconColor,
      'background', (c) => c.background,
      target: _largeTextOrControl, light: 6.26, dark: 7.60),
  _row('Lines', 'unselectedIconColor', (c) => c.unselectedIconColor, 'surface',
      (c) => c.surface, target: _largeTextOrControl, light: 6.51, dark: 7.04),
  _row('Lines', 'unselectedIconColor', (c) => c.unselectedIconColor,
      'surfaceElevated', (c) => c.surfaceElevated,
      target: _largeTextOrControl, light: 5.80, dark: 6.48),
  _row('Lines', 'success', (c) => c.success, 'background', (c) => c.background,
      target: _bodyText, light: 4.93, dark: 8.33),
  _row('Lines', 'success', (c) => c.success, 'surface', (c) => c.surface,
      target: _bodyText, light: 5.13, dark: 7.71),
  _row('Lines', 'success', (c) => c.success, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 4.57, dark: 7.10),
  _row('Lines', 'warning', (c) => c.warning, 'background', (c) => c.background,
      target: _bodyText, light: 5.77, dark: 9.32),
  _row('Lines', 'warning', (c) => c.warning, 'surface', (c) => c.surface,
      target: _bodyText, light: 6.00, dark: 8.64),
  _row('Lines', 'warning', (c) => c.warning, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 5.34, dark: 7.95),
  _row('Lines', 'error', (c) => c.error, 'background', (c) => c.background,
      target: _bodyText, light: 5.41, dark: 7.76),
  _row('Lines', 'error', (c) => c.error, 'surface', (c) => c.surface,
      target: _bodyText, light: 5.62, dark: 7.19),
  _row('Lines', 'error', (c) => c.error, 'surfaceElevated',
      (c) => c.surfaceElevated, target: _bodyText, light: 5.01, dark: 6.62),
  _row('Lines', 'onBadge', (c) => c.onBadge, 'badge', (c) => c.badge,
      target: _bodyText, light: 5.62, dark: 7.69),
  _row('Lines', 'onInverseSurface', (c) => c.onInverseSurface, 'inverseSurface',
      (c) => c.inverseSurface, target: _bodyText, light: 12.82, dark: 9.74),

  // ── Elevation steps (all decor) ────────────────────────────────────────
  _row('Elevation', 'background (decor)', (c) => c.background, 'surface',
      (c) => c.surface, light: 1.04, dark: 1.08),
  _row('Elevation', 'surface (decor)', (c) => c.surface, 'surfaceElevated',
      (c) => c.surfaceElevated, light: 1.12, dark: 1.09),
  _row('Elevation', 'surface (decor)', (c) => c.surface, 'parchment',
      (c) => c.parchment, light: 1.09, dark: 1.14),

  // ── Scrim, against the three stated worst-case image pixels ────────────
  //
  // The dark column measures the pixel AFTER `mediaDimPhoto` has been
  // applied, which is how a photo actually reaches the screen in dark; the
  // light column measures the raw pixel, since light applies no dimming.
  // Composited, so the target is asserted and the stated ratio is not.
  _row('Scrim', 'white text', (_) => const Color(0xFFFFFFFF),
      'scrim over #FFFFFF',
      (c) => Color.alphaBlend(c.scrim, _modulate(_blownHighlight, c.mediaDimPhoto)),
      target: _bodyText),
  _row('Scrim', 'white text', (_) => const Color(0xFFFFFFFF),
      'scrim over #C8C2BA',
      (c) => Color.alphaBlend(c.scrim, _modulate(_brightWarm, c.mediaDimPhoto)),
      target: _bodyText),
  _row('Scrim', 'white text', (_) => const Color(0xFFFFFFFF),
      'scrim over #767270',
      (c) => Color.alphaBlend(c.scrim, _modulate(_midTone, c.mediaDimPhoto)),
      target: _bodyText),

  // ── Media dim: the opaque-artwork plate ────────────────────────────────
  //
  // The binding constraint is the illustration's own ink against its own
  // plate, not the plate against the panel — dimming far enough to put the
  // plate under 3:1 against the panel takes the glyph itself below 2.4:1
  // and stops it identifying a control.
  _row('MediaDim', 'dimmed ink #C4622D',
      (c) => _modulate(const Color(0xFFC4622D), c.mediaDimArtwork),
      'dimmed artwork plate',
      (c) => _modulate(_blownHighlight, c.mediaDimArtwork),
      target: _largeTextOrControl),
  _row('MediaDim', 'dimmed artwork plate',
      (c) => _modulate(_blownHighlight, c.mediaDimArtwork), 'background',
      (c) => c.background),
  _row('MediaDim', 'dimmed artwork plate',
      (c) => _modulate(_blownHighlight, c.mediaDimArtwork), 'parchment',
      (c) => c.parchment),

  // ── Media control: fixed plate, fixed glyph, both themes ───────────────
  _row('MediaControl', 'onMediaControl', (c) => c.onMediaControl,
      'mediaControlPlate over #000000',
      (c) => Color.alphaBlend(c.mediaControlPlate, const Color(0xFF000000)),
      target: _largeTextOrControl),
  _row('MediaControl', 'onMediaControl', (c) => c.onMediaControl,
      'mediaControlPlate over #FFFFFF',
      (c) => Color.alphaBlend(c.mediaControlPlate, _blownHighlight),
      target: _largeTextOrControl),

  // ── Accent tint at the 0.10 cap ────────────────────────────────────────
  //
  // Contrast against an accent tint rises monotonically as the alpha falls,
  // so a row at the cap bounds every tint at or below it. The nested case
  // gets its own row because the monotonicity argument does not reach a
  // tint painted over another tint.
  _row('AccentTint', 'accentText', (c) => c.accentText,
      'primary@0.10 over surface', (c) => _tint(c, c.surface),
      target: _bodyText),
  _row('AccentTint', 'primary (icon)', (c) => c.primary,
      'primary@0.10 over primary@0.10 over surface',
      (c) => _tint(c, _tint(c, c.surface)),
      target: _largeTextOrControl),

  // ── The two rows re-asserted under their ColorScheme names ─────────────
  _row('ColorScheme', 'onSurfaceVariant (== onSurfaceMuted)',
      (c) => c.onSurfaceMuted, 'surfaceContainerHighest (== surfaceElevated)',
      (c) => c.surfaceElevated, target: _bodyText, light: 5.80, dark: 6.48),
  _row('ColorScheme', 'outline', (c) => c.outline, 'surface', (c) => c.surface,
      target: _largeTextOrControl, light: 3.88, dark: 3.69),
];

AppColorTokens _colorsFor(Brightness brightness) =>
    brightness == Brightness.dark
        ? AppColorTokens.dark
        : AppColorTokens.light;

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0')}';

void main() {
  final List<String> dumpRows = <String>[];

  for (final _Row row in _matrix) {
    final double lightRatio = row.ratioFor(AppColorTokens.light);
    final double darkRatio = row.ratioFor(AppColorTokens.dark);
    final bool passes = row.target == null ||
        (lightRatio >= row.target! && darkRatio >= row.target!);

    dumpRows.add(
      '| ${row.group} | ${row.foreground} | ${row.background} '
      '| ${lightRatio.toStringAsFixed(2)} '
      '| ${darkRatio.toStringAsFixed(2)} '
      '| ${row.statedLight?.toStringAsFixed(2) ?? '—'} '
      '/ ${row.statedDark?.toStringAsFixed(2) ?? '—'} '
      '| ${row.target?.toStringAsFixed(1) ?? 'decor'} '
      '| ${passes ? 'pass' : 'FAIL'} |',
    );

    for (final Brightness brightness in Brightness.values) {
      final String paletteName =
          brightness == Brightness.dark ? 'dark' : 'light';
      final AppColorTokens colors = _colorsFor(brightness);
      final double ratio = row.ratioFor(colors);
      final double? target = row.target;
      final double? stated = row.statedFor(brightness);

      test('${row.group}: ${row.label} ($paletteName)', () {
        if (target != null) {
          expect(
            ratio,
            greaterThanOrEqualTo(target),
            reason: '${row.label} in $paletteName: '
                '${_hex(row.resolveForeground(colors))} on '
                '${_hex(row.resolveBackground(colors))} measures '
                '${ratio.toStringAsFixed(2)}, below its $target:1 floor',
          );
        }
        if (stated != null) {
          expect(
            ratio,
            closeTo(stated, _statedTolerance),
            reason: '${row.label} in $paletteName measures '
                '${ratio.toStringAsFixed(2)}; design.md states $stated. A '
                'token hex moved — update the design before the code.',
          );
        }
      });
    }
  }

  // The dim rule is two-sided: the ink stays identifiable against its own
  // plate (the row above), AND the plate's own luminance comes down far
  // enough to stop being the bright ring the field report described.
  test('MediaDim: dimmed artwork plate luminance is <= 0.40 (dark)', () {
    final Color plate =
        _modulate(_blownHighlight, AppColorTokens.dark.mediaDimArtwork);

    expect(relativeLuminance(plate), lessThanOrEqualTo(0.40));
  });

  test('MediaDim: light applies no dimming at all', () {
    expect(AppColorTokens.light.mediaDimArtwork, isNull);
    expect(AppColorTokens.light.mediaDimPhoto, isNull);
  });

  test('writes the contrast matrix and its row count to contrast-dump.md',
      () {
    final double plateLuminance = relativeLuminance(
      _modulate(_blownHighlight, AppColorTokens.dark.mediaDimArtwork),
    );
    final int failures = _matrix.where((_Row row) {
      if (row.target == null) return false;
      return row.ratioFor(AppColorTokens.light) < row.target! ||
          row.ratioFor(AppColorTokens.dark) < row.target!;
    }).length;

    final StringBuffer buffer = StringBuffer()
      ..writeln('# Contrast matrix — generated by '
          '`test/core/theme/token_contrast_matrix_test.dart`')
      ..writeln()
      ..writeln('Every row is computed from `AppColorTokens.light`/`.dark` '
          'with `lib/core/theme/contrast_ratio.dart`. Do not edit this file '
          'by hand — rerun `flutter test '
          'test/core/theme/token_contrast_matrix_test.dart`.')
      ..writeln()
      ..writeln('Rows: ${_matrix.length} pairs, asserted in both palettes '
          '(${_matrix.length * 2} assertions). Rows below their floor: '
          '$failures.')
      ..writeln()
      ..writeln('The "stated" column is the ratio design.md records for the '
          'row, and is asserted alongside the target. It reads `—` for a '
          'composited row (scrim over an image pixel, an accent tint over a '
          'surface, a dimmed plate), where per-channel rounding makes a '
          'two-decimal expectation unstable and only the target is '
          'asserted.')
      ..writeln()
      ..writeln('| Group | Foreground | Background | Light | Dark '
          '| Stated L/D | Target | Result |')
      ..writeln('| --- | --- | --- | --- | --- | --- | --- | --- |');
    for (final String row in dumpRows) {
      buffer.writeln(row);
    }
    buffer
      ..writeln()
      ..writeln('Dimmed artwork plate relative luminance (dark): '
          '${plateLuminance.toStringAsFixed(3)} (rule: <= 0.40, from 1.0 '
          'undimmed).');

    final File dump =
        File('.agents/tasks/dark-theme-overhaul/contrast-dump.md');
    dump.parent.createSync(recursive: true);
    dump.writeAsStringSync(buffer.toString());

    expect(dump.existsSync(), isTrue);
    expect(failures, 0);
  });
}
