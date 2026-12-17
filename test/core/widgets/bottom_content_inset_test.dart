import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/bottom_chrome.dart';

void main() {
  Future<double> measure(
    WidgetTester tester, {
    required bool insideShell,
  }) async {
    double? result;
    Widget probe = Builder(builder: (context) {
      result = bottomContentInset(context);
      return const SizedBox.shrink();
    });
    if (insideShell) {
      probe = BottomChromeInset(height: 132, child: probe);
    }
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(bottom: 34)),
        child: Directionality(textDirection: TextDirection.ltr, child: probe),
      ),
    );
    return result!;
  }

  testWidgets('inside the shell the body already reserves the footer, so no '
      'extra room is added', (tester) async {
    expect(await measure(tester, insideShell: true), 0);
  });

  testWidgets('with no shell above, the device bottom inset is reserved',
      (tester) async {
    expect(await measure(tester, insideShell: false), 34);
  });
}
