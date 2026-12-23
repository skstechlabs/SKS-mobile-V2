/// Whole calendar days from [now]'s date to [date]'s date, ignoring time of
/// day (0 = today, 1 = tomorrow).
///
/// `date.difference(now).inDays` is wrong for this: [now] carries a time of
/// day while sacred-day dates are midnight, so the difference is truncated
/// down and every countdown is one day short (and tomorrow reads as 0 days).
/// Both dates are rebuilt as UTC midnights so a DST change between them
/// cannot produce a 23 or 25 hour "day".
int calendarDaysUntil(DateTime date, DateTime now) {
  final DateTime target = DateTime.utc(date.year, date.month, date.day);
  final DateTime today = DateTime.utc(now.year, now.month, now.day);
  return target.difference(today).inDays;
}
