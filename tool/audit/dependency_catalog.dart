/// Domain data for the Requirement 5 dependency evaluation: the fixed list
/// of 20 candidate libraries, the documented purpose assigned to each, and
/// the documented purposes of installed dependencies that could plausibly
/// overlap one of them.
///
/// This file is deliberately separate from `dependency_classifier.dart`'s
/// pure logic — it is real-world domain knowledge about *this* app's
/// dependencies, not a property that should hold for arbitrary inputs.
library;

import 'dependency_classifier.dart';

/// The 20 candidate libraries named in Requirement 5.1, in the order they
/// appear there, each tagged with the documented purpose used for the
/// Requirement 5.3 overlap check.
///
/// `lucide_icons_flutter`, `phosphor_flutter`, and `font_awesome_flutter`
/// all share the `vectorIconSet` purpose with each other, but per the
/// Icon_System design (lucide -> phosphor -> font_awesome -> material
/// fallback order) they are deliberately added together rather than
/// treated as duplicates of one another — the overlap check in
/// `dependency_classifier.dart` only compares a candidate against the
/// *installed* set, never against other candidates, so this is handled
/// correctly without a special case.
const Map<String, String> candidateLibraryPurposes = {
  'lucide_icons_flutter': 'vectorIconSet',
  'phosphor_flutter': 'vectorIconSet',
  'font_awesome_flutter': 'vectorIconSet',
  'flutter_svg': 'svgRendering',
  'flex_color_scheme': 'colorSchemeGeneration',
  'shadcn_flutter': 'uiComponentFramework',
  'google_fonts': 'typeface',
  'gap': 'layoutSpacing',
  'flutter_animate': 'widgetAnimation',
  'shimmer': 'loadingPlaceholder',
  'lottie': 'vectorAnimationPlayback',
  'rive': 'vectorAnimationPlayback',
  'cached_network_image': 'httpImageCaching',
  'go_router': 'clientSideRouting',
  'flutter_form_builder': 'formFieldBuilder',
  'formz': 'formInputValidation',
  'dropdown_button2': 'dropdownWidget',
  'pinput': 'otpPinInput',
  'easy_debounce': 'callDebouncing',
  'flutter_lints': 'lintRules',
};

/// Fixed order matching Requirement 5.1's listing, used for deterministic
/// report output.
const List<String> candidateLibraryNames = [
  'lucide_icons_flutter',
  'phosphor_flutter',
  'font_awesome_flutter',
  'flutter_svg',
  'flex_color_scheme',
  'shadcn_flutter',
  'google_fonts',
  'gap',
  'flutter_animate',
  'shimmer',
  'lottie',
  'rive',
  'cached_network_image',
  'go_router',
  'flutter_form_builder',
  'formz',
  'dropdown_button2',
  'pinput',
  'easy_debounce',
  'flutter_lints',
];

/// Documented purposes for installed dependencies that are relevant to the
/// Requirement 5.3 overlap check. Only dependencies whose purpose could
/// plausibly overlap a Requirement 5 candidate are tagged here; every other
/// `pubspec.yaml` entry (flutter_bloc, dio, firebase_auth, ...) is outside
/// the scope of this check.
///
/// `flutter` (the SDK dependency declared as `flutter: sdk: flutter`) is
/// tagged `uiComponentFramework` because it supplies the Material widget
/// set that a full third-party UI framework like `shadcn_flutter` would
/// duplicate — see design.md's note under Requirement 6.4 that no full
/// third-party UI component framework may replace existing Flutter/Material
/// widgets.
const Map<String, String> knownInstalledPurposes = {
  'flutter': 'uiComponentFramework',
  'flutter_svg': 'svgRendering',
  'google_fonts': 'typeface',
  'shimmer': 'loadingPlaceholder',
  'cached_network_image': 'httpImageCaching',
  'go_router': 'clientSideRouting',
  'flutter_lints': 'lintRules',
};

/// Builds [InstalledDependency] facts for every declared package name.
///
/// Packages with no entry in [knownInstalledPurposes] are given a purpose
/// unique to their own name (`"name:<packageName>"`) so they can never
/// accidentally match a candidate's purpose — only dependencies whose
/// documented purpose is explicitly known to overlap a candidate are able
/// to trigger [DependencyOutcome.rejectDuplicate].
List<InstalledDependency> buildInstalledDependencyFacts(
  Iterable<String> installedPackageNames,
) {
  return installedPackageNames
      .map((name) => InstalledDependency(
            packageName: name,
            purpose: knownInstalledPurposes[name] ?? 'name:$name',
          ))
      .toList();
}
