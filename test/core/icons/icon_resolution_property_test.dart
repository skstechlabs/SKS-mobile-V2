// Property-based test for icon resolution order.
//
// Property 1: Icon resolution always terminates in a defined icon, in fixed
// fallback order.
// **Validates: Requirements 3.2, 3.3, 3.4**
//
// Property 10: An approved mapping entry with no registry match leaves the
// raster reference untouched.
// **Validates: Requirements 4.2**
//
// SCOPE NOTE ON PROPERTY 10: Requirement 4.2 has two halves — (a) "leaves
// the original raster icon reference unchanged" and (b) "records that entry
// for Approver review". `IconRegistry` has no awareness of, or access to,
// any `Image.asset` call site: `resolve()` only ever sees an `AppIconId`
// string, never a raster asset path, and nothing in this file's migration
// code ever calls `resolve()`/`AppIcon` for an unmapped concept in the
// first place. So half (a) is actually enforced by the migration *process*
// (never routing an unmatched concept through the Icon_System), not by
// `IconRegistry` itself, and it is not something a test against
// `IconRegistry` in isolation can prove. The "Property 10" group below
// therefore only exercises what `IconRegistry` *can* prove: half (b)
// (every unmatched id is recorded in `unmatchedIds`) plus the
// never-throws guarantee that makes it safe for a migration to probe an id
// before deciding whether to migrate a call site. The concrete,
// call-site-level half (a) — that `Guruji_Thratakam-icon.png` (the one real
// unmatched entry in this codebase today) keeps rendering via a raw
// `Image.asset` rather than `AppIcon` — is verified separately in
// `test/features/home/home_page_test.dart`'s task-13.6 tests, which do have
// access to the actual call site's source and widget tree.
//
// NOTE ON PBT LIBRARY: the project's chosen property-based testing library
// is `glados` (see design.md and tasks.md task 16.1), but it is not yet a
// declared dependency — adding it to `pubspec.yaml` is gated on
// Approver/Dependency_Report approval in Phase 3 (task 16). Until that
// approval lands, this test follows the same convention as
// `test/audit/asset_classifier_property_test.dart` (task 2.2) and
// `test/tool/audit/dependency_classifier_property_test.dart` (task 4.2):
//
// - `IconMapping.resolve()`'s input space — which of the four library-name
//   fields are present vs. absent, excluding the all-null case the
//   constructor already rejects — is the 15 non-empty subsets of a 4-bit
//   mask. That is small enough to enumerate exhaustively (as
//   `asset_classifier_property_test.dart` does for its own 24-case space),
//   so each of the 15 presence combinations is checked exactly, crossed
//   with several seeded-random name assignments per combination (150 total
//   checks) for extra coverage beyond a single fixed name per field.
// - `IconRegistry.resolve()`'s unmatched-id behavior is checked with a
//   seeded, repeatable `dart:math` `Random` loop of 100+ iterations, as in
//   `dependency_classifier_property_test.dart`.
//
// Once task 16 adds `glados`, this file can be rewritten to use its
// generators/`Glados` runner instead of the manual enumeration/loop below.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_mapping.dart';
import 'package:spiritual_app/core/icons/icon_registry.dart';

/// The fixed fallback order Requirements 3.2/3.3 mandate: lucide ->
/// phosphor -> fontAwesome -> material. Declared independently of
/// `IconMapping.resolve()`'s implementation so the oracle below checks the
/// rule itself rather than just echoing the code under test.
const _fixedOrder = [
  IconLibrary.lucide,
  IconLibrary.phosphor,
  IconLibrary.fontAwesome,
  IconLibrary.material,
];

void main() {
  group(
      'Property 1a: IconMapping.resolve() always returns the first-present '
      'library in fixed fallback order (lucide > phosphor > fontAwesome > '
      'material)', () {
    test(
        'over all 15 non-empty present/absent combinations of the four '
        'library-name fields, crossed with 10 randomized name assignments '
        'each (150 cases total), resolve() always matches the fixed-order '
        'oracle', () {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20241105);

      const namesPerCombination = 10;

      // 4-bit mask: bit 0 = lucide present, bit 1 = phosphor present,
      // bit 2 = fontAwesome present, bit 3 = material present. mask == 0
      // (the all-null case) is excluded here — IconMapping's constructor
      // rejects it via an assertion, checked separately below.
      for (var mask = 1; mask < 16; mask++) {
        final present = [
          mask & 0x1 != 0,
          mask & 0x2 != 0,
          mask & 0x4 != 0,
          mask & 0x8 != 0,
        ];

        for (var i = 0; i < namesPerCombination; i++) {
          // Assign a distinct random name to each present field; absent
          // fields stay null.
          String? nameOrNull(int bitIndex) => present[bitIndex]
              ? 'name_${bitIndex}_${random.nextInt(1 << 32)}'
              : null;

          final lucideName = nameOrNull(0);
          final phosphorName = nameOrNull(1);
          final fontAwesomeName = nameOrNull(2);
          final materialSymbolName = nameOrNull(3);

          final mapping = IconMapping(
            id: 'property.test.mask$mask.iter$i',
            defaultSemanticLabel: 'Test icon',
            lucideName: lucideName,
            phosphorName: phosphorName,
            fontAwesomeName: fontAwesomeName,
            materialSymbolName: materialSymbolName,
          );

          // Independent oracle: the first-in-fixed-order field that is
          // present, and its assigned name.
          final names = [
            lucideName,
            phosphorName,
            fontAwesomeName,
            materialSymbolName,
          ];
          final expectedIndex = present.indexOf(true);
          final expectedLibrary = _fixedOrder[expectedIndex];
          final expectedName = names[expectedIndex]!;

          final failureContext = 'mask=$mask iter=$i present=$present '
              'names=$names';

          expect(
            mapping.resolve(),
            ResolvedIconSelection(expectedLibrary, expectedName),
            reason: failureContext,
          );
        }
      }
    });

    test(
        'sanity: the all-null combination (no library name supplied) is '
        'still rejected by the constructor assertion, so resolve() can '
        'never be reached with zero present fields', () {
      expect(
        () => IconMapping(
          id: 'property.test.all-null',
          defaultSemanticLabel: 'Test icon',
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group(
      'Property 1b: IconRegistry.resolve() never throws on an unmatched '
      'AppIconId and always records it in unmatchedIds (Requirement 3.4)',
      () {
    testWidgets(
        'over 120 randomly generated AppIconId strings, resolve() never '
        'throws, and every id absent from the registry\'s entries — and '
        'only those — ends up in unmatchedIds', (tester) async {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20241106);

      // A handful of ids that DO have registry entries, so the loop below
      // exercises both the matched and unmatched branches.
      final knownEntries = <AppIconId, IconMapping>{
        'known.alpha': const IconMapping(
          id: 'known.alpha',
          defaultSemanticLabel: 'Alpha',
          materialSymbolName: 'alpha',
        ),
        'known.beta': const IconMapping(
          id: 'known.beta',
          defaultSemanticLabel: 'Beta',
          materialSymbolName: 'beta',
        ),
        'known.gamma': const IconMapping(
          id: 'known.gamma',
          defaultSemanticLabel: 'Gamma',
          materialSymbolName: 'gamma',
        ),
      };
      final knownIds = knownEntries.keys.toList();

      final registry = IconRegistry.withEntries(knownEntries);

      // Capture a real BuildContext once via a single pump; IconRegistry.
      // resolve() does not use it for anything other than being a valid
      // call-site parameter, so the same captured context can be reused
      // for every iteration below without rebuilding the widget tree.
      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final expectedUnmatched = <AppIconId>{};
      const iterations = 120;

      for (var i = 0; i < iterations; i++) {
        // ~1/3 of the time, reuse a known id (should NOT become unmatched);
        // otherwise generate a novel id guaranteed not to collide with the
        // known pool via its distinct "unknown." prefix.
        final useKnown = random.nextInt(3) == 0;
        final id = useKnown
            ? knownIds[random.nextInt(knownIds.length)]
            : 'unknown.${random.nextInt(1 << 32)}.$i';

        if (!useKnown) {
          expectedUnmatched.add(id);
        }

        expect(
          () => registry.resolve(id, context: capturedContext),
          returnsNormally,
          reason: 'iteration=$i id=$id',
        );
      }

      expect(registry.unmatchedIds, expectedUnmatched);
      // None of the known entries' ids were ever recorded as unmatched.
      for (final knownId in knownIds) {
        expect(registry.unmatchedIds.contains(knownId), isFalse);
      }
    });
  });

  group(
      'Property 10: an approved mapping entry with no registry match is '
      'always safe to probe and always recorded for review '
      '(Requirement 4.2)', () {
    testWidgets(
        'over 150 simulated "approved mapping entry" scenarios — varying '
        'the unmatched id together with selected/size/semanticLabel — '
        'resolve() never throws and every unmatched id ends up in '
        'unmatchedIds', (tester) async {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20241107);

      // A small set of registered entries, standing in for the
      // Icon_System-matched portion of an approved Icon_Mapping_Report, so
      // the loop below exercises a realistic registry rather than an empty
      // one. None of these ever gets passed to resolve() below — only
      // simulated *unmatched* ids are — so they exist purely as
      // "not every entry in this registry is unmatched" context.
      final registeredEntries = <AppIconId, IconMapping>{
        'home.chakras': const IconMapping(
          id: 'home.chakras',
          defaultSemanticLabel: 'Chakras',
          lucideName: 'flower-2',
        ),
        'home.ringtone': const IconMapping(
          id: 'home.ringtone',
          defaultSemanticLabel: 'Sivoham Ringtone',
          lucideName: 'music',
        ),
      };
      final registry = IconRegistry.withEntries(registeredEntries);

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      const iterations = 150;
      final expectedUnmatched = <AppIconId>{};

      for (var i = 0; i < iterations; i++) {
        // A simulated "approved mapping entry" `AppIconId` guaranteed not
        // to collide with `registeredEntries` via its distinct
        // "approved.unmatched." prefix.
        final id = 'approved.unmatched.${random.nextInt(1 << 32)}.$i';
        expectedUnmatched.add(id);

        // Vary selected/size/semanticLabel alongside the unmatched id
        // itself, net-new coverage beyond Property 1b above (which holds
        // these at their defaults throughout its loop).
        final selected = switch (random.nextInt(3)) {
          0 => null,
          1 => true,
          _ => false,
        };
        final size = switch (random.nextInt(3)) {
          0 => null,
          1 => random.nextDouble() * 48, // may fall outside the 20-24 clamp
          _ => kMinIconSize + random.nextDouble() * (kMaxIconSize - kMinIconSize),
        };
        final semanticLabel = random.nextBool() ? 'review-label-$i' : null;

        final failureContext = 'iteration=$i id=$id selected=$selected '
            'size=$size semanticLabel=$semanticLabel';

        // 1. resolve() never throws for any such id, regardless of which
        // optional parameters accompany it.
        expect(
          () => registry.resolve(
            id,
            context: capturedContext,
            selected: selected,
            size: size,
            semanticLabel: semanticLabel,
          ),
          returnsNormally,
          reason: failureContext,
        );
      }

      // 2. The id is recorded in unmatchedIds for manual/Approver review —
      // every simulated unmatched id from this loop, and only those (the
      // pre-registered entries above were never passed to resolve(), so
      // they must never appear here either).
      expect(registry.unmatchedIds, expectedUnmatched);
      for (final registeredId in registeredEntries.keys) {
        expect(registry.unmatchedIds.contains(registeredId), isFalse);
      }
    });
  });
}
