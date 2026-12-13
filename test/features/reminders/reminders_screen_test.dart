// Widget/unit tests for task 31.5 ("Add non-color status cues and
// announcements") of the ui-modernization-production-readiness spec,
// Phase 5 task group 31 ("Fix accessibility issues").
//
// Audit finding (Requirement 13.6): `RemindersScreen`'s reminder rows
// previously conveyed active/inactive status only through color — an
// orange-vs-grey icon tint and a black-vs-grey title, with no
// accompanying icon-shape or text-label difference. `reminderStatusIcon`
// fixes this by returning a distinct icon per status; the first group
// below confirms that fix directly, without depending on this screen's
// network-backed reminder loading (its `ApiService.getReminders()` call
// never resolves in this test environment — see
// `wallpaper_settings_page_test.dart` for the matching precedent).
//
// Audit finding (Requirement 13.10): `_toggleReminder`/`_deleteReminder`
// surface status changes via a plain `SnackBar`, with no custom
// `SemanticsService.sendAnnouncement` call (unlike `AppFormField`/
// `SuccessFeedback`). The second group confirms this is not a gap:
// Flutter's `SnackBar` always wraps its content in
// `Semantics(liveRegion: true)`, which is what causes assistive
// technology to announce it the moment it becomes visible — exercised
// here using the exact `SnackBar` construction `_toggleReminder` uses.
//
// _Requirements: 13.6, 13.10_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/features/reminders/reminders_screen.dart';

void main() {
  group('reminderStatusIcon (Requirement 13.6)', () {
    test('returns a different icon for active vs inactive status', () {
      expect(reminderStatusIcon(true), isNot(equals(reminderStatusIcon(false))));
    });

    test('returns Icons.alarm when active', () {
      expect(reminderStatusIcon(true), Icons.alarm);
    });

    test('returns Icons.alarm_off when inactive', () {
      expect(reminderStatusIcon(false), Icons.alarm_off);
    });
  });

  group(
      'Reminder status-change SnackBar is announced to screen readers '
      '(Requirement 13.10)', () {
    testWidgets(
        'the enabled/disabled SnackBar shown by _toggleReminder is a live region',
        (tester) async {
      final scaffoldKey = GlobalKey<ScaffoldMessengerState>();

      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: scaffoldKey,
          home: const Scaffold(body: SizedBox()),
        ),
      );

      // Mirrors the SnackBar `_toggleReminder` shows on success: the themed
      // `snackBarTheme` plate (no hand-painted backgroundColor) carrying a
      // leading status icon.
      scaffoldKey.currentState!.showSnackBar(
        const SnackBar(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.alarm_on, size: 20),
              SizedBox(width: 10),
              Expanded(child: Text('Reminder enabled')),
            ],
          ),
          duration: Duration(seconds: 2),
        ),
      );
      await tester.pump();

      // `SnackBar` wraps its content in a `Semantics(liveRegion: true)`
      // widget internally (see `package:flutter/src/material/snack_bar
      // .dart`); checking the widget *configuration* directly (rather than
      // walking the rendered/merged `SemanticsNode` tree) avoids coupling
      // this test to exactly how many transition/transform widgets the
      // framework happens to wrap around that `Semantics` node in a given
      // Flutter version.
      final liveRegionSemantics = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      );
      expect(
        liveRegionSemantics,
        findsWidgets,
        reason:
            'SnackBar must be a live region so its status message is '
            'announced to screen readers at display time',
      );
    });
  });
}
