import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../support/coach_examples.dart';
import '../support/fake_api.dart';
import 'lesson/cancel_sheet_test.dart'
    show cancelledReply, previewByReason, priya;
import 'lesson/lesson_screen_test.dart' show waiting;
import 'lesson/lesson_support.dart';
import 'lesson/refund_test.dart' show taught;
import 'lesson/student_report_test.dart' show alarm, lessonId, weatherApp;
import 'lesson/weather_sheet_test.dart' show marcus, nineTwenty, reportedReply;
import 'links/group_class_test.dart' show classExample;
import 'links/links_test.dart' show tapText;
import 'schedule/late_class_cancel_test.dart' as late_cancel show requests;
import 'schedule/schedule_support.dart' show scheduleApp;

const _lesson = '/lessons/0b8a1c5e-9f7d-4f0e-8d55-2f6f1b1c9a01';

ResponseBody _no(RequestOptions _) => errorReply(409, 'not_waiting');

/// Once the coach has changed something, or was refused because somebody else
/// had, the tabs under the page show what the server has now.
void main() {
  // What the coach does: the app, the page it is done on, what is tapped, and
  // the tabs that change with it.
  final changes =
      <
        String,
        (
          TestApp Function(),
          String?,
          Future<void> Function(WidgetTester),
          List<String>,
        )
      >{
        'a request answered': (
          () => scheduleApp(answerReply: _no),
          Routes.scheduleRequests,
          (t) => tapText(t, 'Decline'),
          [Routes.home, Routes.schedule, Routes.scheduleRequests],
        ),
        "a student's report agreed to": (
          () => weatherApp(others: 2),
          Routes.scheduleRequests,
          (t) => tapText(t, 'Agree'),
          [Routes.home, Routes.schedule],
        ),
        "a student's report answered already": (
          () => weatherApp(others: 2, answer: (_) => errorReply(409, 'no')),
          Routes.scheduleRequests,
          (t) => tapText(t, 'Agree'),
          [Routes.home, Routes.schedule, Routes.scheduleRequests],
        ),
        'what the others in a class pay': (
          () => scheduleApp(
            requests: late_cancel.requests(others: 2),
            answerReply: (_) => jsonReply(200, classExample()),
          ),
          Routes.scheduleRequests,
          (t) => tapText(t, r'S$60 each, the rate for 2'),
          [Routes.home, Routes.schedule, Routes.scheduleRequests],
        ),
        'what the others in a class pay, refused': (
          () => scheduleApp(
            requests: late_cancel.requests(others: 2),
            answerReply: _no,
          ),
          Routes.scheduleRequests,
          (t) => tapText(t, r'S$60 each, the rate for 2'),
          [Routes.home, Routes.schedule, Routes.scheduleRequests],
        ),
        'a lesson cancelled': (
          () {
            final body = example('coach_lesson');
            priya(body);
            return lessonApp(
              body,
              previewReply: previewByReason,
              cancelReply: cancelledReply,
            );
          },
          _lesson,
          (t) async {
            await tapText(t, 'Cancel');
            await tapText(t, 'Sick');
            await tapText(t, 'Cancel lesson');
          },
          [
            Routes.home,
            Routes.schedule,
            Routes.scheduleRequests,
            Routes.students,
          ],
        ),
        'a new time agreed to': (
          () {
            final body = example('coach_lesson');
            waiting(body, by: 'student');
            return lessonApp(
              body,
              answerReply: (_) => jsonReply(200, example('coach_lesson')),
            );
          },
          _lesson,
          (t) => tapText(t, 'Accept new time'),
          [Routes.home, Routes.schedule, Routes.scheduleRequests],
        ),
        'credit given back': (
          () {
            final body = example('coach_lesson');
            taught(body);
            return lessonApp(
              body,
              waiverReply: (_) {
                final given = example('coach_lesson');
                taught(given, given: 60);
                return jsonReply(200, given);
              },
            );
          },
          _lesson,
          (t) async {
            await tapText(t, 'Give credit back');
            await tapText(t, 'Give back 1 h');
          },
          [Routes.home, Routes.schedule],
        ),
        'a weather stop': (
          () {
            final body = example('coach_lesson');
            marcus(body);
            return lessonApp(
              body,
              now: nineTwenty,
              weatherReportReply: reportedReply,
            );
          },
          _lesson,
          (t) async {
            await tapText(t, 'Weather stop');
            await tapText(t, '9:20 am');
            await tapText(t, 'Weather stop at 9:20 am');
          },
          [Routes.home, Routes.schedule, Routes.scheduleRequests],
        ),
        "a student's report agreed to in the pop-up": (
          () => weatherApp(alarm: true),
          null,
          (t) =>
              t.tap(find.descendant(of: alarm, matching: find.text('Agree'))),
          ['/lessons/$lessonId'],
        ),
        "a student's report answered already, in the pop-up": (
          () => weatherApp(alarm: true, answer: (_) => errorReply(409, 'no')),
          null,
          (t) =>
              t.tap(find.descendant(of: alarm, matching: find.text('Agree'))),
          ['/lessons/$lessonId'],
        ),
      };

  for (final MapEntry(key: name, value: (make, page, change, tabs))
      in changes.entries) {
    for (final tab in tabs) {
      testPhone('$name: $tab under it shows it', (t) async {
        final app = make();
        final reply = app.adapter.reply;
        var changed = false;
        // Every place has another name once the change was sent.
        app.adapter.reply = (o) async {
          final sent = o.method != 'GET' && o.path != '/api/v1/devices';
          changed = changed || sent;
          final own = o.path == '/api/v1/coach/students/overview'
              ? jsonReply(200, coachExample(o))
              : await reply(o);
          if (o.method != 'GET' || !changed) return own;
          final body = await utf8.decodeStream(own.stream);
          return ResponseBody.fromString(
            body
                .replaceAll('Tennis Centre', 'New Court')
                .replaceAll('Condo court', 'New Court')
                .replaceAll('3 students', 'New Court'),
            own.statusCode,
            headers: own.headers,
          );
        };
        await app.pump(t);
        final router = app.container.read(routerProvider);
        router.go(tab);
        await t.pumpAndSettle();
        final before = find.textContaining(
          RegExp('Tennis Centre|Condo court|3 students'),
        );
        final after = find.textContaining('New Court');
        // The pop-up is over the tab by itself.
        if (page != null) {
          expect(before, findsWidgets);
          router.push(page);
          await t.pumpAndSettle();
        }
        await change(t);
        await t.pump(const Duration(seconds: 5));
        await t.pumpAndSettle();
        expect(changed, isTrue);
        if (page != null && router.state.uri.toString() != tab) {
          router.pop();
          await t.pumpAndSettle();
        }
        expect(after, findsWidgets);
        expect(before, findsNothing);
      });
    }
  }
}
