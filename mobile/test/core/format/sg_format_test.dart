import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/format/sg_format.dart';

void main() {
  test('money', () {
    expect(SgFormat.money(8000), 'S\$80');
    expect(SgFormat.spoken('-S\$80 pending'), 'minus S\$80 pending');
    expect(SgFormat.spoken('May · −S\$76.12'), 'May · minus S\$76.12');
    expect(SgFormat.spoken('S\$80, 7-8 am'), 'S\$80, 7-8 am');
    expect(SgFormat.money(148600), 'S\$1,486');
    expect(SgFormat.money(9650), 'S\$96.50');
    expect(SgFormat.money(0), 'S\$0');
    expect(SgFormat.money(5), 'S\$0.05');
  });

  test('negative money is refused', () {
    expect(() => SgFormat.money(-1), throwsArgumentError);
  });

  test('times are Singapore time', () {
    final utc = DateTime.utc(2026, 12, 12, 1, 0); // 9:00 am in Singapore
    expect(SgFormat.time(SgFormat.toSingapore(utc)), '9:00 am');
    expect(SgFormat.day(SgFormat.toSingapore(utc)), 'Sat 12 Dec');
  });

  test('12-hour edges and the date rolling over', () {
    String t(DateTime d) => SgFormat.time(SgFormat.toSingapore(d));
    expect(t(DateTime.utc(2026, 12, 11, 16, 0)), '12:00 am'); // midnight SG
    expect(t(DateTime.utc(2026, 12, 12, 4, 5)), '12:05 pm');
    expect(t(DateTime.utc(2026, 12, 12, 15, 30)), '11:30 pm');
    // 11:30 pm UTC on the 12th is already the 13th in Singapore.
    expect(
      SgFormat.day(SgFormat.toSingapore(DateTime.utc(2026, 12, 12, 23, 30))),
      'Sun 13 Dec',
    );
  });

  test('a range names am or pm once, unless it crosses noon', () {
    String range(int from, int to) => SgFormat.times(
      DateTime.utc(2026, 12, 12, from),
      DateTime.utc(2026, 12, 12, to),
    );
    expect(range(9, 10), '9:00 to 10:00 am');
    expect(range(17, 18), '5:00 to 6:00 pm');
    expect(range(11, 12), '11:00 am to 12:00 pm');
  });

  test('does not depend on the device time zone', () {
    // The same instant, as an offset string and as a device-local DateTime.
    final fromApi = DateTime.parse('2026-12-12T09:00:00+08:00');
    final local = fromApi.toLocal();
    for (final d in [fromApi, local]) {
      expect(SgFormat.time(SgFormat.toSingapore(d)), '9:00 am');
      expect(SgFormat.day(SgFormat.toSingapore(d)), 'Sat 12 Dec');
    }
  });

  // The tests run in UTC, where a phone's own time and UTC are the same, so a
  // screen that used the phone's would pass them.
  test("only what is about the phone itself uses the phone's time zone", () {
    final own = RegExp(
      r'\.toLocal\(|\bDateTime\(|DateTime\.now\b|timeZoneOffset|TimeOfDay',
    );
    final found = <String, int>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final uses = [
        for (final line in file.readAsLinesSync())
          if (!line.trimLeft().startsWith('//')) ...own.allMatches(line),
      ];
      if (uses.isNotEmpty) found[file.path] = uses.length;
    }
    expect(found, {
      // The clock itself, and how far the phone is from Singapore.
      'lib/app/providers.dart': 3,
      // The number an alarm's notice has on the phone.
      'lib/core/push/firebase_push_phone.dart': 1,
      // An all-day event is on the days the phone's calendar shows.
      'lib/core/calendar/phone_calendar.dart': 2,
    }, reason: 'Every time is Singapore time: use SgFormat or DateTime.utc.');
  });

  test("a past day of an earlier year says its year, by Singapore's clock", () {
    final day = DateTime.utc(2026, 12, 31);
    // 11:59 pm on 31 December and midnight on 1 January, in Singapore.
    expect(
      SgFormat.pastDay(day, DateTime.utc(2026, 12, 31, 15, 59)),
      'Thu 31 Dec',
    );
    expect(
      SgFormat.pastDay(day, DateTime.utc(2026, 12, 31, 16)),
      'Thu 31 Dec 2026',
    );
    expect(
      SgFormat.pastDay(DateTime.utc(2027), DateTime.utc(2026, 12, 31)),
      'Fri 1 Jan',
    );
  });

  test('length of a lesson', () {
    expect(SgFormat.length(const Duration(minutes: 60)), '1 h');
    expect(SgFormat.length(const Duration(minutes: 120)), '2 h');
    expect(SgFormat.length(const Duration(minutes: 45)), '45 min');
    expect(SgFormat.length(const Duration(minutes: 90)), '1 h 30 min');
  });

  test('series label', () {
    expect(SgFormat.everyWeekday(1), 'Every Mon');
    expect(SgFormat.everyWeekday(6), 'Every Sat');
    expect(SgFormat.everyWeekday(7), 'Every Sun');
    expect(() => SgFormat.everyWeekday(0), throwsArgumentError);
    expect(() => SgFormat.everyWeekday(8), throwsArgumentError);
  });

  test('a sentence keeps each date and time in it whole', () {
    expect(
      SgFormat.wholeDates('Asked to move to Sun 13 Dec, 7:00 am, with 2 more.'),
      'Asked to move to Sun\u00A013\u00A0Dec, 7:00\u00A0am, with 2 more.',
    );
    expect(SgFormat.wholeDates('Every Wednesday.'), 'Every Wednesday.');
  });
}
