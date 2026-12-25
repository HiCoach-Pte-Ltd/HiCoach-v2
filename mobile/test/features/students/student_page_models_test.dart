import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/students/student_page_models.dart';

import '../../support/parse_example.dart';
import '../home/home_screen_test.dart' show deepCopy;

void main() {
  Map<String, dynamic> json() =>
      deepCopy(readExample('coach_student')) as Map<String, dynamic>;

  test('reads the API example', () {
    final page = StudentPage.fromJson(json());
    expect(page.student.name, 'Chloe');
    expect(page.student.earned, r'S$1,120');
    expect(page.packagesOnOffer, isTrue);
    expect(page.note!.text, startsWith('Backhand is getting stronger.'));
    expect(page.note!.savedOn, 'Sat 5 Dec');
    expect(page.comingUp.single.learnerName, 'Chloe');
    expect(page.history.map((h) => h.outcome), [
      r'S$76.12 earned',
      'Cancelled by Lisa',
      r'S$76.12 late cancel',
      'Cancelled for weather',
    ]);
    final first = page.history.first;
    expect(first.startsAt, DateTime.utc(2026, 12, 8, 8));
    expect(first.endsAt, DateTime.utc(2026, 12, 8, 9));
    expect(first.locationName, 'Bishan court 2');
    expect(page.nextPage, isNull);
  });

  test('no note, nothing coming up and no history', () {
    final j = json()
      ..['note'] = null
      ..['coming_up'] = []
      ..['history'] = {'lessons': [], 'next_page': null};
    final page = StudentPage.fromJson(j);
    expect(page.note, isNull);
    expect(page.comingUp, isEmpty);
    expect(page.history, isEmpty);
  });

  test('a later page of history', () {
    final page = HistoryPage.fromJson({
      'lessons': (json()['history'] as Map)['lessons'],
      'next_page': 3,
    });
    expect(page.lessons, hasLength(4));
    expect(page.nextPage, 3);
  });
}
