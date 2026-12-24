import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'features/links/group_class_test.dart' show classApp, classId, weeklyExample;
import 'features/links/links_test.dart' show open, tapText;
import 'features/schedule/schedule_support.dart' show deepCopy;
import 'support/coach_screens.dart';
import 'support/fake_api.dart';
import 'support/parse_example.dart';
import 'zz_shot.dart';

TestApp emptyApp() {
  final full = coachApp();
  return TestApp(token: 'tok', now: DateTime.utc(2026, 12, 12, 0, 45), reply: (o) {
    Map<String, dynamic> ex(String n) => deepCopy(readExample(n)) as Map<String, dynamic>;
    final p = o.path.replaceFirst('/api/v1/coach/', '');
    return switch (p) {
      'packages' => jsonReply(200, ex('coach_packages')..['packages'] = []..['links'] = []),
      'promo_codes' => jsonReply(200, ex('coach_promo_codes')..['codes'] = []),
      'holidays' => jsonReply(200, {'holidays': []}),
      'students' => jsonReply(200, {'students': []}),
      'conversations/people' => jsonReply(200, {'people': []}),
      'students/overview' => jsonReply(200, ex('coach_students_overview')..['students'] = []..['count_line'] = '0 students'),
      'students/l1' => jsonReply(200, ex('coach_student')..['coming_up'] = []..['coming_up_classes'] = []..['history'] = []..['next_page'] = null),
      'schedule' => jsonReply(200, ex('coach_schedule')..['lessons'] = []..['group_classes'] = []..['busy'] = []..['holidays'] = []),
      _ => full.adapter.reply(o),
    };
  });
}

void main() {
  for (final (n, r) in [
    ('packages', Routes.settingsPackages), ('promo', Routes.settingsPromoCodes), ('holidays', Routes.holidays),
    ('send', Routes.packageSend), ('newchat', Routes.newChat), ('who', Routes.holidayWho),
    ('students', Routes.students), ('student', Routes.student('l1')),
  ]) {
    phone(n, (t) async { await openCoach(t, emptyApp(), r); await shot(t, n); }, h: n == 'student' ? 1100 : 844);
  }
  phone('week', (t) async {
    await openCoach(t, emptyApp(), Routes.schedule);
    await tapText(t, 'Week'); await shot(t, 'week');
    await tapText(t, 'Day'); await shot(t, 'day');
  }, h: 1300);
  for (final full in [true, false]) {
    phone('class $full', (t) async {
      final d = weeklyExample();
      if (full) {
        final g = d['group_class'] as Map<String, dynamic>;
        for (final c in g['cancel_choices'] as List) {
          (c as Map<String, dynamic>)['reasons'] = [{'reason': 'other', 'label': "I'm not able to make it", 'penalty_line': null}];
        }
      }
      await open(t, classApp(details: d), Routes.groupClass(classId));
      await tapText(t, 'Cancel class');
      await shot(t, 'class-${full ? 'students' : 'nobody'}');
    });
  }
}
