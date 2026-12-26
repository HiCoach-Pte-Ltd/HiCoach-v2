import 'dart:convert';

import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_examples.dart';
import '../support/fake_api.dart';
import 'chat/chat_test.dart' show chatApp;
import 'holiday/holiday_change_screens_test.dart'
    show changeApp, christmasId, removeButton;
import 'holiday/holiday_screens_test.dart' show setButton;
import 'holiday/holiday_support.dart' show holidayApp, pickDays;
import 'insights/earnings_screen_test.dart' show earningsApp;
import 'lesson/cancel_sheet_test.dart' show previewByReason, priya;
import 'lesson/disagreement_test.dart' as disagreement;
import 'lesson/lesson_support.dart' show lessonApp;
import 'lesson/student_report_test.dart' as report;
import 'links/group_class_test.dart' show classApp, classExample, classId;
import 'links/links_test.dart' show checkJson, linksApp, tapText, typeIn;
import 'packages/packages_test.dart' show packagesApp;
import 'schedule/late_class_cancel_test.dart' as late_cancel show requests;
import 'schedule/requests_view_test.dart' show answered, buttonOn, james;
import 'schedule/schedule_support.dart' show example, scheduleApp, testPhone;
import 'settings/rates_test.dart' show rateBox, ratesApp;
import 'setup/setup_screens_test.dart' show setupApp;

const _api = '/api/v1/coach';
const _lessonId = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';
const _chloe = '5b0c9d0e-6f1a-4b2c-8d3e-4f5a6b7c8d02';
const _lisa = '5f0c1a52-7d0e-4c0b-9a51-0d4b7f2c1a01';
final _asked =
    ((example('coach_requests')['requests'] as List).first
            as Map)['lesson']['id']
        as String;

// Each page, and what the server is asked for it.
const _home = (Routes.home, '$_api/home');
const _schedule = (Routes.schedule, '$_api/schedule');
const _requests = (Routes.scheduleRequests, '$_api/requests');
const _holidays = (Routes.holidays, '$_api/holidays');

ResponseBody _no([String code = 'not_waiting']) => errorReply(409, code);

/// [app], with the server's example for whatever it answers no page for, and as
/// many requests counted on Home and Schedule as are listed: another count alone
/// has the list read again.
TestApp _whole(TestApp app) {
  final reply = app.adapter.reply;
  Future<ResponseBody> answer(RequestOptions o) async {
    final own = await reply(o);
    if (own.statusCode != 404 || o.method != 'GET') return own;
    final json = coachExample(o);
    return json == null ? own : jsonReply(200, json);
  }

  Future<Map<String, dynamic>> read(ResponseBody body) async =>
      jsonDecode(await utf8.decodeStream(body.stream)) as Map<String, dynamic>;

  app.adapter.reply = (o) async {
    final own = await answer(o);
    if (own.statusCode != 200 ||
        (o.path != _home.$2 && o.path != _schedule.$2)) {
      return own;
    }
    final listed = await read(
      await answer(RequestOptions(method: 'GET', path: _requests.$2)),
    );
    return jsonReply(200, {
      ...await read(own),
      'requests_waiting': [
        for (final list in listed.values.whereType<List<dynamic>>()) ...list,
      ].length,
    });
  };
  return app;
}

/// What a coach changes on one page is asked for again by the page under it
/// that shows it too. (coach_elsewhere_test.dart: the ones that name a place.)
void main() {
  // What the coach does: the app, the pages it is done on, how, and the pages
  // that show it.
  final changes =
      <
        String,
        (
          TestApp Function(),
          List<String>,
          Future<void> Function(WidgetTester),
          List<(String, String)>,
        )
      >{
        'a holiday set': (
          holidayApp,
          [Routes.holiday],
          (t) async {
            await pickDays(t, 'Thu 24 Dec', 'Sun 27 Dec');
            await tapText(t, 'Continue');
            await t.ensureVisible(setButton());
            await t.tap(setButton());
          },
          [_home, _schedule, _requests, _holidays],
        ),
        'a holiday removed': (
          changeApp,
          [Routes.holidayDetails(christmasId)],
          (t) async {
            await tapText(t, 'Remove');
            await t.ensureVisible(removeButton());
            await t.tap(removeButton());
          },
          [_home, _schedule, _requests, _holidays],
        ),
        'a holiday changed on another phone': (
          () => changeApp(deleteReply: (_) => _no('holiday_changed')),
          [Routes.holidayDetails(christmasId)],
          (t) async {
            await tapText(t, 'Remove');
            await t.ensureVisible(removeButton());
            await t.tap(removeButton());
          },
          [_holidays],
        ),
        'a disagreement sent': (
          disagreement.app,
          [Routes.lesson(disagreement.lessonId)],
          (t) async {
            await tapText(t, 'Report');
            await t.enterText(find.byType(TextField), 'We finished at 12.');
            await tapText(t, 'Send');
          },
          [_requests],
        ),
        "a student's report agreed to on the lesson": (
          report.weatherApp,
          [Routes.lesson(report.lessonId)],
          (t) => tapText(t, 'Agree'),
          [_home, _schedule, _requests],
        ),
        'a lesson booked as confirmed': (
          () => linksApp(
            reply: (o) => switch (o.path) {
              '$_api/lessons' when o.method == 'POST' => jsonReply(201, {
                'lesson_id': _lessonId,
                'notice': 'Booked.',
              }),
              '$_api/lesson_links/check' => jsonReply(200, {
                ...checkJson(),
                'confirm': {
                  'allowed': true,
                  'button': 'Book as confirmed',
                  'line': 'Has Lisa agreed?',
                  'question': 'Book this lesson as confirmed?',
                  'lines': ['Only do this if Lisa has agreed to it.'],
                  'heading': 'Send a lesson or book it',
                  'price_note': 'Paid with credit.',
                },
              }),
              _ => null,
            },
          ),
          [Routes.lessonLink],
          (t) async {
            await tapText(t, 'Lisa Moh');
            await typeIn(t, 'Place', 'Condo court');
            await tapText(t, 'Book as confirmed');
            await t.tap(find.widgetWithText(FilledButton, 'Book as confirmed'));
          },
          [_home, _schedule, _requests],
        ),
        'a lesson link sent': (
          () => linksApp(
            reply: (o) => o.method == 'POST'
                ? jsonReply(201, {'lesson_id': _lessonId})
                : null,
          ),
          [Routes.lessonLink],
          (t) async {
            await tapText(t, 'Lisa Moh');
            await typeIn(t, 'Place', 'Condo court');
            await tapText(t, 'Send lesson link');
          },
          [_home, _schedule],
        ),
        'a class made': (
          classApp,
          [Routes.lessonLink],
          (t) async {
            await tapText(t, 'Group class');
            await typeIn(t, 'Place', 'Condo court');
            await tapText(t, 'Create class link');
          },
          [_home, _schedule, _requests],
        ),
        'a request answered already': (
          () => scheduleApp(answerReply: (_) => _no()),
          [Routes.scheduleRequests],
          (t) => tapText(t, 'Decline'),
          [(Routes.lesson(_asked), '$_api/lessons/$_asked')],
        ),
        for (final (how, answer) in [
          ('', () => jsonReply(200, classExample())),
          (', refused', _no),
        ])
          'what the others in a class pay$how': (
            () => scheduleApp(
              requests: late_cancel.requests(others: 2),
              answerReply: (_) => answer(),
            ),
            [Routes.scheduleRequests],
            (t) => tapText(t, r'S$60 each, the rate for 2'),
            [
              (Routes.groupClass(classId), '$_api/group_classes/$classId'),
              _requests,
            ],
          ),
        'a request answered': (
          () => scheduleApp(answerReply: (_) => answered({james})),
          [Routes.scheduleRequests],
          (t) => tapText(t, 'Decline'),
          [(Routes.notices, '/api/v1/notifications')],
        ),
        'a request answered, and the answer unreadable': (
          () => scheduleApp(answerReply: (_) => jsonReply(200, {})),
          [],
          (t) => tapText(t, 'Decline'),
          [_requests],
        ),
        "Don't ask me again, for the same time": (
          () => scheduleApp(
            answerReply: (_) => answered({james}),
            settingReply: (_) => jsonReply(200, example('coach_settings')),
          ),
          [Routes.scheduleRequests],
          (t) async {
            await t.tap(buttonOn('James Wu', 'Accept'));
            await t.pumpAndSettle();
            await tapText(t, "Don't ask me again");
            await t.tap(find.byKey(const ValueKey('same-time-accept')));
          },
          [(Routes.settings, '$_api/settings')],
        ),
        'a lesson sent in a chat': (
          () => chatApp(
            replies: {
              ('GET', '$_api/students'): (_) => jsonReply(200, {
                'students': [
                  {
                    'learner_id': 'l-chloe',
                    'payer_id': '0b9d2c4e-6a1f-4e3b-8d27-3c5e7f9a1b06',
                    'name': 'Lisa Moh',
                    'learner_name': 'Chloe',
                    'line': 'Parent of Chloe',
                    'for_child': true,
                  },
                ],
              }),
              ('GET', '$_api/lesson_links/check'): (_) =>
                  jsonReply(200, checkJson()),
              ('POST', '$_api/conversations/$_lisa/lesson_card'): (_) =>
                  jsonReply(201, {
                    'message':
                        (example('coach_conversation_cards')['messages']
                            as List)[1],
                  }),
            },
          ),
          [Routes.chat(_lisa), Routes.chatLesson(_lisa)],
          (t) async {
            await tapText(t, 'Chloe');
            await typeIn(t, 'Place', 'Condo court');
            await tapText(t, 'Send in chat');
          },
          [_home, _schedule],
        ),
        'a first package, from a student': (
          () {
            final app = scheduleApp();
            final reply = app.adapter.reply;
            app.adapter.reply = (o) => o.path == '$_api/students/$_chloe'
                ? jsonReply(200, {
                    ...example('coach_student'),
                    'packages_on_offer': false,
                  })
                : reply(o);
            return app;
          },
          [],
          (t) => tapText(t, 'Package'),
          [(Routes.student(_chloe), '$_api/students/$_chloe')],
        ),
        for (final (how, button) in [
          ('saved', 'Save and continue'),
          ('saved on the way to Packages', 'Packages'),
        ])
          'a first rate $how': (
            () {
              final sports = example('coach_sports');
              final unrated = (sports['sports'] as List)
                  .where((s) => (s as Map)['hourly_rate_cents'] == null)
                  .toList();
              return setupApp(
                replies: {
                  for (final method in ['GET', 'PATCH'])
                    (
                      method,
                      method == 'GET'
                          ? '$_api/sports'
                          : '$_api/sports/${(unrated.single as Map)['id']}',
                    ): (_) =>
                        jsonReply(200, {...sports, 'sports': unrated}),
                },
              );
            },
            [Routes.setupRate],
            (t) async {
              await t.enterText(find.byType(TextField), '70');
              await tapText(t, button);
            },
            [(Routes.setup, '$_api/setup')],
          ),
        'travel worked out': (
          earningsApp,
          [],
          (t) => tapText(t, 'Work out my travel'),
          [(Routes.earnings, '$_api/travel')],
        ),
        'Home pulled down': (
          scheduleApp,
          [],
          (t) async {
            await t.fling(
              find.byType(Scrollable).first,
              const Offset(0, 400),
              1000,
            );
          },
          [
            _home,
            (Routes.home, '$_api/requests'),
            (Routes.home, '$_api/earnings_trend'),
          ],
        ),
        'a package link sent': (
          packagesApp,
          [],
          (t) async {
            await t.tap(find.byKey(const ValueKey('packages-send')));
            await t.pumpAndSettle();
            await t.tap(find.byKey(const ValueKey('send-student-new')));
            await t.pumpAndSettle();
            await t.tap(find.byKey(const ValueKey('send-package')));
          },
          [(Routes.settingsPackages, '$_api/packages')],
        ),
        'a new rate': (
          ratesApp,
          [Routes.priceChange('6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01')],
          (t) async {
            await t.enterText(rateBox(), '90');
            await tapText(t, 'Continue');
            await tapText(t, 'New bookings only');
            await tapText(t, 'Save new rate');
          },
          [(Routes.settingsRates, '$_api/sports')],
        ),
        'a lesson that can no longer be cancelled': (
          () {
            final body = example('coach_lesson');
            priya(body);
            return lessonApp(body, previewReply: (_) => _no());
          },
          [],
          (t) => tapText(t, 'Cancel'),
          [(Routes.lesson(_lessonId), '$_api/lessons/$_lessonId')],
        ),
        'a lesson whose cancelling does something else now': (
          () {
            final body = example('coach_lesson');
            priya(body);
            return lessonApp(
              body,
              previewReply: previewByReason,
              cancelReply: (_) => _no('shown_changed'),
            );
          },
          [],
          (t) async {
            await tapText(t, 'Cancel');
            await tapText(t, 'Sick');
            await tapText(t, 'Cancel lesson');
          },
          [(Routes.lesson(_lessonId), '$_api/lessons/$_lessonId')],
        ),
      };

  for (final MapEntry(key: name, value: (make, pages, change, shown))
      in changes.entries) {
    for (final (under, path) in shown) {
      testPhone('$name: $under is read again', (t) async {
        final app = _whole(make());
        var asked = 0;
        final reply = app.adapter.reply;
        app.adapter.reply = (o) {
          // Only what is asked for after the change was sent counts.
          if (o.method != 'GET' && !o.path.endsWith('/search')) asked = 0;
          if (o.method == 'GET' && o.path == path) asked++;
          return reply(o);
        };
        await app.pump(t);
        final router = app.container.read(routerProvider);
        router.go(under);
        await t.pumpAndSettle();
        expect(asked, greaterThan(0));
        for (final page in pages) {
          router.push(page);
          await t.pumpAndSettle();
        }
        asked = 0;
        await change(t);
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 5));
        // Back, as the coach goes: a page can be waiting for it.
        while (router.state.uri.toString() != under && router.canPop()) {
          router.pop();
          await t.pumpAndSettle();
        }
        router.go(under);
        await t.pumpAndSettle();
        expect(asked, greaterThan(0));
      });
    }
  }
}
