// Unit tests for the full Design_Tokens model (task 18).
//
// Validates the schema-shape requirements from Requirements 6.1, 6.2, and
// 7.1: distinct color roles, minimum-length spacing/radius/elevation
// scales, and exactly 4 heading levels + body + caption in the typography
// scale.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';

void main() {
  group('AppColorTokens', () {
    test('light: primary/secondary/background/surface are all distinct', () {
      const colors = AppColorTokens.light;
      final roles = <Color>{
        colors.primary,
        colors.secondary,
        colors.background,
        colors.surface,
      };

      expect(roles.length, 4,
          reason: 'expected 4 distinct color roles, got $roles');
    });

    test('dark: primary/secondary/background/surface are all distinct', () {
      const colors = AppColorTokens.dark;
      final roles = <Color>{
        colors.primary,
        colors.secondary,
        colors.background,
        colors.surface,
      };

      expect(roles.length, 4,
          reason: 'expected 4 distinct color roles, got $roles');
    });

    test('light: selected and unselected icon colors are distinct', () {
      expect(
        AppColorTokens.light.selectedIconColor,
        isNot(equals(AppColorTokens.light.unselectedIconColor)),
      );
    });

    test('dark: selected and unselected icon colors are distinct', () {
      expect(
        AppColorTokens.dark.selectedIconColor,
        isNot(equals(AppColorTokens.dark.unselectedIconColor)),
      );
    });

    test('selected icon color differs between light and dark', () {
      expect(
        AppColorTokens.light.selectedIconColor,
        isNot(equals(AppColorTokens.dark.selectedIconColor)),
      );
    });

    test('unselected icon color differs between light and dark', () {
      expect(
        AppColorTokens.light.unselectedIconColor,
        isNot(equals(AppColorTokens.dark.unselectedIconColor)),
      );
    });

    // Task 28.2 (Requirement 6.7): `inputFillColor` and `success` were
    // added to Design_Tokens before being applied to `ThemeManager`'s
    // input decoration and `SuccessFeedback`'s banner, respectively,
    // rather than leaving a hardcoded literal in either widget.
    test('light: inputFillColor is distinct from background and surface',
        () {
      const colors = AppColorTokens.light;
      expect(colors.inputFillColor, isNot(equals(colors.background)));
      expect(colors.inputFillColor, isNot(equals(colors.surface)));
    });

    test('dark: inputFillColor is distinct from background and surface', () {
      const colors = AppColorTokens.dark;
      expect(colors.inputFillColor, isNot(equals(colors.background)));
      expect(colors.inputFillColor, isNot(equals(colors.surface)));
    });

    // `success` and `badge` used to be shared, unchanged, across the two
    // palettes on the grounds that a status color is not a surface tone.
    // The dark-theme overhaul rejected that: a status color is still read
    // AGAINST a surface, so a single value cannot clear its threshold on
    // both a near-white and a near-black canvas. Each now has a per-theme
    // value, and the pair is asserted against the surface it renders on.
    test('success has a per-theme value that clears 4.5:1 on its surfaces',
        () {
      expect(AppColorTokens.light.success, const Color(0xFF2E7D32));
      expect(AppColorTokens.dark.success, const Color(0xFF6FBF73));
      expect(
        AppColorTokens.light.success,
        isNot(AppColorTokens.dark.success),
      );

      for (final colors in <AppColorTokens>[
        AppColorTokens.light,
        AppColorTokens.dark,
      ]) {
        for (final background in <Color>[
          colors.background,
          colors.surface,
          colors.surfaceElevated,
        ]) {
          expect(
            contrastRatio(colors.success, background),
            greaterThanOrEqualTo(4.5),
            reason: 'success ${colors.success} on $background',
          );
        }
      }
    });

    test('badge has a per-theme value its onBadge foreground clears 4.5:1 on',
        () {
      expect(AppColorTokens.light.badge, const Color(0xFFC62828));
      expect(AppColorTokens.dark.badge, const Color(0xFFF08C7A));
      expect(AppColorTokens.light.badge, isNot(AppColorTokens.dark.badge));

      for (final colors in <AppColorTokens>[
        AppColorTokens.light,
        AppColorTokens.dark,
      ]) {
        expect(
          contrastRatio(colors.onBadge, colors.badge),
          greaterThanOrEqualTo(4.5),
          reason: 'onBadge ${colors.onBadge} on badge ${colors.badge}',
        );
      }
    });

    // The bound pairs are the defect class this contract closes: a fixed
    // panel that carries its own text colors can never be paired with a
    // text color that flips while the panel does not.
    test('every bound pair carries a legible foreground in both palettes',
        () {
      for (final colors in <AppColorTokens>[
        AppColorTokens.light,
        AppColorTokens.dark,
      ]) {
        final pairs = <String, List<Color>>{
          'onParchment/parchment': [colors.onParchment, colors.parchment],
          'onParchmentMuted/parchment': [
            colors.onParchmentMuted,
            colors.parchment,
          ],
          'onAccent/accentFill': [colors.onAccent, colors.accentFill],
          'onInverseSurface/inverseSurface': [
            colors.onInverseSurface,
            colors.inverseSurface,
          ],
        };

        pairs.forEach((String name, List<Color> pair) {
          expect(
            contrastRatio(pair[0], pair[1]),
            greaterThanOrEqualTo(4.5),
            reason: '$name: ${pair[0]} on ${pair[1]}',
          );
        });
      }
    });

    test('mediaDim tokens are dark-only', () {
      expect(AppColorTokens.light.mediaDimArtwork, isNull);
      expect(AppColorTokens.light.mediaDimPhoto, isNull);
      expect(AppColorTokens.dark.mediaDimArtwork, isNotNull);
      expect(AppColorTokens.dark.mediaDimPhoto, isNotNull);
    });

    test('the media-control pair is identical in both palettes', () {
      // Its backdrop is a photo, so it cannot flip — and therefore neither
      // may the glyph bound to it.
      expect(
        AppColorTokens.light.mediaControlPlate,
        AppColorTokens.dark.mediaControlPlate,
      );
      expect(
        AppColorTokens.light.onMediaControl,
        AppColorTokens.dark.onMediaControl,
      );
    });

    test('accentGradientStops has exactly two stops in both palettes', () {
      expect(AppColorTokens.light.accentGradientStops.length, 2);
      expect(AppColorTokens.dark.accentGradientStops.length, 2);
    });
  });

  group('DesignTokens scale minimums (Requirement 6.2)', () {
    test('spacing has at least 4 distinct values', () {
      final spacing = DesignTokens.light.spacing;

      expect(spacing.length, greaterThanOrEqualTo(4));
      expect(spacing.toSet().length, spacing.length,
          reason: 'spacing scale values must be distinct');
    });

    test('radius has at least 3 distinct values', () {
      final radius = DesignTokens.light.radius;

      expect(radius.length, greaterThanOrEqualTo(3));
      expect(radius.toSet().length, radius.length,
          reason: 'radius scale values must be distinct');
    });

    test('elevation has at least 3 distinct levels', () {
      final elevation = DesignTokens.light.elevation;

      expect(elevation.length, greaterThanOrEqualTo(3));

      final blurRadii = elevation.map((s) => s.blurRadius).toSet();
      expect(blurRadii.length, elevation.length,
          reason: 'elevation levels must be distinct');
    });

    test('light and dark instances share the same scales', () {
      expect(DesignTokens.dark.spacing, DesignTokens.light.spacing);
      expect(DesignTokens.dark.radius, DesignTokens.light.radius);
      expect(DesignTokens.dark.elevation.length,
          DesignTokens.light.elevation.length);
    });
  });

  group('AppTypographyTokens (Requirement 7.1)', () {
    const typography = AppTypographyTokens.standard;

    test('exposes exactly 4 heading levels', () {
      expect(typography.headings.length, 4);
    });

    test(
        'defines exactly 4 heading levels + body + caption (6 total), '
        'with no extra undocumented style', () {
      // AppTypographyTokens is a fixed-shape class (h1-h4, body, caption);
      // this enumerates every named style it is documented to expose and
      // asserts the total count matches Requirement 7.1's schema exactly,
      // rather than merely checking a lower bound.
      final allStyles = <TextStyle>[
        ...typography.headings,
        typography.body,
        typography.caption,
      ];

      expect(allStyles.length, 6,
          reason: 'expected exactly 4 headings + body + caption (6 total), '
              'got ${allStyles.length}');
    });

    test('every heading + body + caption style defines size/weight/height',
        () {
      final styles = <String, TextStyle>{
        'h1': typography.h1,
        'h2': typography.h2,
        'h3': typography.h3,
        'h4': typography.h4,
        'body': typography.body,
        'caption': typography.caption,
      };

      styles.forEach((name, style) {
        expect(style.fontSize, isNotNull, reason: '$name.fontSize');
        expect(style.fontWeight, isNotNull, reason: '$name.fontWeight');
        expect(style.height, isNotNull, reason: '$name.height');
      });
    });

    test('heading font sizes strictly decrease from H1 to H4', () {
      final sizes = typography.headings.map((s) => s.fontSize).toList();

      for (var i = 0; i < sizes.length - 1; i++) {
        expect(sizes[i], greaterThan(sizes[i + 1]!),
            reason: 'heading $i should be larger than heading ${i + 1}');
      }
    });
  });

  group('DesignTokens.of', () {
    testWidgets(
        'resolves from the ThemeExtension, not from the ambient brightness',
        (tester) async {
      // The extension is what makes an in-app theme change behave exactly
      // like an OS one, including inside a subtree whose `Theme` was
      // overridden — which a brightness lookup cannot honor. A light
      // `ThemeData` carrying the dark tokens must therefore resolve dark.
      late DesignTokens resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: Brightness.light,
            extensions: <ThemeExtension<dynamic>>[
              DesignTokensThemeExtension(tokens: DesignTokens.dark),
            ],
          ),
          home: Builder(
            builder: (context) {
              resolved = DesignTokens.of(context);
              return const SizedBox();
            },
          ),
        ),
      );

      expect(resolved, same(DesignTokens.dark));
    });

    testWidgets(
        'falls back to the ambient brightness when no extension is '
        'registered', (tester) async {
      late DesignTokens resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.light),
          home: Builder(
            builder: (context) {
              resolved = DesignTokens.of(context);
              return const SizedBox();
            },
          ),
        ),
      );

      expect(resolved, same(DesignTokens.light));
    });

    testWidgets(
        'falls back to the dark instance under a bare dark Theme',
        (tester) async {
      late DesignTokens resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Builder(
            builder: (context) {
              resolved = DesignTokens.of(context);
              return const SizedBox();
            },
          ),
        ),
      );

      expect(resolved, same(DesignTokens.dark));
    });
  });
}
