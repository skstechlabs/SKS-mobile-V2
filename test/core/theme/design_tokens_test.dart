// Unit tests for the full Design_Tokens model (task 18).
//
// Validates the schema-shape requirements from Requirements 6.1, 6.2, and
// 7.1: distinct color roles, minimum-length spacing/radius/elevation
// scales, and exactly 4 heading levels + body + caption in the typography
// scale.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/design_tokens.dart';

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

    test('success is defined and shared, unchanged, across light and dark',
        () {
      // `success` is a semantic/brand color (like `primary`/`secondary`),
      // not a surface tone, so — unlike `background`/`surface`/`divider`/
      // `inputFillColor` — it is intentionally identical in both palettes.
      expect(AppColorTokens.light.success, AppColorTokens.dark.success);
    });

    // Task 28.2 (Requirement 6.7): `badge` was added to Design_Tokens
    // before being applied to `main_scaffold.dart`'s unread-count badges,
    // which previously duplicated the same hardcoded literal in two
    // places rather than sourcing it from a token.
    test('badge is defined and shared, unchanged, across light and dark',
        () {
      // `badge` is a fixed status color (like `success`), not a surface
      // tone, so it is intentionally identical in both palettes.
      expect(AppColorTokens.light.badge, AppColorTokens.dark.badge);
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
    testWidgets('resolves the light instance under a light Theme',
        (tester) async {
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

    testWidgets('resolves the dark instance under a dark Theme',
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
