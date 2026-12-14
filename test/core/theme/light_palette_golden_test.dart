// The light palette is a golden value, not a design surface.
//
// The brief for the dark-theme overhaul was explicit: light stays visually
// equivalent apart from contrast fixes. This test is how that promise is
// enforced. It pins every light token hex, and the only permitted movements
// are the two allowlists transcribed below from
// `.agents/tasks/dark-theme-overhaul/design.md`'s "Exactly what changes in
// the light theme" tables — eight token rows, each of which moved because
// it failed a measured WCAG threshold, and eight widget-fill rows, which
// moved because keeping ten hand-mixed creams is what made the contract
// unenforceable.
//
// Any other change to a light token hex fails this test. That is the point:
// a dark-mode fix must not quietly restyle the light theme, and a new light
// value has to arrive as a design decision with a row here.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

/// Every light token value, pinned. A token missing from this map, or
/// holding a different value, fails.
final Map<String, Object?> _lightGolden = <String, Object?>{
  // Surfaces.
  'background': const Color(0xFFFEFAF4),
  'surface': const Color(0xFFFFFFFF),
  'surfaceElevated': const Color(0xFFF7F1E8),
  'parchment': const Color(0xFFFFF3E8),
  'parchmentBorder': const Color(0xFFEDD5BC),
  'inputFillColor': const Color(0xFFFDF6EE),
  // Content.
  'onBackground': const Color(0xFF2C1810),
  'onSurface': const Color(0xFF2C1810),
  'onSurfaceMuted': const Color(0xFF6E5A4A),
  'onParchment': const Color(0xFF2C1810),
  'onParchmentMuted': const Color(0xFF6E5A4A),
  // Accent.
  'primary': const Color(0xFFC4622D),
  'accentFill': const Color(0xFFAA5527),
  'onAccent': const Color(0xFFFFFFFF),
  'accentText': const Color(0xFFAA5527),
  'secondary': const Color(0xFFD4A017),
  'secondaryText': const Color(0xFF856608),
  'accentGradientStops': const <Color>[
    Color(0xFFAA5527),
    Color(0xFFB85C25),
  ],
  // Lines, icons, status.
  'divider': const Color(0xFFE8DDD0),
  'outline': const Color(0xFF8E7F6D),
  'selectedIconColor': const Color(0xFFC4622D),
  'unselectedIconColor': const Color(0xFF6E5A4A),
  'success': const Color(0xFF2E7D32),
  'warning': const Color(0xFF8F5600),
  'error': const Color(0xFFC62828),
  'badge': const Color(0xFFC62828),
  'onBadge': const Color(0xFFFFFFFF),
  'inverseSurface': const Color(0xFF323232),
  'onInverseSurface': const Color(0xFFFFFFFF),
  // Scrim and media.
  'scrim': const Color(0x8C000000),
  'shadowColor': const Color(0x1A8B6B4E),
  'mediaDimArtwork': null,
  'mediaDimPhoto': null,
  'mediaControlPlate': const Color(0xEBFFFFFF),
  'onMediaControl': const Color(0xFFAA5527),
  'thumbnailPlaceholderBase': const Color(0xFFC4622D),
};

/// One allowlisted light-token move: the role, what it was, what it is, and
/// the measured failure that justifies the move.
class _TokenChange {
  const _TokenChange({
    required this.role,
    required this.oldValues,
    required this.token,
    required this.newValue,
    required this.reason,
  });

  final String role;
  final List<Color> oldValues;
  final String token;
  final Color newValue;
  final String reason;
}

const List<_TokenChange> _allowedTokenChanges = <_TokenChange>[
  _TokenChange(
    role: 'body/caption secondary text',
    oldValues: <Color>[Color(0xFF8B6B4E), Color(0xFF806B5B)],
    token: 'onSurfaceMuted',
    newValue: Color(0xFF6E5A4A),
    reason: 'textSecondary was 4.46:1 on parchment, under the floor; the '
        'two muted-text roles consolidate into one token',
  ),
  _TokenChange(
    role: 'filled-button fill',
    oldValues: <Color>[Color(0xFFC4622D)],
    token: 'accentFill',
    newValue: Color(0xFFAA5527),
    reason: 'the white label measured 4.09:1 — the finding deferred in '
        'theme_manager.dart',
  ),
  _TokenChange(
    role: 'accent gradient under content (start stop)',
    oldValues: <Color>[Color(0xFFC4622D)],
    token: 'accentGradientStops[0]',
    newValue: Color(0xFFAA5527),
    reason: 'white on the light stop of the old gradient was 3.03:1',
  ),
  _TokenChange(
    role: 'accent gradient under content (end stop)',
    oldValues: <Color>[Color(0xFFE07840)],
    token: 'accentGradientStops[1]',
    newValue: Color(0xFFB85C25),
    reason: 'white on the light stop of the old gradient was 3.03:1',
  ),
  _TokenChange(
    role: 'unselected nav icon',
    oldValues: <Color>[Color(0xFF8B6B4E)],
    token: 'unselectedIconColor',
    newValue: Color(0xFF6E5A4A),
    reason: 'follows the muted-text change; 4.87 -> 6.51 on surface',
  ),
  _TokenChange(
    role: 'gold as text or as a meaningful icon',
    oldValues: <Color>[Color(0xFFD4A017)],
    token: 'secondaryText',
    newValue: Color(0xFF856608),
    reason: '2.38:1 on white. `secondary` #D4A017 is unchanged for the '
        'decorative rules',
  ),
  _TokenChange(
    role: 'unread badge',
    oldValues: <Color>[Color(0xFFFF3B30)],
    token: 'badge',
    newValue: Color(0xFFC62828),
    reason: 'the white count was 3.55:1',
  ),
  _TokenChange(
    role: 'status green',
    oldValues: <Color>[Color(0xFF388E3C)],
    token: 'success',
    newValue: Color(0xFF2E7D32),
    reason: '4.12:1 on white, under the floor',
  ),
  _TokenChange(
    role: 'control borders on inputs and radios',
    oldValues: <Color>[Color(0xFFE8DDD0)],
    token: 'outline',
    newValue: Color(0xFF8E7F6D),
    reason: '1.34:1 on surface — the field border was effectively invisible',
  ),
];

/// One allowlisted widget fill: the site, the bespoke cream it painted, and
/// the token it consolidates onto.
class _FillChange {
  const _FillChange({
    required this.site,
    required this.oldValues,
    required this.token,
    required this.newValue,
  });

  /// `<file>:<line(s)> <description>`, e.g.
  /// `home_page.dart:1454 event card`. The file half is resolved against
  /// [_sourcePaths] so the assertions below can read the real source rather
  /// than this file's own data.
  final String site;
  final List<Color> oldValues;
  final String token;
  final Color newValue;

  /// The source file this site lives in.
  File get file => File('${_findRepoRoot().path}/${_sourcePaths[fileName]}');

  String get fileName => site.split(':').first;

  /// The [AppColorTokens] member [token] names, with the ` (flat)`
  /// qualifier (a gradient that collapsed to one fill) dropped.
  String get tokenMember => token.split(' ').first;
}

/// The two files the widget-fill allowlist draws from.
const Map<String, String> _sourcePaths = <String, String>{
  'home_page.dart': 'lib/features/home/home_page.dart',
  'profile_screen.dart': 'lib/features/profile/profile_screen.dart',
};

/// Walks upward from the test runner's working directory until a
/// `pubspec.yaml` is found, so the source assertions behave the same
/// regardless of which directory `flutter test` is invoked from.
Directory _findRepoRoot() {
  var dir = Directory.current;
  while (!File('${dir.path}/pubspec.yaml').existsSync()) {
    final Directory parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('no pubspec.yaml above ${Directory.current.path}');
    }
    dir = parent;
  }
  return dir;
}

/// `0xFFFFF8F0` for `const Color(0xFFFFF8F0)`, i.e. the literal form a
/// bespoke cream would be written back in. The digits are normalised to
/// upper case (Dart accepts either) so a comparison cannot miss a literal
/// over its casing.
String _hexLiteral(Color c) =>
    '0x${c.toARGB32().toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// `0x…` with the digits upper-cased and the `0x` prefix left alone, so
/// source text and [_hexLiteral] compare on the same form.
String _normalizeHex(String literal) =>
    '0x${literal.substring(2).toUpperCase()}';

const Color _parchmentLight = Color(0xFFFFF3E8);
const Color _surfaceElevatedLight = Color(0xFFF7F1E8);

const List<_FillChange> _allowedFillChanges = <_FillChange>[
  _FillChange(
    site: 'home_page.dart:783-785 quote wash',
    oldValues: <Color>[Color(0xFFF5EDE2)],
    token: 'parchment',
    newValue: _parchmentLight,
  ),
  _FillChange(
    site: 'home_page.dart:861-863 quote card gradient',
    oldValues: <Color>[
      Color(0xFFF5EDE2),
      Color(0xFFF8F2EA),
      Color(0xFFF0EAE4),
    ],
    token: 'parchment (flat)',
    newValue: _parchmentLight,
  ),
  _FillChange(
    site: 'home_page.dart:1454 event card',
    oldValues: <Color>[Color(0xFFFFF8F0)],
    token: 'parchment',
    newValue: _parchmentLight,
  ),
  _FillChange(
    site: 'home_page.dart:1061 gathering gradient',
    oldValues: <Color>[Color(0xFFFFF8EE), Color(0xFFFFF3DC)],
    token: 'parchment (flat)',
    newValue: _parchmentLight,
  ),
  _FillChange(
    site: 'home_page.dart:1258 _buildEventRow divider',
    oldValues: <Color>[Color(0xFFEDD5BC)],
    token: 'parchmentBorder',
    newValue: Color(0xFFEDD5BC), // identical — zero pixels move
  ),
  _FillChange(
    site: 'profile_screen.dart:299 stat chip',
    oldValues: <Color>[Color(0xFFFFF3E0)],
    token: 'parchment',
    newValue: _parchmentLight,
  ),
  _FillChange(
    site: 'profile_screen.dart:308 teal stat chip fill',
    oldValues: <Color>[Color(0xFFE0F2F1)],
    token: 'surfaceElevated',
    newValue: _surfaceElevatedLight,
  ),
  // Listed on its own line because it is the one TEXT change, and the one
  // visible hue move in light mode: the meditation-time value goes from
  // teal to the app's `success` green. The old teal measured 3.73:1 on the
  // #E0F2F1 chip it was paired with, so this is a contrast fix as well as a
  // consolidation — teal is not a role in this palette.
  _FillChange(
    site: 'profile_screen.dart:311 teal stat chip valueColor (TEXT)',
    oldValues: <Color>[Color(0xFF00897B)],
    token: 'success',
    newValue: Color(0xFF2E7D32),
  ),
];

void main() {
  group('light palette golden values', () {
    final Map<String, Object?> actual = AppColorTokens.light.tokenMap;

    test('the golden map covers every token in the contract', () {
      expect(
        actual.keys.toSet(),
        _lightGolden.keys.toSet(),
        reason: 'a token was added to or removed from AppColorTokens '
            'without a row in this golden map — add its light hex here, '
            'with the design row that justifies it',
      );
    });

    for (final String name in _lightGolden.keys) {
      test('$name holds its golden light value', () {
        expect(
          actual[name],
          _lightGolden[name],
          reason: '$name moved in the LIGHT palette. That is only allowed '
              'for a row in design.md\'s "Exactly what changes in the light '
              'theme" tables — see the allowlists in this file',
        );
      });
    }
  });

  group('allowlisted light token changes (8 design rows)', () {
    for (final _TokenChange change in _allowedTokenChanges) {
      test('${change.role} -> ${change.token}', () {
        for (final Color old in change.oldValues) {
          expect(
            change.newValue,
            isNot(old),
            reason: '${change.role} is allowlisted as a CHANGE; if it still '
                'equals its old value the fix was not applied',
          );
        }
        expect(_lightGolden[change.token.split('[').first],
            isNot(null),
            reason: '${change.token} must exist in the golden map');
      });
    }

    test('accentGradientStops carries both allowlisted stops', () {
      expect(
        AppColorTokens.light.accentGradientStops,
        <Color>[const Color(0xFFAA5527), const Color(0xFFB85C25)],
      );
    });

    test('every allowlisted change lands on the value the design states',
        () {
      expect(AppColorTokens.light.onSurfaceMuted, const Color(0xFF6E5A4A));
      expect(AppColorTokens.light.accentFill, const Color(0xFFAA5527));
      expect(
        AppColorTokens.light.unselectedIconColor,
        const Color(0xFF6E5A4A),
      );
      expect(AppColorTokens.light.secondaryText, const Color(0xFF856608));
      expect(AppColorTokens.light.badge, const Color(0xFFC62828));
      expect(AppColorTokens.light.success, const Color(0xFF2E7D32));
      expect(AppColorTokens.light.outline, const Color(0xFF8E7F6D));
    });

    test('the decorative gold rule keeps its hue', () {
      // Only gold-as-text moved; `secondary` is still #D4A017 for the 2px
      // decorative rules and gradients.
      expect(AppColorTokens.light.secondary, const Color(0xFFD4A017));
    });
  });

  group('allowlisted light widget fills (8 design rows)', () {
    for (final _FillChange change in _allowedFillChanges) {
      test('${change.site} -> ${change.token}', () {
        expect(
          change.newValue,
          isIn(<Color>[
            _parchmentLight,
            _surfaceElevatedLight,
            const Color(0xFFEDD5BC),
            const Color(0xFF2E7D32),
          ]),
          reason: 'a widget fill may only consolidate onto parchment, '
              'parchmentBorder, surfaceElevated, or (for the one text row) '
              'success',
        );
        expect(
          change.newValue,
          AppColorTokens.light.tokenMap[change.tokenMember],
          reason: '${change.site} is allowlisted as landing on '
              '${change.tokenMember}, but that token does not hold the value '
              'this row states — one of the two moved',
        );
      });
    }

    // The rows above compare this file's own data; these two read the
    // source, which is the half that would actually catch a light pixel
    // moving at one of the migrated sites. The `fixedPalette` case in
    // `kalpataru_page_test.dart` is the same pattern.
    group('the sites named above, read from the source', () {
      for (final MapEntry<String, String> entry in _sourcePaths.entries) {
        test('${entry.key} still exists where the allowlist says it does',
            () {
          expect(
            File('${_findRepoRoot().path}/${entry.value}').existsSync(),
            isTrue,
            reason: '${entry.value} moved; the allowlist rows naming it can '
                'no longer be checked against anything',
          );
        });
      }

      for (final _FillChange change in _allowedFillChanges) {
        test('${change.site}: the bespoke fill is gone and the token is read',
            () {
          final String source = change.file.readAsStringSync();

          final Set<String> literals = RegExp(r'0x[0-9a-fA-F]{8}')
              .allMatches(source)
              .map((Match m) => _normalizeHex(m.group(0)!))
              .toSet();

          for (final Color old in change.oldValues) {
            expect(
              literals.contains(_hexLiteral(old)),
              isFalse,
              reason: '${_hexLiteral(old)} is back in ${change.fileName}. '
                  'That literal is the bespoke cream ${change.site} used to '
                  'paint; the allowlist says it consolidated onto '
                  '${change.tokenMember}, so a light pixel moved back off '
                  'the contract',
            );
          }

          expect(
            RegExp(r'colors\.' '${change.tokenMember}' r'\b').hasMatch(source),
            isTrue,
            reason: '${change.fileName} no longer reads '
                'colors.${change.tokenMember} anywhere, so ${change.site} '
                'cannot be painting the token this row allowlists',
          );
        });
      }

      test('neither file paints a raw cream outside the four exempt '
          'experience-card literals', () {
        // `theme_token_scan.dart` is the general gate; this narrows it to
        // the light side of these two files, where a re-introduced cream is
        // exactly the regression the allowlist exists to catch.
        const Set<String> exempt = <String>{
          // The two sealed-experience cards' accent/background pairs, which
          // carry a `token-exempt:` reason in the source.
          '0xFFE65100', '0xFFFFF3EE', '0xFF6A1B9A', '0xFFFAF4FF',
        };
        for (final String path in _sourcePaths.values) {
          final String source =
              File('${_findRepoRoot().path}/$path').readAsStringSync();
          final Set<String> literals = RegExp(r'Color\((0x[0-9a-fA-F]{8})\)')
              .allMatches(source)
              .map((Match m) => _normalizeHex(m.group(1)!))
              .toSet();
          expect(
            literals.difference(exempt),
            isEmpty,
            reason: '$path paints a raw color literal that is neither a '
                'token nor one of the four documented exemptions',
          );
        }
      });
    });

    test('the profile_screen.dart:311 teal -> success row is a real '
        'contrast fix', () {
      // The old teal against the chip it was paired with, versus the new
      // green against the chip fill it lands on.
      expect(
        contrastRatio(const Color(0xFF00897B), const Color(0xFFE0F2F1)),
        lessThan(4.5),
      );
      expect(
        contrastRatio(AppColorTokens.light.success, _surfaceElevatedLight),
        greaterThanOrEqualTo(4.5),
      );
    });
  });
}
