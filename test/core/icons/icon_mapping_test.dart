import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_mapping.dart';

void main() {
  group('IconMapping.resolve', () {
    test('selects lucide when present, regardless of other entries', () {
      const mapping = IconMapping(
        id: 'nav.home',
        defaultSemanticLabel: 'Home',
        lucideName: 'house',
        phosphorName: 'house-simple',
        fontAwesomeName: 'house',
        materialSymbolName: 'home',
      );

      expect(
        mapping.resolve(),
        const ResolvedIconSelection(IconLibrary.lucide, 'house'),
      );
    });

    test('falls back to phosphor when lucide is absent', () {
      const mapping = IconMapping(
        id: 'nav.home',
        defaultSemanticLabel: 'Home',
        phosphorName: 'house-simple',
        fontAwesomeName: 'house',
        materialSymbolName: 'home',
      );

      expect(
        mapping.resolve(),
        const ResolvedIconSelection(IconLibrary.phosphor, 'house-simple'),
      );
    });

    test('falls back to fontAwesome when lucide and phosphor are absent', () {
      const mapping = IconMapping(
        id: 'nav.home',
        defaultSemanticLabel: 'Home',
        fontAwesomeName: 'house',
        materialSymbolName: 'home',
      );

      expect(
        mapping.resolve(),
        const ResolvedIconSelection(IconLibrary.fontAwesome, 'house'),
      );
    });

    test('falls back to material when no other library has an entry', () {
      const mapping = IconMapping(
        id: 'nav.home',
        defaultSemanticLabel: 'Home',
        materialSymbolName: 'home',
      );

      expect(
        mapping.resolve(),
        const ResolvedIconSelection(IconLibrary.material, 'home'),
      );
    });

    test('requires at least one icon name to be supplied', () {
      expect(
        () => IconMapping(id: 'nav.unknown', defaultSemanticLabel: 'Unknown'),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('ResolvedIconSelection', () {
    test('equality and hashCode are value-based', () {
      const a = ResolvedIconSelection(IconLibrary.material, 'home');
      const b = ResolvedIconSelection(IconLibrary.material, 'home');
      const c = ResolvedIconSelection(IconLibrary.material, 'settings');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
    });

    test('toString reports library and name', () {
      const selection = ResolvedIconSelection(IconLibrary.lucide, 'house');
      expect(selection.toString(), 'lucide:house');
    });
  });
}
