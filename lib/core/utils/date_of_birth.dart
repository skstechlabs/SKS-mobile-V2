import 'package:flutter/services.dart';

/// Date of birth helpers for the profile form. The app shows and sends
/// DOB as DD/MM/YYYY; the backend stores it as a SQL DATE and returns it as
/// an ISO string (e.g. `1990-05-14` or `1990-05-14T00:00:00.000Z`).
class DateOfBirth {
  DateOfBirth._();

  /// Same limits the backend enforces (routes/user.js).
  static const int minAge = 5;
  static const int maxAge = 120;

  static final RegExp _format = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$');

  /// Parses DD/MM/YYYY into a date, or null when the text is not a real
  /// calendar date (e.g. 31/02/2000).
  static DateTime? parse(String? text) {
    final m = _format.firstMatch(text?.trim() ?? '');
    if (m == null) return null;
    final d = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final y = int.parse(m.group(3)!);
    final date = DateTime(y, mo, d);
    if (date.year != y || date.month != mo || date.day != d) return null;
    return date;
  }

  static String format(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.year.toString().padLeft(4, '0')}';

  /// Converts the backend's ISO value to DD/MM/YYYY. The date part is read
  /// as-is (no timezone conversion), so a DATE stored as 1990-05-14 always
  /// shows as 14/05/1990.
  static String? fromApi(Object? value) {
    if (value is! String || value.length < 10) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(value);
    if (m == null) return null;
    return '${m.group(3)}/${m.group(2)}/${m.group(1)}';
  }

  /// Full years between [dob] and [today].
  static int ageOn(DateTime dob, DateTime today) {
    var age = today.year - dob.year;
    if (today.month < dob.month ||
        (today.month == dob.month && today.day < dob.day)) {
      age--;
    }
    return age;
  }

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Earliest and latest DOB the age limits allow, for the date picker.
  static DateTime get firstAllowed {
    final t = _today();
    return DateTime(t.year - maxAge - 1, t.month, t.day + 1);
  }

  static DateTime get lastAllowed {
    final t = _today();
    return DateTime(t.year - minAge, t.month, t.day);
  }

  /// Which rule [text] breaks, or null when it is a valid DOB.
  static DobError? validate(String? text) {
    final t = text?.trim() ?? '';
    if (t.isEmpty) return DobError.required;
    if (!_format.hasMatch(t)) return DobError.format;
    final dob = parse(t);
    if (dob == null) return DobError.invalid;
    final today = _today();
    if (dob.isAfter(today)) return DobError.future;
    final age = ageOn(dob, today);
    if (age < minAge || age > maxAge) return DobError.age;
    return null;
  }
}

enum DobError { required, format, invalid, future, age }

/// Keeps only digits and inserts the slashes as the user types, so typing
/// 14051990 shows 14/05/1990. Max 8 digits.
class DobInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    // A slash is only inserted when a digit follows it, so the text never
    // ends in '/' and backspace always removes a digit.
    var digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 8) digits = digits.substring(0, 8);
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      b.write(digits[i]);
      if ((i == 1 || i == 3) && i != digits.length - 1) b.write('/');
    }
    final text = b.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
