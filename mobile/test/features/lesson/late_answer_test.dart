import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/students/students_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart' show readExample;
import '../links/links_test.dart'
    show checkJson, lessonId, linksApp, open, tapText, typeIn;
import 'cancel_sheet_test.dart' show openCancelSheet;
import 'lesson_screen_test.dart' show waiting;
import 'lesson_support.dart';
import 'refund_test.dart' show taught;
import 'weather_sheet_test.dart' show openWeatherSheet;

const studentsPath = '/api/v1/coach/students/overview';

/// A slow server: the coach taps a button, closes the sheet or leaves the page,
/// and only then does the answer come. It must not close the page they are on
/// now, and what it changed must show.
void main() {
  /// Holds every answer from here until the returned call.
  void Function() slow(TestApp app) {
    final gate = Completer<void>();
    app.adapter.hold = gate.future;
    return () {
      app.adapter.hold = null;
      gate.complete();
    };
  }

  int reads(TestApp app, String path) => app.requestsTo('GET', path).length;

  Future<void> closeSheet(WidgetTester t) async {
    await t.tapAt(const Offset(195, 20));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  }

  Future<void> back(WidgetTester t) async {
    // A long page has scrolled its top away: back up to it first.
    final button = find.byTooltip('Back', skipOffstage: false).first;
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  testPhone('cancelling: the lesson page stays when the sheet was closed '
      'first', (t) async {
    final app = await openCancelSheet(t);
    final answer = slow(app);
    await t.tap(find.text('Cancel lesson'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    // Still the lesson's page, now cancelled.
    expect(find.text('Priya Lim'), findsOneWidget);
    expect(find.text('Morning, Daniel'), findsNothing);
    expect(find.textContaining("Priya isn't charged"), findsOneWidget);
  });

  testPhone('cancelling: a refusal is told on the lesson page', (t) async {
    final app = await openCancelSheet(
      t,
      cancelReply: (_) => errorReply(409, 'not_cancellable'),
    );
    final answer = slow(app);
    await t.tap(find.text('Cancel lesson'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(find.text('test message for not_cancellable'), findsOneWidget);
    expect(find.text('Morning, Daniel'), findsNothing);
  });

  testPhone('skipping a week: the lesson page stays', (t) async {
    final app = await pumpLesson(
      t,
      skipReply: (_) =>
          jsonReply(201, {'date': '2026-12-19', 'line': 'It is skipped.'}),
    );
    await t.tap(find.text('Skip a week'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sat 19 Dec'));
    await t.pumpAndSettle();
    final answer = slow(app);
    await t.tap(find.text('Skip Sat 19 Dec'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(find.text('It is skipped.'), findsOneWidget);
    expect(find.text('Skip a week'), findsOneWidget);
  });

  testPhone('weather: the lesson page stays and shows the report', (t) async {
    final app = await openWeatherSheet(t);
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    final answer = slow(app);
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Weather reported. Marcus is told.'), findsOneWidget);
    expect(find.textContaining('Weather stopped play'), findsOneWidget);
    expect(find.text('Morning, Daniel'), findsNothing);
  });

  testPhone('weather: a refusal is told on the lesson page', (t) async {
    final app = await openWeatherSheet(
      t,
      reportReply: (_) => errorReply(409, 'not_reportable'),
    );
    await t.tap(find.text('9:20 am'));
    await t.pumpAndSettle();
    final answer = slow(app);
    await t.tap(find.text('Weather stop at 9:20 am'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(find.text('test message for not_reportable'), findsOneWidget);
    expect(find.text('Marcus Tan'), findsOneWidget);
    expect(find.text('Morning, Daniel'), findsNothing);
  });

  testPhone('giving credit back: the lesson page stays', (t) async {
    final app = await pumpLesson(
      t,
      change: taught,
      waiverReply: (_) => errorReply(409, 'not_waivable'),
    );
    await t.tap(find.text('Give credit back'));
    await t.pumpAndSettle();
    final answer = slow(app);
    await t.tap(find.byType(FilledButton));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('test message for not_waivable'), findsOneWidget);
    expect(find.text('Give credit back'), findsOneWidget);
  });

  testPhone('saving details: the lesson page shows them', (t) async {
    final changed =
        deepCopy(readExample('coach_lesson')) as Map<String, dynamic>;
    changed['title'] = "Chloe's volleys";
    final app = await open(
      t,
      linksApp(
        lesson: deepCopy(readExample('coach_lesson')) as Map<String, dynamic>,
        reply: (o) => o.method == 'PATCH' ? jsonReply(200, changed) : null,
      ),
      Routes.lesson(lessonId),
    );
    await tapText(t, 'Edit details');
    await t.tap(find.text('This lesson only'));
    await t.pumpAndSettle();
    await typeIn(t, 'Title', "Chloe's volleys");
    final answer = slow(app);
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text("Chloe's volleys"), findsOneWidget);
  });

  testPhone('saving details: a refusal is told after the sheet closed', (
    t,
  ) async {
    final app = await open(
      t,
      linksApp(
        lesson: deepCopy(readExample('coach_lesson')) as Map<String, dynamic>,
        reply: (o) =>
            o.method == 'PATCH' ? errorReply(409, 'lesson_over') : null,
      ),
      Routes.lesson(lessonId),
    );
    await tapText(t, 'Edit details');
    await t.tap(find.text('This lesson only'));
    await t.pumpAndSettle();
    await typeIn(t, 'Title', "Chloe's volleys");
    final answer = slow(app);
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pump();
    await closeSheet(t);
    answer();
    await t.pumpAndSettle();
    expect(find.text('test message for lesson_over'), findsOneWidget);
  });

  testPhone('answering a request to move: told after leaving the page', (
    t,
  ) async {
    final app = await pumpLesson(
      t,
      change: (j) => waiting(j, by: 'student'),
      answerReply: (_) => jsonReply(200, {
        ...example('coach_requests'),
        'requests_waiting': 2,
        'declined_names': <String>[],
      }),
    );
    final answer = slow(app);
    await t.ensureVisible(find.text('Accept new time'));
    await t.tap(find.text('Accept new time'));
    await t.pump();
    await back(t);
    expect(find.text('Morning, Daniel'), findsOneWidget);
    final before = reads(app, '/api/v1/coach/home');
    answer();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Lesson moved.'), findsOneWidget);
    expect(reads(app, '/api/v1/coach/home'), greaterThan(before));
  });

  group('New lesson', () {
    const notice = "Chloe's lesson on Sun 13 Dec, 9:00 am is booked.";
    const offer = {
      'allowed': true,
      'button': 'Book as confirmed',
      'line': 'Has Lisa already agreed to this lesson?',
      'question': 'Book this lesson as confirmed?',
      'lines': ['Only do this if Lisa has agreed to it.'],
      'heading': 'Send a lesson or book it as confirmed',
      'price_note': 'Lisa sees the price before accepting.',
    };

    /// New lesson over [under], filled in for Chloe.
    Future<TestApp> filled(
      WidgetTester t,
      String path, {
      String under = Routes.home,
    }) async {
      final app = linksApp(
        reply: (o) {
          if (o.method == 'POST' && o.path == path) {
            return jsonReply(201, {'lesson_id': lessonId, 'notice': notice});
          }
          if (!o.path.endsWith('/check')) return null;
          final asked = o.queryParameters.containsKey('student[payer_id]');
          return jsonReply(200, {
            ...checkJson(),
            'confirm': asked ? offer : null,
          });
        },
      );
      await app.pump(t);
      final router = app.container.read(routerProvider)..go(under);
      await t.pumpAndSettle();
      router.push(Routes.lessonLink);
      await t.pumpAndSettle();
      await tapText(t, 'Lisa Moh');
      await typeIn(t, 'Place', 'Condo court');
      return app;
    }

    testPhone('booked after leaving: told, and Home is read again', (t) async {
      final app = await filled(t, '/api/v1/coach/lessons');
      await tapText(t, 'Book as confirmed');
      final answer = slow(app);
      await t.tap(find.widgetWithText(FilledButton, 'Book as confirmed'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await back(t);
      // The Students tab, opened before, shows each student's next lesson.
      app.container.listen(studentsOverviewProvider, (_, _) {});
      await t.pump();
      final before = reads(app, '/api/v1/coach/home');
      final students = reads(app, studentsPath);
      answer();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text(notice), findsOneWidget);
      expect(find.text('Morning, Daniel'), findsOneWidget);
      expect(reads(app, '/api/v1/coach/home'), greaterThan(before));
      expect(reads(app, studentsPath), greaterThan(students));
    });

    testPhone('a double tap on the sheet books once and opens the lesson', (
      t,
    ) async {
      final app = await filled(t, '/api/v1/coach/lessons');
      await tapText(t, 'Book as confirmed');
      final button = find.widgetWithText(FilledButton, 'Book as confirmed');
      // Both taps land before the sheet has moved.
      t.widget<FilledButton>(button)
        ..onPressed!()
        ..onPressed!();
      final answer = slow(app);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      answer();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(app.requestsTo('POST', '/api/v1/coach/lessons'), hasLength(1));
      expect(find.text(notice), findsOneWidget);
      expect(find.text('Morning, Daniel'), findsNothing);
    });

    testPhone('a link made after leaving: told where it is', (t) async {
      final app = await filled(t, '/api/v1/coach/lesson_links');
      final answer = slow(app);
      await t.ensureVisible(find.text('Send lesson link'));
      await t.pump();
      await t.tap(find.text('Send lesson link'));
      await t.pump();
      await back(t);
      final before = reads(app, '/api/v1/coach/home');
      answer();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        find.text(
          'Your lesson link is ready. Open the lesson on Schedule to share it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Morning, Daniel'), findsOneWidget);
      expect(reads(app, '/api/v1/coach/home'), greaterThan(before));
    });

    for (final (what, button, posted, under, path) in [
      (
        'a lesson booked',
        'Book as confirmed',
        'lessons',
        Routes.schedule,
        'schedule',
      ),
      (
        'a lesson booked',
        'Book as confirmed',
        'lessons',
        Routes.scheduleRequests,
        'requests',
      ),
      (
        'a link made',
        'Send lesson link',
        'lesson_links',
        Routes.schedule,
        'schedule',
      ),
    ]) {
      testPhone('$what after going back to $under: it is read again', (
        t,
      ) async {
        final app = await filled(t, '/api/v1/coach/$posted', under: under);
        // Booked as confirmed asks first.
        if (posted == 'lessons') await tapText(t, button);
        await t.ensureVisible(find.text(button).last);
        await t.pump();
        final answer = slow(app);
        await t.tap(find.text(button).last);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await back(t);
        final before = reads(app, '/api/v1/coach/$path');
        expect(before, greaterThan(0));
        answer();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(app.requestsTo('POST', '/api/v1/coach/$posted'), hasLength(1));
        expect(reads(app, '/api/v1/coach/$path'), greaterThan(before));
      });
    }
  });
}
