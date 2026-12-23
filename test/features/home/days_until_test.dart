import 'package:flutter_test/flutter_test.dart';
import 'package:sks/features/home/days_until.dart';

void main() {
  // The backend sends midnight UTC; home_page rebuilds it as a plain date.
  final DateTime anniversary = DateTime(2026, 12, 27);

  test('counts calendar days regardless of time of day', () {
    expect(calendarDaysUntil(anniversary, DateTime(2026, 12, 23, 0, 0)), 4);
    expect(calendarDaysUntil(anniversary, DateTime(2026, 12, 23, 14, 30)), 4);
    expect(calendarDaysUntil(anniversary, DateTime(2026, 12, 23, 23, 59)), 4);
    expect(calendarDaysUntil(anniversary, DateTime(2026, 12, 22, 9, 0)), 5);
  });

  test('tomorrow is 1 day, today is 0, past is negative', () {
    expect(calendarDaysUntil(DateTime(2026, 12, 23), DateTime(2026, 12, 22, 18)),
        1);
    expect(calendarDaysUntil(DateTime(2026, 12, 22), DateTime(2026, 12, 22, 18)),
        0);
    expect(calendarDaysUntil(DateTime(2026, 12, 21), DateTime(2026, 12, 22, 1)),
        -1);
  });

  test('works across month and year boundaries', () {
    expect(calendarDaysUntil(DateTime(2027, 1, 1), DateTime(2026, 12, 29, 20)),
        3);
    expect(calendarDaysUntil(DateTime(2027, 2, 6), DateTime(2027, 1, 7, 13)),
        30);
  });
}
