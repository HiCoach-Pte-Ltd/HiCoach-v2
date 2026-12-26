import 'dart:io';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import 'fake_api.dart';
import 'parse_example.dart';

/// Every page of the coach side that opens from its address alone, by name,
/// with an example in docs/api/examples for each. The holiday review and done
/// pages need dates picked first: holiday_change_screens_test.dart and
/// holiday_screens_test.dart open those.
final coachScreens = <(String, String)>[
  ('Home', Routes.home),
  ('Schedule', Routes.schedule),
  ('Requests', Routes.scheduleRequests),
  ('Students', Routes.students),
  ('A student', Routes.student('l1')),
  ('Messages', Routes.messages),
  ('New message', Routes.newChat),
  ('A chat', Routes.chat('c1')),
  ('Wallet', Routes.wallet),
  ('Earnings', Routes.earnings),
  ('Stats', Routes.stats),
  ('A lesson', Routes.lesson('l1')),
  ('A lesson cancelled late', Routes.lesson('late')),
  ('Moving a lesson', Routes.reschedule('l1')),
  ('A group class', Routes.groupClass('c1')),
  ('New lesson', Routes.lessonLink),
  ('Invite', Routes.invite),
  ('Set a holiday', Routes.holiday),
  ('Who is away', Routes.holidayWho),
  ("A student's holiday", Routes.studentHolidayDates),
  ('Students away', Routes.studentsAway),
  ('Your holidays', Routes.holidays),
  ('A holiday', Routes.holidayDetails(_holiday)),
  ('The daily briefing', Routes.briefing),
  ('Notifications', Routes.notices),
  ('Set-up', Routes.setup),
  ('Set-up: sport', Routes.setupSport),
  ('Set-up: photo', Routes.setupPhoto),
  ('Set-up: rate', Routes.setupRate),
  ('Set-up: hours', Routes.setupHours),
  ('Settings', Routes.settings),
  ('Rates', Routes.settingsRates),
  ('A price change', Routes.priceChange(_sport)),
  ('Class rates', Routes.classRates(_sport)),
  ('WhatsApp number', Routes.settingsNumber),
  ('Bank account', Routes.settingsBankAccount),
  ('Your ID', Routes.settingsIdCheck),
  ('Calendar', Routes.settingsCalendar),
  ('Notifications settings', Routes.settingsNotifications),
  ('Reviews', Routes.settingsReviews),
  ('Promo codes', Routes.settingsPromoCodes),
  ('New promo code', Routes.settingsPromoCodeNew),
  ('Packages', Routes.settingsPackages),
  ('New package', Routes.packageNew),
  ('A package', Routes.packageEdit(_package)),
  ('Send a package', Routes.packageSend),
  ('Closing an account', Routes.settingsCloseAccount),
];

final _sport =
    ((readExample('coach_sports')! as Map)['sports'] as List).first['id']
        as String;

final _holiday =
    ((readExample('coach_holidays')! as Map)['holidays'] as List).first['id']
        as String;

final _package =
    ((readExample('coach_packages')! as Map)['packages'] as List).first['id']
        as String;

/// The wallet once a bank account is in, whose row has "Change".
Map<String, Object?> _wallet() => {
  ...readExample('coach_wallet')! as Map<String, Object?>,
  'bank_account': {
    'needed': false,
    'line': 'Withdrawals go to your DBS / POSB account ending 4321.',
  },
};

/// Credit was given back after it was cancelled late, which has "Change" too.
Object? _cancelledLate() {
  final answer =
      readExample('coach_lesson_cancelled_late')! as Map<String, Object?>;
  final cancellation = answer['cancellation']! as Map<String, Object?>;
  cancellation['waived_line'] =
      'Waived Sat 12 Dec: 0.5 credits refunded to James.';
  (cancellation['waiver']! as Map<String, Object?>)['current_minutes'] = 30;
  return answer;
}

const _chloe = {
  'learner_id': 'l1',
  'payer_id': 'p1',
  'name': 'Lisa Moh',
  'learner_name': 'Chloe',
  'learner_age': '9 this year',
  'line': 'Parent of Chloe',
  'for_child': true,
};

/// Answers with no example of their own.
const _small = <String, Object?>{
  '/api/v1/notifications/unread': {'unread': 2},
  '/api/v1/me/notifications': {
    'coach': true,
    'daily_briefing': true,
    'review_notices': true,
  },
  '/api/v1/coach/conversations/unread': {'unread': 2},
  '/api/v1/coach/students': {
    'students': [_chloe],
  },
  '/api/v1/coach/conversations/people': {
    'people': [
      {
        'id': 'p1',
        'name': 'Lisa Moh',
        'line': 'Parent of Chloe',
        'conversation_id': null,
      },
    ],
  },
  '/api/v1/coach/student_holidays': {'holidays': <Object?>[]},
  '/api/v1/coach/lesson_links/next_free': {
    'starts_at': '2026-12-14T17:00:00+08:00',
  },
  '/api/v1/coach/lesson_links/check': {
    'refusal': null,
    'warnings': ['Outside your weekly hours.'],
    'price': r'S$80',
    'price_line': 'No distance charge.',
    'hourly_rate_cents': 8000,
    'usual_hourly_rate_cents': 8000,
  },
  '/api/v1/coach/invited_students': {
    'booking_page': {
      'slug': 'daniel-reyes',
      'url': 'https://hicoach.app/daniel-reyes',
      'shown': 'hicoach.app/daniel-reyes',
      'message':
          "Hi, I've moved my bookings to HiCoach. Book your next lesson with "
          'me here: hicoach.app/daniel-reyes',
    },
    'students': [
      {
        'id': 's1',
        'name': 'Marcus Tan',
        'mobile': '+6591234567',
        'sent': false,
        'message':
            "Hi Marcus, I've moved my bookings to HiCoach. Book your next "
            'lesson with me here: hicoach.app/daniel-reyes',
        'whatsapp_url': 'https://wa.me/6591234567?text=Hi%20Marcus',
      },
    ],
    'sent_count': 0,
  },
};

/// What answers [path], or null: an example, or a small answer of its own.
Object? _answerTo(String path) {
  if (_small[path] case final answer?) return answer;
  if (path == '/api/v1/notifications') return readExample('notifications');
  const prefix = '/api/v1/coach/';
  if (path == '${prefix}wallet') return _wallet();
  if (path == '${prefix}lessons/late') return _cancelledLate();
  if (!path.startsWith(prefix)) return null;
  final name = switch (path.substring(prefix.length).split('/')) {
    ['students'] => null,
    ['students', 'overview'] => 'coach_students_overview',
    ['students', _] => 'coach_student',
    ['conversations', _] => 'coach_conversation',
    ['lessons', _] => 'coach_lesson',
    ['lessons', _, final page] => 'coach_$page',
    ['group_classes', _] => 'coach_group_class',
    ['sports', _, final page] => 'coach_$page',
    ['account_closure'] => 'coach_account_closure_ready',
    ['packages', 'preview'] => 'coach_package_preview',
    [final one] => 'coach_$one',
    _ => null,
  };
  if (name != null && File('../docs/api/examples/$name.json').existsSync()) {
    return readExample(name);
  }
  return null;
}

/// A coach's app that answers every page's request with its example.
TestApp coachApp() => coachAppWith((_) => null);

/// The same, with [first] asked before the examples.
TestApp coachAppWith(
  ResponseBody? Function(RequestOptions o) first, {
  String? token = 'tok',
  bool android = false,
  DateTime? now,
  List<Override> overrides = const [],
}) => TestApp(
  token: token,
  android: android,
  now: now ?? DateTime.utc(2026, 12, 12, 0, 45),
  overrides: overrides,
  reply: (RequestOptions o) {
    if (first(o) case final answer?) return answer;
    if (o.path == '/api/v1/me') return jsonReply(200, {'user': userJson()});
    final answer = _answerTo(o.path);
    return answer == null
        ? errorReply(404, 'not_found')
        : jsonReply(200, answer);
  },
);

/// Opens [route] in [app] and waits for it, with what it asks for answered.
Future<void> openCoach(WidgetTester t, TestApp app, String route) async {
  await app.pump(t);
  app.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
  expect(find.text('Try again'), findsNothing);
  expect(find.textContaining("Couldn't load"), findsNothing);
  expect(find.textContaining('test message for'), findsNothing);
}
