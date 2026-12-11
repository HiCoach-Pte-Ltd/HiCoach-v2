import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/students/students_models.dart';

import '../../support/parse_example.dart';

void main() {
  StudentsOverview example() => StudentsOverview.fromJson(
    readExample('coach_students_overview')! as Map<String, dynamic>,
  );

  test('reads the API example', () {
    final overview = example();
    expect(overview.countLine, '3 students');
    expect(overview.packagesOnOffer, isTrue);
    final chloe = overview.students.firstWhere((s) => s.name == 'Chloe');
    expect(chloe.learnerAge, '9 this year');
    expect(chloe.payerLine, 'Lisa Moh pays');
    expect(chloe.payerFirstName, 'Lisa');
    expect(chloe.lessonsTaught, 14);
    expect(chloe.earned, r'S$1,120');
    expect(chloe.lastLesson, 'Tue 8 Dec');
    expect(chloe.nextLesson, 'Sat 12 Dec, 11:00 am');
    expect(
      chloe.credit.single.line,
      'Lisa has 3 h of tennis credit left, expires 30 Nov 2027',
    );
    expect(chloe.credit.single.packageUsed, 0.7);
    final alex = overview.students.first;
    expect(alex.nextLesson, 'Sat 19 Dec, 9:00 am');
    expect(alex.earned, isNull);
    expect(alex.credit, isEmpty);
  });

  test('matches by the student or who pays', () {
    final students = example().students;
    expect(students.where((s) => s.matches('lisa')).map((s) => s.name), [
      'Chloe',
    ]);
    expect(students.where((s) => s.matches('JAMES')).map((s) => s.name), [
      'James Wong',
    ]);
    expect(students.where((s) => s.matches('zzz')), isEmpty);
    expect(students.where((s) => s.matches('  ')).length, 3);
  });
}
