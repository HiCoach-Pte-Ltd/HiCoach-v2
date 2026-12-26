import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/app_line.dart';
import 'package:hi_coach/app/providers.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/offline/last_loaded.dart';
import 'package:hi_coach/core/push/push_phone.dart';
import 'package:hi_coach/core/sharing/sharing.dart';
import 'package:hi_coach/features/home/earnings_trend.dart';
import 'package:hi_coach/features/insights/earnings_models.dart';
import 'package:hi_coach/features/insights/travel_models.dart';
import 'package:hi_coach/features/notices/notices.dart';
import 'package:hi_coach/features/setup/setup_controller.dart';
import 'package:hi_coach/features/student_holiday/student_holiday_controller.dart';
import 'package:hi_coach/features/student_side/student_providers.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../support/coach_screens.dart';
import '../support/fake_api.dart';
import '../support/fake_push.dart';
import '../support/parse_example.dart' show readExample;
import '../support/student_screens.dart';

// One phone, two people: Mei signs out and Ben signs in. Nothing of Mei may
// show: what the phone keeps, what the app holds while it runs, the notices
// on the phone, and hicoach.app's pages inside the Android app.

/// What the phone keeps that goes with the person.
Map<String, TokenStore Function(TestApp)> get _goes => {
  'hicoach_last_login': (a) => a.lastLogin,
  'hicoach_last_home': (a) => a.lastHome,
  'hicoach_last_schedule': (a) => a.lastSchedule,
  'hicoach_last_student_home': (a) => a.lastStudentHome,
  'hicoach_class_words': (a) => a.classWords,
  'hicoach_changed_hours': (a) => a.changedHours,
  'hicoach_picking': (a) => a.picking,
  'hicoach_waiting_link': (a) => a.waitingLink,
  'hicoach_last_area': (a) => a.lastArea,
};

/// What stays, and why nobody reads anything of the last person in it.
const _stays = {
  // "coach" or "student": the next login's side when it has both
  // (docs/requirements.md, "Switching sides").
  'hicoach_last_side',
  // Facts of the phone, not of a login.
  'hicoach_install_referrer_read',
  'hicoach_full_screen_asked',
  'hicoach_phone_id',
  // Whether the HiCoach calendar is on, or still to be removed: signing out
  // turns it off (phone_calendar_sync_test.dart).
  'hicoach_apple_calendar',
  // Ids of the phone's own calendars, under the login's own name.
  r'hicoach_apple_calendar_ticks_$login',
};

/// What the app holds while it runs, by login: emptied by the next sign-in.
const _followsLogin = {
  'requestsWaitingProvider',
  'requestsSnoozeProvider',
  'requestsAlarmClosedProvider',
  'unreadMessagesProvider',
  'appLineProvider',
  'studentHolidayProvider',
  'earningsTrendPeriodProvider',
  'skippedStepsProvider',
  'rainNoticesProvider',
  'favouriteHeartsProvider',
  'sentReportsProvider',
  'afterBookingProvider',
  'unreadNoticesProvider',
  'newsProvider',
  'travelLooksProvider',
  'topStudentsPieProvider',
  'screensOldSinceProvider',
  'homeOfflineSinceProvider',
  'studentHomeOfflineSinceProvider',
  'scheduleOfflineSinceProvider',
};

/// Nobody's: the session itself, the oldest app allowed, the lock screen.
const _nobodys = {
  'sessionControllerProvider',
  'updateRequiredProvider',
  'overLockScreenProvider',
  'clockDriftProvider',
};

/// The names in the examples Mei's pages are answered with.
final _names = RegExp('Lisa|Chloe|Marcus|Daniel|Mei|Priya');

String _lib() => [
  for (final f in Directory('lib').listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart')) f.readAsStringSync(),
].join('\n');

Future<void> _signOut(WidgetTester t, TestApp app) async {
  unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
  await t.pumpAndSettle();
}

Future<void> _signIn(WidgetTester t, TestApp app) async {
  unawaited(
    app.container
        .read(sessionControllerProvider.notifier)
        .signInWithEmail('ben@example.sg', 'a password'),
  );
  await t.pumpAndSettle();
}

/// Every word on the screen, typed ones too.
Iterable<String> _words(WidgetTester t) => [
  for (final text in t.widgetList<RichText>(find.byType(RichText)))
    text.text.toPlainText(),
  for (final box in t.widgetList<EditableText>(find.byType(EditableText)))
    box.controller.text,
];

void testPhone(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await body(t);
    });

void main() {
  /// Mei's app; whoever signs in next is Ben ([next]), and every page of
  /// theirs gets no answer, so that whatever shows then was here before.
  TestApp phone({
    required bool student,
    FakePushPhone? push,
    List<String>? webView,
    String next = 'u2',
    ResponseBody Function(RequestOptions)? travel,
  }) {
    var ben = false;
    final sides = [student ? 'student' : 'coach'];
    return (student ? studentAppWith : coachAppWith)(
      (RequestOptions o) {
        if (o.method == 'DELETE') return jsonReply(200, <String, Object?>{});
        if (o.path == '/api/v1/sessions') {
          ben = true;
          return jsonReply(201, {
            'token': 'bens',
            'user': {...userJson(sides: sides), 'id': next, 'name': 'Ben Ong'},
          });
        }
        if (ben) return offline(o);
        // Signed out: the server answers nobody.
        if (o.headers['Authorization'] == null) {
          return errorReply(401, 'unauthorized');
        }
        if (o.path == '/api/v1/coach/travel') return travel?.call(o);
        return null;
      },
      android: true,
      overrides: [
        if (push != null) pushPhoneProvider.overrideWithValue(push),
        forgetWebViewProvider.overrideWithValue(
          () async => webView?.add('forgotten'),
        ),
      ],
    );
  }

  test('every place the phone keeps something is listed here', () {
    final kept = RegExp(r"SecureTokenStore\(\s*'([^']+)'")
        .allMatches(_lib())
        .map((m) => m[1]);
    expect(kept.toSet(), {..._goes.keys, ..._stays});
  });

  test('everything the app holds while it runs is listed here', () {
    final held = RegExp(r'final (\w+)\s*=\s*NotifierProvider<')
        .allMatches(_lib())
        .map((m) => m[1]);
    expect(held.toSet(), {..._followsLogin, ..._nobodys});
  });

  for (final (how, leave)
      in <(String, Future<void> Function(SessionController))>[
        ('signing out', (s) => s.signOut()),
        (
          'a sign-in ended by the server',
          (s) => s.closed('You are signed out.'),
        ),
        ('a sign-in that ran out', (s) => s.expire('tok', ranOut: true)),
      ]) {
    testPhone('$how deletes what the phone keeps', (t) async {
      final app = phone(student: false);
      await app.pump(t);
      for (final store in _goes.values) {
        await store(app).write('of Mei');
      }
      unawaited(leave(app.container.read(sessionControllerProvider.notifier)));
      await t.pumpAndSettle();
      for (final MapEntry(key: name, value: store) in _goes.entries) {
        expect(await store(app).read(), isNull, reason: name);
      }
    });
  }

  testPhone('what was picked, begun or closed while the app ran is gone for '
      'the next person', (t) async {
    final app = phone(
      student: false,
      travel: (_) => jsonReply(200, readExample('coach_travel')),
    );
    await app.pump(t);
    final c = app.container;
    await t.runAsync(() => c.read(travelLooksProvider.notifier).ask('2026-12'));
    expect(c.read(travelLooksProvider).answers, isNotEmpty);
    c.read(earningsTrendPeriodProvider.notifier).pick('2025');
    c.read(skippedStepsProvider.notifier).add('sport');
    c.read(topStudentsPieProvider.notifier).show(true);
    c
        .read(studentHolidayProvider.notifier)
        .start(learnerId: 'l1', learnerName: 'Chloe');
    c.read(newsProvider.notifier).came('seen by Mei');
    c.read(requestsWaitingProvider.notifier).set(4);
    c.read(unreadMessagesProvider.notifier).set(3);
    c.read(unreadNoticesProvider.notifier).set(2);
    c.read(requestsSnoozeProvider.notifier).set(DateTime.utc(2027));
    c.read(requestsAlarmClosedProvider.notifier).close(['r1']);
    final olds = [
      screensOldSinceProvider,
      homeOfflineSinceProvider,
      studentHomeOfflineSinceProvider,
      scheduleOfflineSinceProvider,
    ];
    for (final old in olds) {
      c.read(old.notifier).set(DateTime.utc(2026, 12, 11));
    }
    final line = c.read(appLineProvider.notifier)
      ..fromStaff('Chat is off today.')
      ..close()
      ..refused("This page isn't for you, Mei.");
    expect(c.read(appLineProvider), "This page isn't for you, Mei.");

    await _signOut(t, app);
    expect(c.read(appLineProvider), 'Chat is off today.');
    await _signIn(t, app);
    expect(c.read(earningsTrendPeriodProvider), isNull);
    expect(c.read(skippedStepsProvider), isEmpty);
    expect(c.read(travelLooksProvider).answers, isEmpty);
    expect(c.read(topStudentsPieProvider), isFalse);
    expect(c.read(studentHolidayProvider), isNull);
    expect(c.read(newsProvider), (screens: null, latest: null));
    expect(c.read(requestsWaitingProvider), 0);
    expect(c.read(unreadMessagesProvider), 0);
    expect(c.read(unreadNoticesProvider), 0);
    expect(c.read(requestsSnoozeProvider), isNull);
    expect(c.read(requestsAlarmClosedProvider), isNull);
    for (final old in olds) {
      expect(c.read(old), isNull, reason: "Mei's page, not Ben's");
    }
    expect(line, c.read(appLineProvider.notifier));
  });

  testPhone('hearts tapped and reports sent are gone for the next person', (
    t,
  ) async {
    final app = TestApp(
      token: 'tok',
      reply: (o) => switch ((o.method, o.path)) {
        ('POST', '/api/v1/sessions') => jsonReply(201, {
          'token': 'bens',
          'user': {
            ...userJson(sides: ['student']),
            'id': 'u2',
          },
        }),
        ('DELETE', _) => jsonReply(200, <String, Object?>{}),
        ('PUT', _) => jsonReply(200, {
          'favourite': true,
          'heart_label': 'Remove Ada',
        }),
        ('POST', '/report') => jsonReply(200, {
          'line': 'Thanks.',
          'reported_line': 'You reported this coach.',
        }),
        (_, '/api/v1/me') => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    final c = app.container;
    unawaited(
      c.read(favouriteHeartsProvider.notifier).set('ada-low', on: true),
    );
    unawaited(c.read(sentReportsProvider.notifier).send('/report', 'Rude.'));
    await t.pumpAndSettle();
    expect(c.read(favouriteHeartsProvider), hasLength(1));
    expect(c.read(sentReportsProvider), hasLength(1));

    await _signOut(t, app);
    await _signIn(t, app);
    expect(c.read(favouriteHeartsProvider), isEmpty);
    expect(c.read(sentReportsProvider), isEmpty);
  });

  for (final (side, student, pages) in [
    ('coach', false, coachScreens),
    ('student', true, studentScreens),
  ]) {
    testPhone('no $side page shows a name from the last person, with no '
        'signal either', (t) async {
      final app = phone(student: student);
      await app.pump(t);
      final router = app.container.read(routerProvider);
      var seen = 0;
      for (final (_, page) in pages) {
        router.go(page);
        await t.pumpAndSettle();
        if (_words(t).any(_names.hasMatch)) seen++;
        // A search, a name, a half-written message.
        final boxes = find.byType(TextField);
        if (boxes.evaluate().isNotEmpty) {
          await t.enterText(boxes.last, 'Chloe');
          await t.pumpAndSettle();
        }
      }
      expect(seen, greaterThan(pages.length ~/ 3), reason: 'Mei had names');

      await _signOut(t, app);
      expect(_words(t).where(_names.hasMatch), isEmpty, reason: 'sign-in');
      await _signIn(t, app);
      for (final (name, page) in pages) {
        router.go(page);
        await t.pumpAndSettle();
        expect(_words(t).where(_names.hasMatch), isEmpty, reason: name);
      }
    });
  }

  group("the phone's notices, and hicoach.app's pages inside the app,", () {
    testPhone('go when somebody signs out', (t) async {
      final push = FakePushPhone();
      final webView = <String>[];
      final app = phone(student: true, push: push, webView: webView);
      await app.pump(t);
      expect((push.cleared, webView.length), (0, 0));
      await _signOut(t, app);
      expect((push.cleared, webView.length), (1, 1));
    });

    for (final (who, next, gone) in [
      ('stay for the same person', 'u1', 0),
      ('go once somebody else signs in', 'u2', 1),
    ]) {
      testPhone('$who after a sign-in that ran out', (t) async {
        final push = FakePushPhone();
        final webView = <String>[];
        final app = phone(
          student: true,
          push: push,
          webView: webView,
          next: next,
        );
        await app.pump(t);
        await app.container
            .read(sessionControllerProvider.notifier)
            .expire('tok', notice: 'You were signed out.', ranOut: true);
        await t.pumpAndSettle();
        expect((push.cleared, webView.length), (0, 0));
        await _signIn(t, app);
        expect((push.cleared, webView.length), (gone, gone));
      });
    }
  });

  for (final web in [false, true]) {
    testPhone('hicoach.app pages go on an iPhone too, and a browser has '
        'none: web $web', (t) async {
      final webView = <String>[];
      final app = TestApp(
        token: 'tok',
        web: web,
        reply: (o) => o.path == '/api/v1/me'
            ? jsonReply(200, {'user': userJson()})
            : errorReply(404, 'not_found'),
        overrides: [
          forgetWebViewProvider.overrideWithValue(
            () async => webView.add('forgotten'),
          ),
        ],
      );
      await app.pump(t);
      await _signOut(t, app);
      expect(webView, hasLength(web ? 0 : 1));
    });
  }
}
