import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart' show readExample;
import 'lesson/cancel_sheet_test.dart'
    show cancelledReply, previewByReason, priya;
import 'lesson/lesson_support.dart';
import 'lesson/refund_test.dart' show taught;
import 'lesson/reschedule_screen_test.dart' show openPicker, sentReply;
import 'lesson/student_no_show_test.dart' show lessonId, started;
import 'lesson/student_report_test.dart' show lesson;
import 'lesson/weather_sheet_test.dart' show marcus, nineTwenty, reportedReply;
import 'links/group_class_test.dart'
    show cancelledAnswer, classApp, classExample, classId, lateCancel;
import 'links/links_test.dart' as links show open;
import 'links/links_test.dart' show tapText;

ResponseBody _wifiPage(RequestOptions _) => htmlReply(200);
ResponseBody _serverDown(RequestOptions _) => htmlReply(503);

/// A coach at the court presses a button and the signal is gone: once before
/// anything left the phone, once after the server may have done it. Either way
/// the coach reads which of the two it was, the button works again, and the
/// second press sends the same.
void main() {
  const lost = [
    (
      'before it left the phone',
      offline,
      'Could not reach HiCoach. Check your connection and try again.',
    ),
    (
      'after it left the phone',
      noAnswer,
      "HiCoach's answer didn't arrive. This may have gone through, so check "
          'before you try again.',
    ),
    ("and a cafe's Wi-Fi wants a sign-in", _wifiPage, wifiWords),
    ('and the server is down', _serverDown, serverDownWords),
  ];

  Future<TestApp> openLesson(WidgetTester t, TestApp app) async {
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.lesson(lessonId));
    await t.pumpAndSettle();
    return app;
  }

  Future<TestApp> openClass(
    WidgetTester t,
    ResponseBody Function(RequestOptions) reply, {
    Map<String, Object?> change = const {},
  }) {
    final details = classExample();
    (details['group_class'] as Map<String, dynamic>).addAll(change);
    return links.open(
      t,
      classApp(
        details: details,
        reply: (o) => o.path.endsWith('/weather_options')
            ? jsonReply(200, readExample('coach_group_class_weather_options'))
            : o.method == 'POST'
            ? reply(o)
            : null,
      ),
      Routes.groupClass(classId),
    );
  }

  // Each button: how its screen opens, what is tapped to get to it, itself,
  // and what the server answers when it hears it.
  final buttons =
      <
        String,
        (
          Future<TestApp> Function(
            WidgetTester,
            ResponseBody Function(RequestOptions),
          ),
          List<String>,
          String,
          ResponseBody Function(RequestOptions),
        )
      >{
        'Cancel lesson': (
          (t, reply) => pumpLesson(
            t,
            change: priya,
            previewReply: previewByReason,
            cancelReply: reply,
          ),
          ['Cancel'],
          'Cancel lesson',
          cancelledReply,
        ),
        'Weather stop': (
          (t, reply) => pumpLesson(
            t,
            now: nineTwenty,
            change: marcus,
            weatherReportReply: reply,
          ),
          ['Weather stop', '9:20 am'],
          'Weather stop at 9:20 am',
          reportedReply,
        ),
        'Give credit back': (
          (t, reply) => pumpLesson(t, change: taught, waiverReply: reply),
          ['Give credit back'],
          'Give back 1 h',
          (_) {
            final body = example('coach_lesson');
            taught(body, given: 60);
            return jsonReply(200, body);
          },
        ),
        "Student didn't show up": (
          (t, reply) {
            final body = example('coach_lesson');
            started(body);
            return openLesson(t, lessonApp(body, studentNoShowReply: reply));
          },
          [],
          "Student didn't show up",
          (_) {
            final body = example('coach_lesson');
            started(body, recorded: true);
            return jsonReply(200, body);
          },
        ),
        'I was there': (
          (t, reply) => openLesson(
            t,
            lessonApp(lesson(noShow: true), noShowReply: reply),
          ),
          [],
          'I was there',
          (_) => jsonReply(200, lesson(waiting: false)),
        ),
        'Send request for a new time': (
          (t, reply) => openPicker(t, proposeReply: reply),
          ['9:00 am'],
          'Send Sun 13 Dec, 9:00 am to Lisa',
          sentReply,
        ),
        'a class, cancelled': (
          openClass,
          ['Cancel class'],
          'Cancel this class',
          (_) => jsonReply(200, cancelledAnswer('Class cancelled.')),
        ),
        'a class, weather stop': (
          (t, reply) =>
              openClass(t, reply, change: {'can_report_weather': true}),
          ['Weather stop', '8:20 am'],
          'Weather stop at 8:20 am',
          (_) => jsonReply(201, classExample()),
        ),
        'a class, what the others pay': (
          (t, reply) => openClass(
            t,
            reply,
            change: {
              'late_cancels': [lateCancel],
            },
          ),
          [],
          r'S$60 each, the rate for 2',
          (_) => jsonReply(200, classExample()),
        ),
      };

  for (final MapEntry(key: name, value: (open, steps, button, done))
      in buttons.entries) {
    for (final (moment, fail, words) in lost) {
      testPhone('$name: the signal is gone $moment', (t) async {
        final sent = <RequestOptions>[];
        late final TestApp app;
        // From the press until it is back, nothing gets through: not what the
        // page reads again either.
        void signal({required bool on}) => app.adapter.hold = on
            ? null
            : (Future<void>.error(
                DioException.connectionError(
                  requestOptions: RequestOptions(),
                  reason: 'offline',
                ),
              )..ignore());
        app = await open(t, (o) {
          sent.add(o);
          if (sent.length > 1) return done(o);
          signal(on: false);
          return fail(o);
        });
        Future<void> press() async {
          for (final step in ['Try again', ...steps]) {
            if (find.text(button).evaluate().isNotEmpty) break;
            if (find.text(step).evaluate().isNotEmpty) await tapText(t, step);
          }
          await t.ensureVisible(find.text(button).first);
          await t.pumpAndSettle();
          await t.tap(find.text(button).first);
          // Not until all is still: the words are on show for 4 seconds.
          await t.pump(const Duration(milliseconds: 500));
          await t.pump(const Duration(milliseconds: 500));
        }

        await press();
        expect(sent, hasLength(1));
        expect(find.text(words), findsOneWidget);

        // The bar with the words is gone: it lies over a button at the foot.
        await t.pump(const Duration(seconds: 5));
        await t.pumpAndSettle();

        signal(on: true);
        await press();
        await t.pumpAndSettle();
        expect(sent, hasLength(2));
        expect(sent.last.path, sent.first.path);
        expect(sent.last.data, sent.first.data);
      });
    }
  }
}
