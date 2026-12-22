// App-level smoke test: the root widget builds and mounts a router-driven
// MaterialApp without throwing.
//
// This replaces the default `flutter create` counter test, which asserted a
// counter UI ("0"/"1" and an `Icons.add` tap target) that this app has never
// rendered.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sks/main.dart';

void main() {
  testWidgets('App smoke test: root widget mounts a MaterialApp',
      (WidgetTester tester) async {
    // `SksApp`'s builder installs a release-style `ErrorWidget.builder`
    // (main.dart). Restore the original before the test ends, or the test
    // framework reports the global as leaked.
    final originalErrorWidgetBuilder = ErrorWidget.builder;
    try {
      // Build our app and trigger a frame.
      await tester.pumpWidget(const SksApp());

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.title, 'SKS');
      expect(app.debugShowCheckedModeBanner, isFalse);

      // Unmount, then let the splash screen's short startup delays drain so
      // no timer outlives the widget tree.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 20));
      expect(tester.takeException(), isNull);
    } finally {
      ErrorWidget.builder = originalErrorWidgetBuilder;
    }
  });
}
