// Unit tests for the pure Requirement 5 / Property 11 classification logic
// in `tool/audit/dependency_classifier.dart`.
//
// The property-based test for Property 11 ("Dependency classification is
// exhaustive and consistent with the installed set") is implemented
// separately under task 4.2; these cover concrete examples and edge cases.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/dependency_classifier.dart';
import '../../../tool/audit/models/enums.dart';

void main() {
  group('classify', () {
    test('returns retainExisting when the candidate is already installed',
        () {
      final decision = classify(
        candidateName: 'flutter_svg',
        candidatePurpose: 'svgRendering',
        installed: const [
          InstalledDependency(packageName: 'flutter_svg', purpose: 'svgRendering'),
        ],
      );

      expect(decision.outcome, DependencyOutcome.retainExisting);
      expect(decision.overlapsWith, isNull);
    });

    test(
        'returns rejectDuplicate naming the overlapping dependency when the '
        'purpose overlaps an installed dependency with a different name',
        () {
      final decision = classify(
        candidateName: 'shadcn_flutter',
        candidatePurpose: 'uiComponentFramework',
        installed: const [
          InstalledDependency(packageName: 'flutter', purpose: 'uiComponentFramework'),
          InstalledDependency(packageName: 'go_router', purpose: 'clientSideRouting'),
        ],
      );

      expect(decision.outcome, DependencyOutcome.rejectDuplicate);
      expect(decision.overlapsWith, 'flutter');
    });

    test(
        'returns recommendNewAddition when not installed and no purpose '
        'overlap exists', () {
      final decision = classify(
        candidateName: 'gap',
        candidatePurpose: 'layoutSpacing',
        installed: const [
          InstalledDependency(packageName: 'flutter_bloc', purpose: 'name:flutter_bloc'),
        ],
      );

      expect(decision.outcome, DependencyOutcome.recommendNewAddition);
      expect(decision.overlapsWith, isNull);
    });

    test('retainExisting takes priority even when another installed '
        'dependency also happens to share the purpose', () {
      final decision = classify(
        candidateName: 'go_router',
        candidatePurpose: 'clientSideRouting',
        installed: const [
          InstalledDependency(packageName: 'go_router', purpose: 'clientSideRouting'),
          InstalledDependency(packageName: 'some_other_router', purpose: 'clientSideRouting'),
        ],
      );

      expect(decision.outcome, DependencyOutcome.retainExisting);
      expect(decision.overlapsWith, isNull);
    });

    test('empty installed set always yields recommendNewAddition', () {
      final decision = classify(
        candidateName: 'lottie',
        candidatePurpose: 'vectorAnimationPlayback',
        installed: const [],
      );

      expect(decision.outcome, DependencyOutcome.recommendNewAddition);
    });
  });

  group('findOverlap', () {
    test('ignores an installed entry with the same name as the candidate',
        () {
      final overlap = findOverlap(
        candidateName: 'shimmer',
        candidatePurpose: 'loadingPlaceholder',
        installed: const [
          InstalledDependency(packageName: 'shimmer', purpose: 'loadingPlaceholder'),
        ],
      );

      expect(overlap, isNull);
    });

    test('returns the first differently-named dependency sharing the purpose',
        () {
      final overlap = findOverlap(
        candidateName: 'phosphor_flutter',
        candidatePurpose: 'vectorIconSet',
        installed: const [
          InstalledDependency(packageName: 'cupertino_icons', purpose: 'vectorIconSet'),
        ],
      );

      expect(overlap?.packageName, 'cupertino_icons');
    });
  });
}
