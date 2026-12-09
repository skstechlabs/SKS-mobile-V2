// ignore_for_file: avoid_print
//
// Prints the computed lunar calendar so the dates can be checked by eye
// against a printed panchangam. Diagnostic only; nothing in the app imports
// this.
//
// Usage:
//   dart run tool/panchang/print_lunar_days.dart                 # next 12 months
//   dart run tool/panchang/print_lunar_days.dart 2026-12-01 400  # explicit
//   dart run tool/panchang/print_lunar_days.dart 2026-12-01 400 shivaratri

import 'dart:io';

import 'engine/lunar_days.dart';

const Map<LunarDayKind, String> _labels = <LunarDayKind, String>{
  LunarDayKind.pournami: 'Pournami',
  LunarDayKind.amavasya: 'Amavasya',
  LunarDayKind.ekadashi: 'Ekadashi',
  LunarDayKind.pradosham: 'Pradosham',
  LunarDayKind.masaShivaratri: 'Masa Shivaratri',
};

const List<String> _weekdays = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

String _ruleLabel(TithiDayRule rule) {
  switch (rule) {
    case TithiDayRule.currentAtSunrise:
      return 'sunrise';
    case TithiDayRule.skippedTithi:
      return 'kshaya ';
    case TithiDayRule.nightBeforeAmavasya:
      return 'pre-new';
  }
}

String _fmt(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')} ${_weekdays[d.weekday - 1]}';

void main(List<String> args) {
  final start = args.isNotEmpty
      ? DateTime.parse(args[0])
      : DateTime.now().subtract(const Duration(days: 1));
  final days = args.length > 1 ? int.parse(args[1]) : 366;
  final filter = args.length > 2 ? args[2].toLowerCase() : null;

  final end = start.add(Duration(days: days));
  final all = lunarDaysBetween(start, end);

  final shown = filter == null
      ? all
      : all
          .where((d) =>
              d.kind.name.toLowerCase().contains(filter) ||
              _labels[d.kind]!.toLowerCase().contains(filter))
          .toList();

  stdout.writeln('Reference observer: ${hyderabad.name} (tithi at sunrise)');
  stdout.writeln('Window: ${_fmt(start)} .. ${_fmt(end)}');
  if (filter != null) stdout.writeln('Filter: $filter');
  stdout.writeln('');
  stdout.writeln('date             observance        tithi  rule  margin');
  stdout.writeln('-' * 62);

  for (final day in shown) {
    final flag = day.isBoundaryMarginal ? ' <- near boundary' : '';
    stdout.writeln(
      '${_fmt(day.date).padRight(16)} '
      '${_labels[day.kind]!.padRight(17)} '
      '${day.tithi.toString().padLeft(3)}   '
      '${_ruleLabel(day.rule)} '
      '${day.minutesFromSunriseToBoundary.toStringAsFixed(0).padLeft(5)}m'
      '$flag',
    );
  }

  stdout.writeln('');
  for (final kind in LunarDayKind.values) {
    final count = all.where((d) => d.kind == kind).length;
    stdout.writeln('${_labels[kind]!.padRight(17)} $count');
  }

  // The defining property: Masa Shivaratri is the tithi immediately before
  // Amavasya, so every one must be followed by an Amavasya within two days
  // (two rather than one, because either tithi can be kshaya).
  final amavasya = all
      .where((d) => d.kind == LunarDayKind.amavasya)
      .map((d) => d.date)
      .toSet();
  var unpaired = 0;
  for (final s in all.where((d) => d.kind == LunarDayKind.masaShivaratri)) {
    final next = s.date.add(const Duration(days: 1));
    final after = s.date.add(const Duration(days: 2));
    if (!amavasya.contains(next) && !amavasya.contains(after)) {
      unpaired++;
      stdout.writeln('WARNING: Masa Shivaratri ${_fmt(s.date)} '
          'has no Amavasya within 2 days');
    }
  }
  stdout.writeln('');
  stdout.writeln(unpaired == 0
      ? 'OK: every Masa Shivaratri is immediately followed by an Amavasya.'
      : 'FAIL: $unpaired unpaired Masa Shivaratri entries.');
}
