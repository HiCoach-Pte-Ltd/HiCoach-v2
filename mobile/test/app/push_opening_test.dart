import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/providers.dart' show serverHostProvider;
import 'package:hi_coach/app/push_opening.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/push/firebase_push_phone.dart'
    show noticeFromPayload;
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/auth/whatsapp_number_screen.dart';
import 'package:hi_coach/features/briefing/briefing_screen.dart';
import 'package:hi_coach/features/calendar/calendar_screen.dart';
import 'package:hi_coach/features/chat/chat_screen.dart';
import 'package:hi_coach/features/home/home_screen.dart';
import 'package:hi_coach/features/insights/students_away_screen.dart';
import 'package:hi_coach/features/lesson/lesson_screen.dart';
import 'package:hi_coach/features/links/group_class_screen.dart';
import 'package:hi_coach/features/notices/notices.dart';
import 'package:hi_coach/features/payments/wallet_screen.dart';
import 'package:hi_coach/features/schedule/schedule_screen.dart';
import 'package:hi_coach/features/settings/reviews_screen.dart';
import 'package:hi_coach/features/student_side/student_booking_screen.dart';
import 'package:hi_coach/features/student_side/student_calendar_screen.dart';
import 'package:hi_coach/features/student_side/student_card_screen.dart';
import 'package:hi_coach/features/student_side/student_chat_screen.dart';
import 'package:hi_coach/features/student_side/student_children_screen.dart';
import 'package:hi_coach/features/student_side/student_class_screen.dart';
import 'package:hi_coach/features/student_side/student_coach_packages_screen.dart';
import 'package:hi_coach/features/student_side/student_disagreement_screen.dart';
import 'package:hi_coach/features/student_side/student_holidays_screen.dart';
import 'package:hi_coach/features/student_side/student_home_screen.dart';
import 'package:hi_coach/features/student_side/student_lesson_screen.dart';
import 'package:hi_coach/features/student_side/student_lessons_screen.dart';
import 'package:hi_coach/features/student_side/student_link_screen.dart';
import 'package:hi_coach/features/student_side/student_package_link_screen.dart';
import 'package:hi_coach/features/student_side/student_packages_screen.dart';
import 'package:hi_coach/features/student_side/student_skipped_week_screen.dart';
import 'package:hi_coach/features/students/students_screen.dart';
import 'package:material_ui/material_ui.dart' show SnackBar, TextField;

import '../features/links/links_test.dart' show FakeSharing;
import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/parse_example.dart';

// Opening a push (slice 8, piece 4). In front, the app reads again what the
// push is about; a tap on a notice opens its address. Firebase is never
// reached: the phone is FakePushPhone, and a notice is the `data` the server
// sends (Push::Fcm). The signed-in login is 'u1' (userJson).

const _lesson = '00000000-0000-4000-8000-000000000001';
const _coachLesson = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';

/// The coach's chat with Lisa (the coach_conversation example), and the
/// coach's booking page address, which opens the chat on the student side.
const _chat = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';
const _coachSlug = 'daniel-reyes';

/// A link's code, and the time asked for that a notice about a request that
/// came to nothing brings to the booking screen.
const _code = 'K7QM4-XP2RD';
const _wanted = 'length=60&wanted=2026-12-16T19%3A00%3A00%2B08%3A00';

/// A chat message's push (slice 8, piece 5b), as Push::ChatWords addresses
/// it for each side.
PushNotice _chatNotice(String address) =>
    _notice(address, kind: 'chat_message', channel: 'messages');

PushNotice _notice(
  String address, {
  String kind = 'booking_requested',
  String channel = 'requests',
  String? login = 'u1',
  String? id,
}) => PushNotice(
  kind: kind,
  address: address,
  channel: channel,
  login: login,
  id: id,
);

final _bookingRequest = _notice('/schedule?show=requests');

/// The test site's own address, where its student pages are before cutover.
const _testSite = 'staging.example.run.app';

/// Every address the server writes in a notice, read from its own files, with
/// an example of each part that is filled in: a lesson's or class's id, a
/// coach's address or a link's code. The student website's pages come from
/// the urgent emails, whose page the push opens too.
Set<String> _serverAddresses() {
  const services = '../backend/app/services';
  final files = [
    for (final folder in ['push', 'reminders'])
      ...Directory('$services/$folder').listSync(recursive: true),
    File('$services/notice_list.rb'),
    for (final file in Directory('$services/emails').listSync())
      if (file.path.contains('/urgent')) file,
  ].whereType<File>();
  final words = RegExp(r'"((?:#\{[^}]*\}|[^"#\n])*)"');
  return {
    for (final file in files)
      for (final line in file.readAsLinesSync())
        if (!line.trimLeft().startsWith('#'))
          for (final match in words.allMatches(line))
            if (_filledIn(match[1]!) case final String address) address,
  };
}

String? _filledIn(String written) {
  final page = RegExp('^(account|home|/?g)/').hasMatch(written);
  if (!page && !RegExp(r'^(/|#\{ADDRESS\})[a-z?]').hasMatch(written)) {
    return null;
  }
  final address = written.replaceAllMapped(
    RegExp(r'#\{([^}]*)\}'),
    (part) => switch (part[1]!) {
      'ADDRESS' => '/briefing',
      'date.iso8601' => '2026-12-14',
      final ruby when ruby.contains('strftime') => '2026-12',
      final ruby when ruby.contains('wanted_query') => _wanted,
      final ruby when ruby.contains('slug') => _coachSlug,
      final ruby when ruby.contains('code') || ruby.contains("'/p/'") => _code,
      _ => _lesson,
    },
  );
  return page
      ? 'https://hicoach.app/${address.replaceFirst(RegExp('^/'), '')}'
      : address;
}

/// Where each of those addresses leads: the screen and its own address, or
/// the browser (null). One the server starts to send has to be added here.
final _screens = <String, (Type, String)?>{
  // The coach's.
  '/briefing': (BriefingScreen, Routes.briefing),
  '/briefing?date=2026-12-14': (
    BriefingScreen,
    '${Routes.briefing}?date=2026-12-14',
  ),
  '/classes/$_lesson': (GroupClassScreen, Routes.groupClass(_lesson)),
  '/holiday/students-away?period=2026-12': (
    StudentsAwayScreen,
    Routes.studentsAwayIn('2026-12'),
  ),
  '/home': (HomeScreen, Routes.home),
  '/lessons/$_lesson': (LessonScreen, Routes.lesson(_lesson)),
  '/messages/chat/$_lesson': (ChatScreen, Routes.chat(_lesson)),
  '/schedule': (ScheduleScreen, Routes.schedule),
  '/schedule?show=requests': (ScheduleScreen, Routes.scheduleRequests),
  '/settings/calendar': (CalendarScreen, Routes.settingsCalendar),
  '/settings/reviews': (ReviewsScreen, Routes.settingsReviews),
  '/settings/whatsapp-number': (WhatsappNumberScreen, Routes.settingsNumber),
  '/students': (StudentsScreen, Routes.students),
  '/wallet': (WalletScreen, Routes.wallet),
  // The student's or parent's.
  '/my/account/calendar': (StudentCalendarScreen, Routes.studentCalendar),
  '/my/account/children': (StudentChildrenScreen, Routes.studentChildren),
  '/my/account/holidays': (StudentHolidaysScreen, Routes.studentHolidays),
  '/my/account/whatsapp-number': (WhatsappNumberScreen, Routes.studentNumber),
  '/my/chat/$_coachSlug': (StudentChatScreen, Routes.studentChat(_coachSlug)),
  '/my/classes/$_lesson': (StudentClassScreen, Routes.studentClass(_lesson)),
  '/my/coaches/$_coachSlug/book': (
    StudentBookingScreen,
    Routes.studentBook(_coachSlug),
  ),
  '/my/coaches/$_coachSlug/book?$_wanted': (
    StudentBookingScreen,
    '${Routes.studentBook(_coachSlug)}?$_wanted',
  ),
  '/my/coaches/$_coachSlug/packages': (
    StudentCoachPackagesScreen,
    Routes.studentCoachPackages(_coachSlug),
  ),
  '/my/home': (StudentHomeScreen, Routes.studentHome),
  '/my/lessons': (StudentLessonsScreen, Routes.studentLessons),
  '/my/lessons/$_lesson': (StudentLessonScreen, Routes.studentLesson(_lesson)),
  '/my/lessons/$_lesson/disagreement': (
    StudentDisagreementScreen,
    Routes.studentDisagreement(_lesson),
  ),
  '/my/package-links/$_code': (
    StudentPackageLinkScreen,
    Routes.studentPackageLink(_code),
  ),
  '/my/packages': (StudentPackagesScreen, Routes.studentPackages),
  '/my/weeks/$_lesson': (
    StudentSkippedWeekScreen,
    Routes.studentSkippedWeek(_lesson),
  ),
  'https://hicoach.app/account/card': (StudentCardScreen, Routes.studentCard),
  'https://hicoach.app/account/card?return_to=/g/$_code': (
    StudentCardScreen,
    Routes.studentCard,
  ),
  'https://hicoach.app/account/pay/$_lesson': (
    StudentPaymentScreen,
    Routes.studentLessonPayment(_lesson),
  ),
  'https://hicoach.app/account/pay/class/$_lesson': (
    StudentPaymentScreen,
    Routes.studentClassPlacePayment(_lesson),
  ),
  // No month of a class is started any more: its page stays on the website.
  'https://hicoach.app/account/pay/month/$_lesson': null,
  'https://hicoach.app/g/$_code': (
    StudentClassScreen,
    Routes.studentClassLink(_code),
  ),
  'https://hicoach.app/home/lessons/$_lesson': (
    StudentLessonScreen,
    Routes.studentLesson(_lesson),
  ),
};

/// Those whose whole address comes from somewhere else in the server: a
/// lesson's or package's link, a coach's booking page and a class's week.
final _builtElsewhere = <String, (Type, String)>{
  'https://hicoach.app/l/$_code': (
    StudentLinkScreen,
    Routes.studentLink(_code),
  ),
  'https://hicoach.app/p/$_code': (
    StudentPackageLinkScreen,
    Routes.studentPackageLink(_code),
  ),
  'https://hicoach.app/$_coachSlug': (
    StudentBookingScreen,
    Routes.studentBook(_coachSlug),
  ),
  'https://hicoach.app/g/$_code?week=2026-12-30': (
    StudentClassScreen,
    Routes.studentClassLink(_code, week: '2026-12-30'),
  ),
};

/// [signInAs]: the login (its id and sides) a sign-in with a password answers
/// with.
ResponseBody _reply(
  RequestOptions o,
  List<String> sides,
  (String, List<String>) signInAs,
) => switch ((o.method, o.path)) {
  ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson(sides: sides)}),
  ('POST', '/api/v1/sessions') => jsonReply(201, {
    ...sessionJson(sides: signInAs.$2),
    'user': {...userJson(sides: signInAs.$2), 'id': signInAs.$1},
  }),
  ('POST', '/api/v1/student/profile') => jsonReply(200, {
    'user': userJson(sides: ['student']),
  }),
  ('DELETE', '/api/v1/session') => ResponseBody.fromString('', 204),
  ('POST', '/api/v1/devices') => jsonReply(200, {
    'device': {'platform': 'android'},
  }),
  ('DELETE', '/api/v1/devices') => ResponseBody.fromString('', 204),
  // No request waits, and Home and Schedule count what the list has.
  ('GET', '/api/v1/coach/home') => jsonReply(200, {
    ...readExample('coach_home')! as Map<String, dynamic>,
    'requests_waiting': 0,
  }),
  ('GET', '/api/v1/coach/requests') => jsonReply(200, {
    'requests': <Object?>[],
  }),
  ('GET', '/api/v1/coach/schedule') => jsonReply(200, {
    ...readExample('coach_schedule')! as Map<String, dynamic>,
    'requests_waiting': 0,
  }),
  ('GET', '/api/v1/coach/lessons/$_coachLesson') => jsonReply(
    200,
    readExample('coach_lesson'),
  ),
  ('GET', '/api/v1/coach/earnings_trend') => jsonReply(
    200,
    readExample('coach_earnings_trend'),
  ),
  ('GET', '/api/v1/coach/conversations/unread') => jsonReply(200, {
    'unread': 2,
  }),
  ('GET', '/api/v1/coach/conversations') => jsonReply(
    200,
    readExample('coach_conversations'),
  ),
  ('GET', '/api/v1/coach/conversations/$_chat') => jsonReply(
    200,
    readExample('coach_conversation'),
  ),
  ('POST', '/api/v1/coach/conversations/$_chat/read') => jsonReply(200, {
    'unread': 0,
  }),
  ('GET', '/api/v1/student/chats/unread') => jsonReply(200, {'unread': 1}),
  ('GET', '/api/v1/student/chats/$_coachSlug') => jsonReply(
    200,
    readExample('student_chat'),
  ),
  ('POST', '/api/v1/student/chats/$_coachSlug/read') => jsonReply(200, {
    'unread': 0,
  }),
  ('GET', '/api/v1/student/home') => jsonReply(
    200,
    readExample('student_home'),
  ),
  ('GET', '/api/v1/student/lessons/$_lesson') => jsonReply(
    200,
    readExample('student_lesson'),
  ),
  ('GET', '/api/v1/student/lessons/$_lesson/disagreement') => jsonReply(
    200,
    readExample('student_disagreement'),
  ),
  ('GET', '/api/v1/student/skipped_weeks/$_lesson') => jsonReply(
    200,
    readExample('student_skipped_week'),
  ),
  ('POST', '/api/v1/notifications/n1/read') => jsonReply(200, {'unread': 4}),
  _ => errorReply(404, 'not_found'),
};

/// The phone, with [token] saved (signed in) or not, for a login with
/// [sides], on the side it used [last]. Pages are opened on the test site
/// [_testSite] too.
TestApp _app(
  FakePushPhone phone, {
  String? token = 'saved',
  List<String> sides = const ['coach'],
  String signInAs = 'u1',
  List<String>? signInSides,
  Side? last,
  FakeSharing? sharing,
  bool android = false,
  List<Uri>? webView,
}) => TestApp(
  token: token,
  android: android,
  // The pop-up reads the coach's requests while the app is open.
  alarm: true,
  lastSide: InMemoryTokenStore()..write(last?.name ?? sides.firstOrNull ?? ''),
  reply: (o) => _reply(o, sides, (signInAs, signInSides ?? sides)),
  overrides: [
    pushPhoneProvider.overrideWithValue(phone),
    serverHostProvider.overrideWithValue(_testSite),
    if (sharing != null) sharingProvider.overrideWithValue(sharing),
    if (webView != null)
      webViewProvider.overrideWithValue((uri) async {
        webView.add(uri);
        return true;
      }),
  ],
);

/// Asked for the login of a student under 18, moved from the old app.
const _parentQuestion = {
  'title': "This becomes a parent's account",
  'lines': ['The old app says that Tom Lee is under 18.'],
  'email': "The parent's own, not the child's.",
  'new_password': '8 characters or more.',
  'tick': "I'm Tom Lee's parent, and I'm 18 or over",
  'help': {
    'line': 'Is something here not right? HiCoach can help.',
    'label': 'Message HiCoach',
    'url': 'https://wa.me/6500000000',
  },
};

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

String _at(TestApp app) =>
    app.container.read(routerProvider).state.uri.toString();

Side? _side(TestApp app) =>
    switch (app.container.read(sessionControllerProvider)) {
      SignedIn(:final side) => side,
      _ => null,
    };

Future<void> _signIn(WidgetTester t, TestApp app) async {
  unawaited(
    app.container
        .read(sessionControllerProvider.notifier)
        .signInWithEmail('mei@example.com', 'a password'),
  );
  await t.pumpAndSettle();
}

Future<void> _signOut(WidgetTester t, TestApp app) async {
  unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
  await t.pumpAndSettle();
}

int _asked(TestApp app, String path) => app.requestsTo('GET', path).length;

void main() {
  group('a push while the app is in front', () {
    testPhone('a booking request reads the requests and the pop-up again at '
        'once, and the app shows nothing of its own', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      final requests = _asked(app, '/api/v1/coach/requests');
      final home = _asked(app, '/api/v1/coach/home');

      phone.arrive(_bookingRequest);
      await t.pumpAndSettle();
      expect(_asked(app, '/api/v1/coach/requests'), requests + 1);
      expect(_asked(app, '/api/v1/coach/home'), home + 1);
      expect(_at(app), Routes.home);
      expect(find.byType(SnackBar), findsNothing);
    });

    testPhone('the rain notice reads the rain card and Home again', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      final requests = _asked(app, '/api/v1/coach/requests');
      final home = _asked(app, '/api/v1/coach/home');

      phone.arrive(
        _notice(
          '/lessons/$_coachLesson',
          kind: 'rain_before_lesson',
          channel: 'other',
        ),
      );
      await t.pumpAndSettle();
      expect(_asked(app, '/api/v1/coach/requests'), requests + 1);
      expect(_asked(app, '/api/v1/coach/home'), home + 1);
      expect(_at(app), Routes.home);
    });

    testPhone('a chat message reads the unread number again', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      final unread = _asked(app, '/api/v1/coach/conversations/unread');

      phone.arrive(
        _notice('/messages', kind: 'chat_message', channel: 'messages'),
      );
      await t.pumpAndSettle();
      expect(_asked(app, '/api/v1/coach/conversations/unread'), unread + 1);
    });

    // The open chat heard of the message itself (ChatLive), before the push.
    testPhone('a chat message for the chat open on screen reads the unread '
        'number again and does nothing else', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      unawaited(app.container.read(routerProvider).push(Routes.chat(_chat)));
      await t.pumpAndSettle();
      expect(find.text('Lisa Moh'), findsWidgets);
      final before = app.adapter.requests.length;

      phone.arrive(_chatNotice(Routes.chat(_chat)));
      await t.pumpAndSettle();
      expect(_at(app), Routes.chat(_chat));
      expect(find.byType(SnackBar), findsNothing);
      expect(
        [for (final r in app.adapter.requests.skip(before)) r.path],
        ['/api/v1/coach/conversations/unread'],
      );
    });

    testPhone('on the student side too, the open chat stays as it is', (
      t,
    ) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['student']);
      await app.pump(t);
      unawaited(
        app.container.read(routerProvider).push(Routes.studentChat(_coachSlug)),
      );
      await t.pumpAndSettle();
      final before = app.adapter.requests.length;

      phone.arrive(_chatNotice(Routes.studentChat(_coachSlug)));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentChat(_coachSlug));
      expect(find.byType(SnackBar), findsNothing);
      expect(
        [for (final r in app.adapter.requests.skip(before)) r.path],
        ['/api/v1/student/chats/unread'],
      );
    });

    testPhone("anything else reads the side's Home again", (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['student']);
      await app.pump(t);
      expect(_at(app), Routes.studentHome);
      final home = _asked(app, '/api/v1/student/home');

      phone.arrive(
        _notice(
          '/my/lessons/$_lesson',
          kind: 'reschedule_proposed',
          channel: 'requests',
        ),
      );
      await t.pumpAndSettle();
      expect(_asked(app, '/api/v1/student/home'), home + 1);
      expect(_at(app), Routes.studentHome);
    });

    testPhone('after signing out and in again, each push reads once', (
      t,
    ) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      await _signOut(t, app);
      await _signIn(t, app);
      // The unread number is asked for on each push it reads (a request
      // that two listeners would send twice).
      final unread = _asked(app, '/api/v1/coach/conversations/unread');

      phone.arrive(
        _notice('/messages', kind: 'chat_message', channel: 'messages'),
      );
      await t.pumpAndSettle();
      expect(_asked(app, '/api/v1/coach/conversations/unread'), unread + 1);
    });

    testPhone("another login's push reads nothing", (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      final before = app.adapter.requests.length;

      phone.arrive(_notice('/schedule?show=requests', login: 'u2'));
      await t.pumpAndSettle();
      expect(app.adapter.requests.length, before);
    });
  });

  group('a tap on a notice while the app was in the background', () {
    testPhone('opens its app screen', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);

      phone.tap(_bookingRequest);
      await t.pumpAndSettle();
      expect(_at(app), Routes.scheduleRequests);

      phone.tap(_notice('/lessons/$_coachLesson', channel: 'other'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
    });

    testPhone('asks first over something typed', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.lessonLinkFrom(0));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, '85');
      await t.pump();

      phone.tap(_bookingRequest);
      await t.pumpAndSettle();
      await t.tap(find.text('Keep writing'));
      await t.pumpAndSettle();
      expect(find.text('85'), findsOneWidget);

      phone.tap(_bookingRequest);
      await t.pumpAndSettle();
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.scheduleRequests);
    });

    testPhone('is marked read, and the bell takes the new number', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      const read = '/api/v1/notifications/n1/read';

      // Another login's stays theirs to read.
      phone.tap(_notice('/lessons/$_coachLesson', login: 'u2', id: 'n1'));
      await t.pumpAndSettle();
      expect(app.requestsTo('POST', read), isEmpty);

      phone.tap(_notice('/lessons/$_coachLesson', id: 'n1'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
      expect(app.requestsTo('POST', read), hasLength(1));
      expect(app.container.read(unreadNoticesProvider), 4);
    });

    testPhone('that the server does not mark read still opens', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);

      phone.tap(_notice('/lessons/$_coachLesson', id: 'gone'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
      expect(t.takeException(), isNull);
    });

    testPhone('a chat message opens that chat, on its side', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['coach', 'student']);
      await app.pump(t);

      phone.tap(_chatNotice(Routes.chat(_chat)));
      await t.pumpAndSettle();
      expect(_at(app), Routes.chat(_chat));
      expect(app.live.listening, {_chat});

      // The same chat again, already open: it stays.
      phone.tap(_chatNotice(Routes.chat(_chat)));
      await t.pumpAndSettle();
      expect(_at(app), Routes.chat(_chat));

      // The person's side of a chat opens by the coach's address.
      phone.tap(_chatNotice(Routes.studentChat(_coachSlug)));
      await t.pumpAndSettle();
      expect(_side(app), Side.student);
      expect(_at(app), Routes.studentChat(_coachSlug));
    });

    testPhone("a coach's screen while on the student side switches sides "
        'first', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(
        phone,
        sides: const ['coach', 'student'],
        last: Side.student,
      );
      await app.pump(t);
      expect(_at(app), Routes.studentHome);

      phone.tap(_bookingRequest);
      await t.pumpAndSettle();
      expect(_side(app), Side.coach);
      expect(_at(app), Routes.scheduleRequests);

      // And back, for the student's screen.
      phone.tap(_notice('/my/lessons/$_lesson'));
      await t.pumpAndSettle();
      expect(_side(app), Side.student);
      expect(_at(app), Routes.studentLesson(_lesson));
    });

    testPhone('a screen of a side the login does not have opens Home', (
      t,
    ) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['student']);
      await app.pump(t);
      unawaited(
        app.container.read(routerProvider).push(Routes.studentMessages),
      );
      await t.pumpAndSettle();

      phone.tap(_bookingRequest);
      await t.pumpAndSettle();
      expect(_side(app), Side.student);
      expect(_at(app), Routes.studentHome);
      expect(await app.lastSide.read(), 'student', reason: 'kept as it was');
    });

    testPhone('a hicoach.app page the app shows opens its screen, on the '
        'student side', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['coach', 'student']);
      await app.pump(t);
      expect(_at(app), Routes.home);

      phone.tap(_notice('https://hicoach.app/home/lessons/$_lesson'));
      await t.pumpAndSettle();
      expect(_side(app), Side.student);
      expect(_at(app), Routes.studentLesson(_lesson));
    });

    testPhone('the package pushes open "Your packages" and the package link '
        "screen, and an older server's web address opens the same", (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['student']);
      await app.pump(t);

      // A renewal declined or waiting for the bank (the link's screen shows
      // the server's line and its hicoach.app button).
      phone.tap(
        _notice(
          '/my/package-links/K7QM4-XP2RD',
          kind: 'package_renewal_declined',
        ),
      );
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentPackageLink('K7QM4-XP2RD'));

      // A package renewed, or renewing soon.
      phone.tap(_notice('/my/packages', kind: 'package_renewed'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentPackages);

      phone.tap(
        _notice(
          'https://hicoach.app/p/K7QM4-XP2RD',
          kind: 'package_renewal_needs_approval',
        ),
      );
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentPackageLink('K7QM4-XP2RD'));
    });

    testPhone("the card and a payment's approval open the app's own screens, "
        "from hicoach.app's address or the test site's", (t) async {
      final sharing = FakeSharing();
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['student'], sharing: sharing);
      await app.pump(t);

      for (final (address, screen) in [
        ('https://hicoach.app/account/card', Routes.studentCard),
        (
          'https://hicoach.app/account/pay/$_lesson',
          Routes.studentLessonPayment(_lesson),
        ),
        (
          'https://hicoach.app/account/pay/class/$_lesson',
          Routes.studentClassPlacePayment(_lesson),
        ),
        // The test site's own address, before cutover.
        ('https://$_testSite/account/card', Routes.studentCard),
        (
          'https://$_testSite/home/lessons/$_lesson',
          Routes.studentLesson(_lesson),
        ),
      ]) {
        phone.tap(_notice(address));
        await t.pumpAndSettle();
        expect(_at(app), screen, reason: address);
      }
      expect(sharing.opened, isEmpty);

      // A place in a class given up: the class is under the card, for Back.
      phone.tap(
        _notice('https://hicoach.app/account/card?return_to=/g/K7QM4-XP2RD'),
      );
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentCard);
      app.container.read(routerProvider).pop();
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentClassLink('K7QM4-XP2RD'));
    });

    testPhone('a page the app does not show opens in the browser, and the '
        'app stays where it was', (t) async {
      final sharing = FakeSharing();
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const ['student'], sharing: sharing);
      await app.pump(t);

      phone.tap(_notice('https://hicoach.app/terms'));
      // The test site's own address, before cutover.
      phone.tap(_notice('https://$_testSite/terms'));
      await t.pumpAndSettle();
      expect(sharing.opened, [
        Uri.parse('https://hicoach.app/terms'),
        Uri.parse('https://$_testSite/terms'),
      ]);
      expect(_at(app), Routes.studentHome);
    });

    testPhone('on Android that page opens in a web view inside the app', (
      t,
    ) async {
      final sharing = FakeSharing();
      final shown = <Uri>[];
      final phone = FakePushPhone(asked: true);
      final app = _app(
        phone,
        sides: const ['student'],
        sharing: sharing,
        android: true,
        webView: shown,
      );
      await app.pump(t);

      phone.tap(_notice('https://hicoach.app/terms'));
      await t.pumpAndSettle();
      expect(shown, [Uri.parse('https://hicoach.app/terms')]);
      expect(sharing.opened, isEmpty);
    });

    testPhone("another login's notice opens Home and nothing else", (t) async {
      final sharing = FakeSharing();
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sharing: sharing);
      await app.pump(t);
      unawaited(app.container.read(routerProvider).push(Routes.messages));
      await t.pumpAndSettle();

      phone.tap(_notice('/lessons/$_coachLesson', login: 'u2'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
      phone.tap(_notice('https://hicoach.app/account/card', login: 'u2'));
      await t.pumpAndSettle();
      expect(sharing.opened, isEmpty);
    });

    testPhone('signed out, the notice waits for the sign-in', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      await _signOut(t, app);

      phone.tap(_bookingRequest);
      await t.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);

      await _signIn(t, app);
      expect(_at(app), Routes.scheduleRequests);
    });

    testPhone("signed out after one login, another's sign-in opens only "
        'Home', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, signInAs: 'u2');
      await app.pump(t);
      await _signOut(t, app);

      // u1's notice, tapped after u1 signed out; then u2 signs in.
      phone.tap(_notice('/lessons/$_coachLesson', channel: 'other'));
      await t.pumpAndSettle();
      await _signIn(t, app);
      expect(_at(app), Routes.home);
    });

    testPhone('a notice that names no login opens only Home after waiting '
        'for a sign-in', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      await _signOut(t, app);

      phone.tap(_notice('/lessons/$_coachLesson', login: null));
      await t.pumpAndSettle();
      await _signIn(t, app);
      expect(_at(app), Routes.home);

      // Signed in, it opens: it came while this login was signed in.
      phone.tap(_notice('/lessons/$_coachLesson', login: null));
      await t.pumpAndSettle();
      expect(_at(app), Routes.lesson(_coachLesson));
    });

    testPhone('a sign-in that has no side yet drops the notice', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone, sides: const [], signInSides: const ['student']);
      await app.pump(t);
      expect(_at(app), Routes.welcome);

      phone.tap(_notice('/my/lessons/$_lesson'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.welcome);

      await t.tap(find.text("I'm a student or parent"));
      await t.pumpAndSettle();
      expect(_at(app), Routes.studentHome);

      // Not kept for a later sign-in either.
      await _signOut(t, app);
      await _signIn(t, app);
      expect(_at(app), Routes.studentHome);
    });

    for (final (what, unfinished) in [
      ('without a WhatsApp number', userJson(whatsappNumber: null)),
      ('without a name', userJson(nameNeeded: true)),
      (
        'that a parent has to take over',
        userJson(sides: ['student'], parentQuestion: _parentQuestion),
      ),
    ]) {
      for (final closed in [false, true]) {
        testPhone('a login moved from the old app $what drops it, '
            '${closed ? 'from closed' : 'the app open'}, and the bell still '
            'counts it', (t) async {
          final notice = _notice('/lessons/$_coachLesson', id: 'n1');
          final phone = FakePushPhone(
            asked: true,
            openedBy: closed ? notice : null,
          );
          final app = _app(phone);
          final reply = app.adapter.reply;
          app.adapter.reply = (o) => o.path == '/api/v1/me'
              ? jsonReply(200, {'user': unfinished})
              : reply(o);
          await app.pump(t);
          final gate = _at(app);
          expect(gate, isNot(Routes.home));
          if (!closed) phone.tap(notice);
          await t.pumpAndSettle();
          expect(phone.openingReads, 1);
          expect(_at(app), gate);
          expect(
            app.requestsTo('POST', '/api/v1/notifications/n1/read'),
            isEmpty,
          );
        });
      }
    }

    testPhone('another site, a name before the host, or plain http opens '
        'Home and nothing else', (t) async {
      final sharing = FakeSharing();
      final shown = <Uri>[];
      final phone = FakePushPhone(asked: true);
      final app = _app(
        phone,
        sides: const ['student'],
        sharing: sharing,
        android: true,
        webView: shown,
      );
      await app.pump(t);

      for (final address in [
        'https://evil.example/x',
        'https://hicoach.app@evil.example/',
        'http://hicoach.app/account/card',
        'https://hicoach.app:8443/account/card',
        '//evil.example/x',
        'my/lessons/$_lesson',
        'javascript:alert(1)',
      ]) {
        unawaited(
          app.container.read(routerProvider).push(Routes.studentMessages),
        );
        await t.pumpAndSettle();
        phone.tap(_notice(address));
        await t.pumpAndSettle();
        expect(_at(app), Routes.studentHome, reason: address);
      }
      expect(shown, isEmpty);
      expect(sharing.opened, isEmpty);
    });

    testPhone('another host with the path of a screen opens Home, not that '
        'screen', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      unawaited(app.container.read(routerProvider).push(Routes.messages));
      await t.pumpAndSettle();

      phone.tap(_notice('//evil.example/lessons/$_coachLesson'));
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
    });

    testPhone('an app address with no screen opens Home, not an error', (
      t,
    ) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      unawaited(app.container.read(routerProvider).push(Routes.messages));
      await t.pumpAndSettle();

      phone.tap(_notice('/somewhere/new'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(_at(app), Routes.home);
    });
  });

  group('every address the server puts in a notice', () {
    test('is one the app knows', () {
      expect(
        _serverAddresses(),
        unorderedEquals(_screens.keys),
        reason:
            'The server changed an address: put it in _screens above, '
            'with the screen it opens.',
      );
    });

    for (final MapEntry(key: address, value: opens) in {
      ..._screens,
      ..._builtElsewhere,
    }.entries) {
      testPhone('$address opens its own screen, on its side', (t) async {
        final sharing = FakeSharing();
        final phone = FakePushPhone(asked: true);
        final side = address.startsWith('/my/') || address.startsWith('https')
            ? Side.student
            : Side.coach;
        // The login uses the other side now.
        final app = _app(
          phone,
          sides: const ['coach', 'student'],
          last: side == Side.coach ? Side.student : Side.coach,
          sharing: sharing,
        );
        await app.pump(t);
        final from = _at(app);

        phone.tap(_notice(address, channel: 'other'));
        await t.pumpAndSettle();
        if (opens == null) {
          expect(sharing.opened, [Uri.parse(address)]);
          expect(_at(app), from);
          return;
        }
        final (screen, at) = opens;
        expect(_side(app), side);
        expect(_at(app), at);
        expect(find.byType(screen), findsOneWidget);
        expect(sharing.opened, isEmpty);
        // The class whose place is given up is under the card, for Back.
        if (address.contains('return_to')) {
          app.container.read(routerProvider).pop();
          await t.pumpAndSettle();
          expect(_at(app), Routes.studentClassLink(_code));
        }
      });
    }
  });

  group("the coach's alarm, data-only on Android (slice 8, piece 8)", () {
    /// A booking request as Push::Fcm sends it to an Android phone.
    const data = <String, dynamic>{
      'kind': 'booking_requested',
      'address': '/schedule?show=requests',
      'alarm': 'true',
      'channel': 'requests',
      'user': 'u1',
      'title': 'Booking request',
      'body': 'Marcus Tan asked for a lesson on Sat 19 Dec, 9:00 am.',
    };

    /// The app's own notice for it, as a tap hands it back.
    PushNotice tapped() => noticeFromPayload(
      jsonEncode(localNoticeFor(data, shownByPhone: false)!.data),
    )!;

    testPhone('in front it shows nothing and reads the requests and the '
        'pop-up again', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      final requests = _asked(app, '/api/v1/coach/requests');

      phone.arrive(PushNotice.fromData(data)!);
      await t.pumpAndSettle();
      expect(_asked(app, '/api/v1/coach/requests'), requests + 1);
      expect(_at(app), Routes.home);
      expect(find.text('Booking request'), findsNothing);
    });

    testPhone('a tap on its notice opens the requests', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);

      phone.tap(tapped());
      await t.pumpAndSettle();
      expect(_at(app), Routes.scheduleRequests);
    });

    testPhone("a tapped notice for another login opens Home only", (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();

      phone.tap(
        noticeFromPayload(
          jsonEncode(
            localNoticeFor({...data, 'user': 'u2'}, shownByPhone: false)!.data,
          ),
        )!,
      );
      await t.pumpAndSettle();
      expect(_at(app), Routes.home);
    });

    testPhone('opening the app from closed (a tap, or full-screen over the '
        'lock screen) opens the requests once', (t) async {
      final phone = FakePushPhone(asked: true, openedBy: tapped());
      final app = _app(phone);
      await app.pump(t);
      expect(_at(app), Routes.scheduleRequests);
      expect(phone.openingReads, 1);
    });
  });

  group('the notice that started the app from closed', () {
    testPhone('opens its screen once', (t) async {
      final phone = FakePushPhone(asked: true, openedBy: _bookingRequest);
      final app = _app(phone);
      await app.pump(t);
      expect(_at(app), Routes.scheduleRequests);

      await _signOut(t, app);
      await _signIn(t, app);
      expect(_at(app), Routes.home);
      expect(phone.openingReads, 1);
    });

    testPhone('signed out: sign-in first, then its screen', (t) async {
      final phone = FakePushPhone(
        asked: true,
        openedBy: _notice('/lessons/$_coachLesson', channel: 'other'),
      );
      final app = _app(phone, token: null);
      await app.pump(t);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(phone.starts, 0, reason: 'a signed-out phone leaves Firebase');

      await _signIn(t, app);
      expect(_at(app), Routes.lesson(_coachLesson));
    });

    testPhone('signed out, and it names no login: only Home, as it may be '
        "someone else's", (t) async {
      final phone = FakePushPhone(
        asked: true,
        openedBy: _notice('/lessons/$_coachLesson', login: null),
      );
      final app = _app(phone, token: null);
      await app.pump(t);
      await _signIn(t, app);
      expect(phone.openingReads, 1);
      expect(_at(app), Routes.home);
    });
  });

  group("Android's notice channels", () {
    testPhone('are made once, with their names', (t) async {
      final phone = FakePushPhone(asked: true);
      final app = _app(phone);
      await app.pump(t);
      await _signOut(t, app);
      await _signIn(t, app);

      expect(phone.channelsMade, hasLength(1));
      expect(
        [for (final c in phone.channelsMade.single) (c.id, c.name)],
        [
          ('requests', 'Requests and alarms'),
          ('reminders', 'Reminders'),
          ('messages', 'Messages'),
          ('other', 'Other'),
        ],
      );
    });

    testPhone('are not made on an iPhone', (t) async {
      final phone = FakePushPhone(asked: true, platform: 'ios');
      final app = _app(phone);
      await app.pump(t);
      expect(phone.starts, 1);
      expect(phone.channelsMade, isEmpty);
    });
  });

  group('what a push carries', () {
    test('is read from the data the server sends', () {
      final notice = PushNotice.fromData({
        'kind': 'booking_requested',
        'address': '/schedule?show=requests',
        'alarm': 'true',
        'channel': 'requests',
        'user': 'u1',
        'notice': 'n1',
      })!;
      expect(
        (
          notice.kind,
          notice.address,
          notice.alarm,
          notice.channel,
          notice.login,
          notice.id,
        ),
        (
          'booking_requested',
          '/schedule?show=requests',
          true,
          'requests',
          'u1',
          'n1',
        ),
      );
      // From a server before the channel and the login.
      final older = PushNotice.fromData({
        'kind': 'rain_before_lesson',
        'address': '/lessons/1',
        'alarm': 'false',
      })!;
      expect((older.alarm, older.channel, older.login), (false, 'other', null));
      expect(PushNotice.fromData({'kind': 'booking_requested'}), isNull);
    });

    test('says what is read again in front', () {
      expect(familyOf(_bookingRequest), PushFamily.requests);
      expect(
        familyOf(_notice('/lessons/1', kind: 'rain_before_lesson')),
        PushFamily.rain,
      );
      expect(
        familyOf(_notice('/messages', kind: 'chat', channel: 'messages')),
        PushFamily.chat,
      );
      expect(
        familyOf(
          _notice('/lessons/1', kind: 'lesson_hold_failed', channel: 'other'),
        ),
        PushFamily.lessons,
      );
      expect(
        familyOf(_notice('/my/lessons/1', kind: 'reschedule_proposed')),
        PushFamily.lessons,
      );
      expect(
        familyOf(_notice('https://hicoach.app/account/card')),
        PushFamily.lessons,
      );
      // Only `/my/` screens and pages are the student's.
      expect(familyOf(_notice('schedule?show=requests')), PushFamily.requests);
    });
  });
}
