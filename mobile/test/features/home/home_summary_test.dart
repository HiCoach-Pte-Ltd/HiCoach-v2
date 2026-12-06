import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/home/home_summary.dart';

import '../../support/parse_example.dart';

Map<String, dynamic> example() => Map<String, dynamic>.from(
  readExample('coach_home')! as Map<String, dynamic>,
)..updateAll((_, v) => v is Map ? Map<String, dynamic>.from(v) : v);

void main() {
  test('parses the whole coach_home example', () {
    final s = HomeSummary.fromJson(example());
    expect(s.firstName, 'Daniel');
    expect(s.photoUrl, 'https://hicoach.app/images/coaches/daniel-reyes.jpg');
    expect(s.date, DateTime.utc(2026, 12, 12));
    expect(s.lessons.map((l) => l.learnerName), ['Marcus Tan', 'Chloe']);
    expect(s.earnedCents, 160188);
    expect(s.bookedCents, 76280);
    expect(s.walletCents, 148600);
    expect(s.withdrawBy, DateTime.utc(2026, 12, 12, 15, 59));
    expect(s.paidOn, DateTime.utc(2026, 12, 13));
    expect(s.monthName, 'December');
    expect(s.bestMonthCents, 468984);
    expect(s.requestsWaiting, 4);
    expect(s.calendarConnected, isTrue);
  });

  test('next_lesson is a lesson card or null, and the key is required', () {
    final s = HomeSummary.fromJson(example());
    expect(s.nextLesson?.learnerName, 'Priya Lim');
    expect(s.nextLesson?.startsAt, DateTime.utc(2026, 12, 13));
    final none = example();
    (none['today'] as Map)['next_lesson'] = null;
    expect(HomeSummary.fromJson(none).nextLesson, isNull);
    final missing = example();
    (missing['today'] as Map).remove('next_lesson');
    expect(() => HomeSummary.fromJson(missing), throwsFormatException);
    final wrong = example();
    (wrong['today'] as Map)['next_lesson'] = 'soon';
    expect(() => HomeSummary.fromJson(wrong), throwsFormatException);
  });

  test('null photo, earned and best month are allowed', () {
    final j = example();
    (j['coach'] as Map)['photo_url'] = null;
    (j['month'] as Map)['earned_cents'] = null;
    (j['month'] as Map)['best_month_cents'] = null;
    final s = HomeSummary.fromJson(j);
    expect(s.photoUrl, isNull);
    expect(s.earnedCents, isNull);
    expect(s.bestMonthCents, isNull);
  });

  test('a missing key is a FormatException', () {
    final j = example()..remove('requests_waiting');
    expect(() => HomeSummary.fromJson(j), throwsFormatException);
    final k = example();
    (k['month'] as Map).remove('earned_cents');
    expect(() => HomeSummary.fromJson(k), throwsFormatException);
  });

  test('money must be whole cents, never a float or negative', () {
    final j = example();
    (j['money'] as Map)['wallet_cents'] = 1486.5;
    expect(() => HomeSummary.fromJson(j), throwsFormatException);
    final k = example();
    (k['month'] as Map)['booked_cents'] = -1;
    expect(() => HomeSummary.fromJson(k), throwsFormatException);
  });

  test('a bad lesson card or date is a FormatException', () {
    final j = example();
    ((j['today'] as Map)['lessons'] as List).add({'id': 'x'});
    expect(() => HomeSummary.fromJson(j), throwsFormatException);
    final k = example();
    (k['today'] as Map)['date'] = 'tomorrow';
    expect(() => HomeSummary.fromJson(k), throwsFormatException);
  });
}
