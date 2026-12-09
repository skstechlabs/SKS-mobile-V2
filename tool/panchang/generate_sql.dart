// ignore_for_file: avoid_print
//
// Generates the T-SQL that seeds the recurring lunar days into
// dbo.spiritual_calendar_events.
//
// The app holds no panchang logic: every sacred day it displays is a row in
// that table. This tool computes the lunar days astronomically so the rows are
// correct without anyone transcribing dates by hand, which is exactly how the
// original seed script ended up with festivals off by 4 to 21 days.
//
// Named festivals (Ugadi, Sankranti, Maha Sivaratri, Diwali, Gurudev Jayanti)
// are NOT emitted here. Their dates need a human almanac decision and they
// live in the hand-maintained festivals section of the seed script.
//
// Usage:
//   dart run tool/panchang/generate_sql.dart 2028
//   dart run tool/panchang/generate_sql.dart 2026 2028
//   dart run tool/panchang/generate_sql.dart 2028 --out=docs/sql/lunar_2028.sql
//
// Writes to docs/sql/lunar_days_<span>.sql unless --out is given.

import 'dart:io';

import 'engine/lunar_days.dart';

/// Presentation for each observance. `emoji` and `colorHex` are read straight
/// from the row by the Flutter client, so they belong in the data.
class _Presentation {
  const _Presentation({
    required this.titleEn,
    required this.titleTe,
    required this.descriptionEn,
    required this.descriptionTe,
    required this.emoji,
    required this.colorHex,
    required this.eventType,
    required this.reminderDays,
    required this.isReminder,
  });

  final String titleEn;
  final String titleTe;
  final String descriptionEn;
  final String descriptionTe;
  final String emoji;
  final String colorHex;
  final String eventType;
  final int reminderDays;
  final bool isReminder;
}

const Map<LunarDayKind, _Presentation> _presentation =
    <LunarDayKind, _Presentation>{
  LunarDayKind.ekadashi: _Presentation(
    titleEn: 'Ekadashi',
    titleTe: 'ఏకాదశి',
    descriptionEn: 'The eleventh lunar day, kept with fasting and remembrance.',
    descriptionTe: 'పదకొండవ తిథి. ఉపవాసం మరియు స్మరణతో ఆచరిస్తారు.',
    emoji: '🌿',
    colorHex: '#2E7D32',
    eventType: 'ekadashi',
    reminderDays: 1,
    isReminder: true,
  ),
  LunarDayKind.pradosham: _Presentation(
    titleEn: 'Pradosham',
    titleTe: 'ప్రదోషం',
    descriptionEn:
        'The thirteenth lunar day, sacred to Lord Shiva at twilight.',
    descriptionTe: 'పదమూడవ తిథి. సంధ్యా సమయంలో శివునికి ప్రీతికరం.',
    emoji: '🪔',
    colorHex: '#8D6E63',
    eventType: 'pradosham',
    reminderDays: 1,
    isReminder: false,
  ),
  LunarDayKind.masaShivaratri: _Presentation(
    titleEn: 'Masa Sivaratri',
    titleTe: 'మాస శివరాత్రి',
    descriptionEn: 'The monthly night of Shiva, the night before the new moon.',
    descriptionTe: 'ప్రతి మాసపు శివరాత్రి. అమావాస్యకు ముందు రాత్రి.',
    emoji: '🕉️',
    colorHex: '#5C35B0',
    eventType: 'masa_sivaratri',
    reminderDays: 1,
    isReminder: true,
  ),
  LunarDayKind.amavasya: _Presentation(
    titleEn: 'Amavasya',
    titleTe: 'అమావాస్య',
    descriptionEn: 'New moon, kept for ancestral remembrance.',
    descriptionTe: 'అమావాస్య. పితృ స్మరణకు పవిత్రమైన రోజు.',
    emoji: '🌑',
    colorHex: '#37474F',
    eventType: 'lunar',
    reminderDays: 1,
    isReminder: false,
  ),
  LunarDayKind.pournami: _Presentation(
    titleEn: 'Pournami',
    titleTe: 'పూర్ణిమ',
    descriptionEn: 'Full moon, kept with worship and charity.',
    descriptionTe: 'పూర్ణిమ. పూజ మరియు దానధర్మాలకు పవిత్రమైన రోజు.',
    emoji: '🌕',
    colorHex: '#D4A017',
    eventType: 'lunar',
    reminderDays: 1,
    isReminder: false,
  ),
};

/// Doubles single quotes so a literal cannot terminate the T-SQL string early.
/// None of the strings above contain an apostrophe today, but a future edit
/// might, and an unescaped one would be a syntax error at best.
String _sqlLiteral(String value) => "N'${value.replaceAll("'", "''")}'";

String _isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

void main(List<String> args) {
  final positional = args.where((a) => !a.startsWith('--')).toList();
  final outFlag = args.firstWhere(
    (a) => a.startsWith('--out='),
    orElse: () => '',
  );

  if (positional.isEmpty) {
    stderr.writeln('usage: dart run tool/panchang/generate_sql.dart '
        '<firstYear> [lastYear] [--out=path.sql]');
    exitCode = 64;
    return;
  }

  final firstYear = int.parse(positional[0]);
  final lastYear = positional.length > 1 ? int.parse(positional[1]) : firstYear;
  if (lastYear < firstYear) {
    stderr.writeln('lastYear must not precede firstYear');
    exitCode = 64;
    return;
  }

  final days = lunarDaysBetween(
    DateTime(firstYear, 1, 1),
    DateTime(lastYear, 12, 31),
  );

  final out = StringBuffer();
  final span = firstYear == lastYear ? '$firstYear' : '$firstYear-$lastYear';

  out.writeln('/* ${'=' * 74}');
  out.writeln('   Recurring lunar days $span '
      '— dbo.spiritual_calendar_events');
  out.writeln('   GENERATED FILE. Do not hand-edit.');
  out.writeln('');
  out.writeln('   Produced by: dart run tool/panchang/generate_sql.dart '
      '$firstYear'
      '${firstYear == lastYear ? '' : ' $lastYear'}');
  out.writeln('   Reference observer: ${hyderabad.name} '
      '(${hyderabad.latitude} N, ${hyderabad.longitude} E, '
      'UTC+${hyderabad.utcOffsetHours})');
  out.writeln('   Rule: the tithi running at sunrise, except Masa Sivaratri,');
  out.writeln('         which is the civil day before each Amavasya.');
  out.writeln('   Rows: ${days.length}');
  out.writeln('');
  out.writeln('   Idempotent: MERGE on (event_date, title_en). Safe to');
  out.writeln('   re-run, and it will not disturb hand-entered festivals.');
  out.writeln('');
  out.writeln('   Named festivals are NOT in this file. They need an almanac');
  out.writeln('   decision and live in the hand-maintained seed script.');
  out.writeln('   ${'=' * 74} */');
  out.writeln('');
  out.writeln('SET NOCOUNT ON;');
  out.writeln('SET XACT_ABORT ON;');
  out.writeln('GO');
  out.writeln('');
  out.writeln('BEGIN TRANSACTION;');
  out.writeln('');
  out.writeln('DECLARE @lunar TABLE (');
  out.writeln('    title_en       NVARCHAR(200) NOT NULL,');
  out.writeln('    title_te       NVARCHAR(200) NOT NULL,');
  out.writeln('    description_en NVARCHAR(500) NULL,');
  out.writeln('    description_te NVARCHAR(500) NULL,');
  out.writeln('    event_date     DATE          NOT NULL,');
  out.writeln('    event_type     NVARCHAR(50)  NOT NULL,');
  out.writeln('    emoji          NVARCHAR(20)  NULL,');
  out.writeln('    color_hex      NVARCHAR(10)  NULL,');
  out.writeln('    is_reminder    BIT           NOT NULL,');
  out.writeln('    reminder_days  INT           NOT NULL,');
  out.writeln('    repeat_yearly  BIT           NOT NULL');
  out.writeln(');');
  out.writeln('');
  out.writeln('INSERT INTO @lunar');
  out.writeln('    (title_en, title_te, description_en, description_te,');
  out.writeln('     event_date, event_type, emoji, color_hex,');
  out.writeln('     is_reminder, reminder_days, repeat_yearly)');
  out.writeln('VALUES');

  var currentMonth = '';
  final rows = <String>[];
  for (final day in days) {
    final p = _presentation[day.kind]!;
    final month =
        '${day.date.year}-${day.date.month.toString().padLeft(2, '0')}';
    if (month != currentMonth) {
      currentMonth = month;
      rows.add('-- $month');
    }
    final marginal = day.isBoundaryMarginal
        ? '   -- near a tithi boundary; verify against your almanac'
        : '';
    rows.add(' (${_sqlLiteral(p.titleEn)}, ${_sqlLiteral(p.titleTe)}, '
        '${_sqlLiteral(p.descriptionEn)}, ${_sqlLiteral(p.descriptionTe)}, '
        "'${_isoDate(day.date)}', ${_sqlLiteral(p.eventType)}, "
        '${_sqlLiteral(p.emoji)}, ${_sqlLiteral(p.colorHex)}, '
        '${p.isReminder ? 1 : 0}, ${p.reminderDays}, 0),$marginal');
  }

  // Trim the trailing comma on the final VALUES row.
  for (var i = rows.length - 1; i >= 0; i--) {
    if (rows[i].trimLeft().startsWith('--')) continue;
    // replaceFirstMapped, not replaceFirst: Dart's String replacement is
    // literal and would emit a bare "$1" rather than the captured comment.
    rows[i] = rows[i].replaceFirstMapped(
      RegExp(r'\),(\s*--.*)?$'),
      (match) => ');${match[1] ?? ''}',
    );
    break;
  }
  rows.forEach(out.writeln);

  out.writeln('');
  out.writeln('MERGE dbo.spiritual_calendar_events AS target');
  out.writeln('USING @lunar AS source');
  out.writeln('    ON  target.event_date = source.event_date');
  out.writeln('    AND target.title_en   = source.title_en');
  out.writeln('WHEN MATCHED THEN UPDATE SET');
  out.writeln('    target.title_te       = source.title_te,');
  out.writeln('    target.description_en = source.description_en,');
  out.writeln('    target.description_te = source.description_te,');
  out.writeln('    target.event_type     = source.event_type,');
  out.writeln('    target.emoji          = source.emoji,');
  out.writeln('    target.color_hex      = source.color_hex,');
  out.writeln('    target.is_reminder    = source.is_reminder,');
  out.writeln('    target.reminder_days  = source.reminder_days,');
  out.writeln('    target.repeat_yearly  = source.repeat_yearly,');
  out.writeln('    target.is_active      = 1');
  out.writeln('WHEN NOT MATCHED BY TARGET THEN');
  out.writeln('    INSERT (title_en, title_te, description_en, '
      'description_te,');
  out.writeln('            event_date, event_type, emoji, color_hex,');
  out.writeln('            is_reminder, reminder_days, repeat_yearly, '
      'is_active)');
  out.writeln('    VALUES (source.title_en, source.title_te,');
  out.writeln('            source.description_en, source.description_te,');
  out.writeln('            source.event_date, source.event_type,');
  out.writeln('            source.emoji, source.color_hex,');
  out.writeln('            source.is_reminder, source.reminder_days,');
  out.writeln('            source.repeat_yearly, 1);');
  out.writeln('');
  out.writeln("PRINT N'Lunar days $span: merged ' + "
      "CAST(@@ROWCOUNT AS NVARCHAR(10)) + N' rows.';");
  out.writeln('');
  out.writeln('COMMIT TRANSACTION;');
  out.writeln('GO');
  out.writeln('');
  out.writeln('/* Verification. Expect ${days.length} rows for $span, and no');
  out.writeln('   \'?\' in title_te or emoji. */');
  out.writeln('SELECT event_type, COUNT(*) AS rows_loaded');
  out.writeln('FROM dbo.spiritual_calendar_events');
  out.writeln('WHERE is_active = 1');
  out.writeln("  AND event_date BETWEEN '$firstYear-01-01' "
      "AND '$lastYear-12-31'");
  out.writeln("  AND event_type IN (N'lunar', N'ekadashi', N'pradosham', "
      "N'masa_sivaratri')");
  out.writeln('GROUP BY event_type;');
  out.writeln('');
  out.writeln('SELECT COUNT(*) AS mojibake_rows');
  out.writeln('FROM dbo.spiritual_calendar_events');
  out.writeln("WHERE title_te LIKE N'%?%' OR emoji LIKE N'%?%';");
  out.writeln('GO');

  // Written from inside the program rather than via shell redirection,
  // because `dart run` prints a build-hook banner to stdout that would
  // otherwise land at the top of the .sql file and break it.
  final outPath = outFlag.isNotEmpty
      ? outFlag.substring('--out='.length)
      : 'docs/sql/lunar_days_$span.sql';
  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsStringSync(out.toString());
  stderr.writeln('wrote $outPath');

  final counts = <LunarDayKind, int>{};
  for (final d in days) {
    counts[d.kind] = (counts[d.kind] ?? 0) + 1;
  }
  stderr.writeln('generated ${days.length} rows for $span');
  counts.forEach((kind, n) => stderr.writeln('  ${kind.name}: $n'));
  final marginal = days.where((d) => d.isBoundaryMarginal).length;
  stderr.writeln('  near a tithi boundary (flagged in comments): $marginal');
}
