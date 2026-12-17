import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/app_bar_title.dart';

void main() {
  const String title = 'Manage Profiles';

  Future<void> pump(WidgetTester tester, double scale) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(
              toolbarHeight: appBarToolbarHeight(context),
              title: const AppBarTitleText(title,
                  style: TextStyle(fontSize: kAppBarTitleFontSize)),
              actions: const [SizedBox(width: 48)],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('1.0x: the toolbar is exactly the stock height', (tester) async {
    await pump(tester, 1.0);
    expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight);
  });

  for (final double scale in <double>[1.35, 2.0]) {
    testWidgets('$scale: the title wraps, is never ellipsized and stays '
        'inside the toolbar', (tester) async {
      await pump(tester, scale);
      expect(tester.takeException(), isNull);
      final RenderParagraph p = tester.renderObject(find.text(title));
      expect(p.didExceedMaxLines, isFalse,
          reason: 'title needs more than $kAppBarTitleMaxLines lines');
      final Rect toolbar = tester.getRect(find.byType(AppBar));
      final Rect text = tester.getRect(find.text(title));
      expect(text.top, greaterThanOrEqualTo(toolbar.top - 0.5));
      expect(text.bottom, lessThanOrEqualTo(toolbar.bottom + 0.5));
      expect(toolbar.height, greaterThan(kToolbarHeight));
    });
  }
}
