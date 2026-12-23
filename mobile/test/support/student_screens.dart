import 'dart:io';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import 'fake_api.dart';
import 'parse_example.dart';

/// Every page of the student side, by name and address, with an example in
/// docs/api/examples for each (closing an account and Notifications settings
/// say their own words).
final studentScreens = <(String, String)>[
  ('Home', Routes.studentHome),
  ('Find a coach', Routes.studentFind),
  ('Booking', Routes.studentBook('daniel-reyes')),
  ("A coach's packages", Routes.studentCoachPackages('daniel-reyes')),
  ('A review', Routes.studentReview('daniel-reyes')),
  ("A coach's reviews", Routes.studentReviews('daniel-reyes')),
  ('Your card', Routes.studentCard),
  ('A payment to approve', Routes.studentLessonPayment('l1')),
  ('Your packages', Routes.studentPackages),
  ('A package link', Routes.studentPackageLink('K7QM4-XP2RD')),
  ('Lessons', Routes.studentLessons),
  ('History', Routes.studentHistory),
  ('A lesson', Routes.studentLesson('l1')),
  ('A weekly request', Routes.studentWeeklyRequest('l1')),
  ('A lesson link', Routes.studentLink('K7QM4-XP2RD')),
  ('Moving a lesson', Routes.studentMove('l1')),
  ('Weather', Routes.studentWeather('l1')),
  ('A no-show', Routes.studentNoShow('l1')),
  ('A disagreement', Routes.studentDisagreement('l1')),
  ('A disagreement about a class', Routes.studentClassDisagreement('c1', 'p1')),
  ('A skipped week', Routes.studentSkippedWeek('w1')),
  ('A group class', Routes.studentClass('c1')),
  ('A full class', Routes.studentClass('full')),
  ('Messages', Routes.studentMessages),
  ('A chat', Routes.studentChat('daniel-reyes')),
  ('Account', Routes.studentAccount),
  ('Your children', Routes.studentChildren),
  ('WhatsApp number', Routes.studentNumber),
  ('Holidays', Routes.studentHolidays),
  ("A holiday's dates", Routes.studentHolidayChange(_holiday)),
  ('Calendar', Routes.studentCalendar),
  ('Notifications settings', Routes.studentNotifications),
  ('Closing an account', Routes.studentCloseAccount),
  ('Notifications', Routes.studentNotices),
];

final _holiday =
    ((readExample('student_holidays') as Map)['holidays'] as List).first['id']
        as String;

/// The example that answers [path], or null.
String? _exampleFor(String path) {
  if (path == '/api/v1/notifications') return 'notifications';
  const prefix = '/api/v1/student/';
  if (!path.startsWith(prefix)) return null;
  return switch (path.substring(prefix.length).split('/')) {
    ['lessons', 'history'] => 'student_history',
    ['lessons', _] => 'student_lesson',
    ['lessons', _, final page] => 'student_$page',
    ['weekly_requests', _] => 'student_weekly_request',
    ['lesson_links', _] => 'student_lesson_link',
    ['package_links', _] => 'student_package_link',
    ['group_classes', 'full'] => 'student_group_class_full',
    ['group_classes', _, 'disagreements', _] => 'student_disagreement',
    ['group_classes', _] => 'student_group_class',
    ['skipped_weeks', _] => 'student_skipped_week',
    ['coaches', _, 'packages'] => 'student_coach_packages',
    ['coaches', _, 'booking', final step] => 'student_booking_$step',
    ['coaches', _, final page] => 'student_$page',
    ['chats', _] => 'student_chat',
    ['payments', _, _] => 'student_payment',
    ['account_closure'] => 'student_account_closure_ready',
    [final one] => 'student_$one',
    _ => null,
  };
}

/// A parent's app that answers every page's request with its example.
TestApp studentApp() => studentAppWith((_) => null);

/// The same, with [first] asked before the examples.
TestApp studentAppWith(ResponseBody? Function(RequestOptions o) first) =>
    TestApp(
      token: 'tok',
      now: DateTime.utc(2026, 12, 12, 0, 45),
      reply: (RequestOptions o) {
        if (first(o) case final answer?) return answer;
        if (o.path == '/api/v1/me') {
          return jsonReply(200, {
            'user': userJson(sides: ['student']),
          });
        }
        final name = _exampleFor(o.path);
        return name != null &&
                File('../docs/api/examples/$name.json').existsSync()
            ? jsonReply(200, readExample(name))
            : errorReply(404, 'not_found');
      },
    );

/// Opens [route] in [app] and waits for it, with what it asks for answered.
Future<void> openStudent(WidgetTester t, TestApp app, String route) async {
  await app.pump(t);
  app.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
  expect(find.text('Try again'), findsNothing);
  expect(find.textContaining('test message for'), findsNothing);
}

/// One stop of a screen reader: its words, and whether it is a heading.
typedef Spoken = ({String words, bool heading, bool control});

/// What a screen reader reads on the screen, one stop after another.
List<Spoken> spoken(WidgetTester t) {
  final out = <Spoken>[];
  void visit(SemanticsNode node) {
    if (node.isMergedIntoParent) return;
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    final words = [
      data.label,
      data.tooltip,
    ].where((w) => w.isNotEmpty).join('\n');
    final control =
        flags.isButton ||
        flags.isTextField ||
        data.hasAction(SemanticsAction.tap);
    if (!flags.isHidden && (words.isNotEmpty || control)) {
      out.add((words: words, heading: flags.isHeader, control: control));
    }
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}
