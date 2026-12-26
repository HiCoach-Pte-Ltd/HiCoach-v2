import 'dart:async';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/links/link_form_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../support/can_press.dart';
import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import '../support/slow_answer.dart';
import 'holiday/holiday_change_screens_test.dart' as holiday;
import 'lesson/cancel_sheet_test.dart' show openCancelSheet;
import 'lesson/lesson_screen_test.dart' show waiting;
import 'lesson/lesson_support.dart' show pumpLesson;
import 'lesson/student_report_test.dart' as report;
import 'links/group_class_test.dart' as classes;
import 'links/links_test.dart' as links;
import 'links/links_test.dart' show tapText, typeIn;
import 'schedule/requests_alarm_test.dart' as alarm;
import 'schedule/requests_view_test.dart' show buttonOn, openRequests;
import 'schedule/schedule_support.dart' show scheduleApp, testPhone;
import 'settings/settings_screen_test.dart' as settings;
import 'setup/setup_screens_test.dart' as setup;

const _lessonId = 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885';
const _tennis = '6f1d2c3a-0c55-4a8e-9d1e-2b7c5a9e1f01';

/// While an answer is on its way, the button pressed and the others beside it
/// do nothing; once it is refused, each can be pressed again.
void main() {
  for (final (what, open, press, others)
      in <
        (String, Future<TestApp> Function(WidgetTester), Finder, List<Finder>)
      >[
        (
          'a lesson being cancelled',
          (t) async {
            final app = await openCancelSheet(
              t,
              cancelReply: (_) => errorReply(422, 'refused'),
            );
            await tapText(t, 'Sick');
            return app;
          },
          find.text('Cancel lesson'),
          [find.text('Sick')],
        ),
        (
          'details being saved',
          (t) async {
            final lesson = readExample('coach_lesson')! as Map<String, dynamic>;
            lesson['edit'] = {
              'scopes': ['this_lesson'],
            };
            final app = await links.open(
              t,
              links.linksApp(
                lesson: lesson,
                reply: (o) =>
                    o.method == 'PATCH' ? errorReply(422, 'refused') : null,
              ),
              Routes.lesson(_lessonId),
            );
            await tapText(t, 'Edit details');
            await typeIn(t, 'Note for Lisa', 'Bring water');
            return app;
          },
          find.text('Save'),
          [],
        ),
        (
          'a move being accepted',
          (t) => pumpLesson(t, change: (j) => waiting(j, by: 'student')),
          find.text('Accept new time'),
          [find.text('Decline')],
        ),
        (
          'a report being agreed to',
          (t) async {
            final app = report.weatherApp(
              answer: (_) => errorReply(422, 'refused'),
            );
            await app.pump(t);
            app.container.read(routerProvider).go(Routes.lesson(_lessonId));
            await t.pumpAndSettle();
            return app;
          },
          find.text('Agree'),
          [find.text('Say no')],
        ),
        (
          'a student being added',
          (t) async {
            final app = await links.open(
              t,
              links.linksApp(
                reply: (o) =>
                    o.method == 'POST' ? errorReply(422, 'refused') : null,
              ),
              Routes.invite,
            );
            await typeIn(t, 'Name', 'Ann Lee');
            await typeIn(t, 'Mobile', '98765432');
            return app;
          },
          find.text('Add student'),
          [],
        ),
        (
          'the alarm being snoozed',
          (t) async {
            final app = alarm.alarmApp(
              requests: () => alarm.waiting(4),
              post: (_) => errorReply(422, 'refused'),
            );
            await app.pump(t);
            await t.pumpAndSettle();
            return app;
          },
          find.text('Snooze for 30 minutes'),
          [],
        ),
        (
          'the distance charge being saved',
          (t) async {
            final app = settings.settingsApp(
              replies: {
                ('PATCH', '/api/v1/coach/settings'): (_) =>
                    errorReply(422, 'refused'),
              },
            );
            await settings.openSettings(t, app);
            await t.tap(find.byKey(const ValueKey('rule-surcharges')));
            await t.pumpAndSettle();
            return app;
          },
          find.text('Save'),
          [find.byTooltip('Remove this distance')],
        ),
        (
          'weekly hours being saved',
          (t) async {
            final app = setup.setupApp();
            await setup.open(t, app, Routes.setupHours);
            return app;
          },
          find.text('Save and continue'),
          [find.text('Mon')],
        ),
        (
          "a date's usual hours being taken",
          (t) async {
            final app = setup.setupApp();
            await setup.open(t, app, Routes.setupHours);
            return app;
          },
          find.text('Use usual hours'),
          [find.text('Mon'), find.text('Save and continue')],
        ),
        (
          'a sport being added',
          (t) async {
            final app = setup.setupApp();
            await setup.open(t, app, Routes.setupSport);
            return app;
          },
          find.text('Badminton'),
          [find.text('Add')],
        ),
        (
          'a sport being removed',
          (t) async {
            final app = setup.setupApp();
            await setup.open(t, app, Routes.setupSport);
            await t.tap(find.byTooltip('Stop teaching Pickleball'));
            await t.pumpAndSettle();
            return app;
          },
          find.widgetWithText(OutlinedButton, 'Stop teaching Pickleball'),
          [find.byKey(const ValueKey('sport-$_tennis'))],
        ),
      ]) {
    testPhone('$what: nothing beside it can be pressed until it is answered', (
      t,
    ) async {
      final app = await open(t);
      await t.ensureVisible(press);
      await t.pumpAndSettle();
      // Its words can change while it sends, so look at the button itself.
      final pressed = t.element(press.first);
      final button = find.byElementPredicate((e) => e == pressed);
      for (final one in [press, ...others]) {
        expect(canPress(t, one), isTrue, reason: '$one, before');
      }
      final answer = slow(app);
      final sent = app.adapter.requests.length;
      await t.tap(press);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(app.adapter.requests.length, greaterThan(sent));
      for (final one in [button, ...others]) {
        if (one.evaluate().isEmpty) continue;
        expect(canPress(t, one), isFalse, reason: '$one, on its way');
      }
      answer();
      await t.pumpAndSettle();
      for (final one in [press, ...others]) {
        // Refused because it was answered already, the question goes.
        if (one.evaluate().isEmpty) continue;
        expect(canPress(t, one), isTrue, reason: '$one, once refused');
      }
    });
  }

  testPhone("asked first and not accepted, a request can still be answered", (
    t,
  ) async {
    final app = scheduleApp();
    await openRequests(t, app);
    final accept = buttonOn('James Wu', 'Accept');
    await t.tap(accept);
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('same-time-accept')), findsNothing);
    expect(canPress(t, accept), isTrue);
    expect(app.adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  group('A late answer about what has been changed since is not shown:', () {
    testPhone('the price of a lesson, refused', (t) async {
      final late = Completer<ResponseBody>();
      await links.open(
        t,
        links.linksApp(
          reply: (o) => switch (o.queryParameters['hourly_rate_cents']) {
            '9500' => late.future,
            '9000' => jsonReply(200, {...links.checkJson(), 'price': r'S$90'}),
            _ => null,
          },
        ),
        Routes.lessonLink,
      );
      for (final rate in ['95', '90']) {
        await typeIn(t, links.rateLabel, rate);
        await t.pump(const Duration(milliseconds: 500));
      }
      await t.pumpAndSettle();
      late.complete(errorReply(422, 'refused'));
      await t.pumpAndSettle();
      expect(find.text(r'S$90'), findsOneWidget);
      expect(find.text('test message for refused'), findsNothing);
    });

    for (final (what, answer) in [
      (
        'answered',
        () => jsonReply(200, {
          'refusal': null,
          'warnings': ['test message for refused'],
        }),
      ),
      ('refused', () => errorReply(422, 'refused')),
    ]) {
      testPhone('the time of a class, $what', (t) async {
        final late = Completer<ResponseBody>();
        await classes.openClassForm(
          t,
          classes.classApp(
            reply: (o) => o.queryParameters['duration_minutes'] == '90'
                ? late.future
                : null,
          ),
        );
        // Something turns while an answer is on its way, so nothing settles.
        final length = find.descendant(
          of: find.widgetWithText(LinkDropdown<int>, 'Length'),
          matching: find.byType(DropdownButtonFormField<int>),
        );
        await t.ensureVisible(length);
        for (final choice in ['1 h 30 min', '2 h']) {
          await t.tap(length);
          await t.pump(const Duration(seconds: 1));
          await t.tap(find.text(choice).last);
          await t.pump(const Duration(seconds: 1));
        }
        expect(find.text('Outside your weekly hours.'), findsOneWidget);
        late.complete(answer());
        await t.pumpAndSettle();
        expect(find.text('Outside your weekly hours.'), findsOneWidget);
        expect(find.text('test message for refused'), findsNothing);
      });
    }

    testPhone("the distance to a lesson's place", (t) async {
      final late = Completer<ResponseBody>();
      final charge = readExample('coach_place_charge')! as Map<String, dynamic>;
      final lesson = readExample('coach_lesson')! as Map<String, dynamic>;
      lesson['edit'] = {
        'scopes': ['this_lesson'],
      };
      final app = await links.open(
        t,
        links.linksApp(
          lesson: lesson,
          reply: (o) => o.path.endsWith('/place_charge') ? late.future : null,
        ),
        Routes.lesson(_lessonId),
      );
      await tapText(t, 'Edit details');
      await typeIn(t, 'Place', '');
      await t.pump();
      const path = '/api/v1/coach/lessons/$_lessonId/place_charge';
      expect(app.requestsTo('POST', path), hasLength(1));
      await typeIn(t, 'Place', 'By the pool');
      await t.pump();
      late.complete(jsonReply(200, charge));
      await t.pumpAndSettle();
      expect(find.text(charge['line'] as String), findsNothing);
      expect(canPress(t, find.text('Save')), isTrue);
    });

    for (final refused in [false, true]) {
      testPhone(
        'what new holiday dates would do, ${refused ? 'refused' : 'answered'}',
        (t) async {
          final late = Completer<ResponseBody>();
          final app = holiday.changeApp();
          final reply = app.adapter.reply;
          app.adapter.reply = (o) => !o.path.endsWith('/change_preview')
              ? reply(o)
              : o.queryParameters['ends_on'] == '2026-12-31'
              ? late.future
              : refused
              ? jsonReply(200, holiday.longerPreview())
              : errorReply(422, 'not_these');
          await holiday.openHoliday(t, app);
          await tapText(t, 'Change dates');
          Future<void> pick(String last) async {
            for (final day in ['Thu 24 Dec', last]) {
              await t.tap(find.bySemanticsLabel(RegExp('^$day')));
              await t.pumpAndSettle();
            }
            await t.tap(find.text('Continue'));
            await t.pump();
            await t.pump(const Duration(seconds: 1));
          }

          await pick('Thu 31 Dec');
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          await pick('Wed 30 Dec');
          final said = find.text(
            refused
                ? 'Sarah Chen · Thu 31 Dec, 6:00 pm'
                : 'test message for not_these',
          );
          expect(said, findsOneWidget);
          late.complete(
            refused
                ? errorReply(422, 'not_these')
                : jsonReply(200, holiday.longerPreview()),
          );
          await t.pumpAndSettle();
          expect(said, findsOneWidget);
        },
      );
    }
  });
}
