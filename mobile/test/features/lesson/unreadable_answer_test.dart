import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart' show unreadableAnswer;
import 'package:material_ui/material_ui.dart';

import '../../support/fake_api.dart';
import '../links/links_test.dart' show typeIn;
import 'cancel_sheet_test.dart' show openCancelSheet;
import 'lesson_support.dart';
import 'reschedule_screen_test.dart' show openPicker;
import 'student_no_show_test.dart' as no_show;
import 'weather_sheet_test.dart' show openWeatherSheet;

/// The coach changes a lesson and the app can't read the answer: the server
/// may have made the change, so the lesson and every list it is on are read
/// again, and nothing is sent a second time by itself.
void main() {
  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  final changes =
      <(String, Future<TestApp> Function(WidgetTester), Finder send)>[
        ('cancel', openCancelSheet, find.text('Cancel lesson')),
        (
          'move',
          (t) async {
            final app = await openPicker(t);
            await press(t, find.text('9:00 am'));
            return app;
          },
          find.text('Send Sun 13 Dec, 9:00 am to Lisa'),
        ),
        (
          'edit',
          (t) async {
            final app = await pumpLesson(t);
            await press(t, find.text('Edit details'));
            await press(t, find.text('This lesson only'));
            await typeIn(t, 'Title', "Chloe's volleys");
            return app;
          },
          find.text('Save'),
        ),
        (
          'waive',
          (t) => pumpLesson(t, example: 'coach_lesson_cancelled_late'),
          find.widgetWithText(FilledButton, 'Waive late cancellation'),
        ),
        ('student no-show', no_show.open, no_show.record),
        (
          'undo the no-show',
          (t) => no_show.open(t, recorded: true),
          no_show.undo,
        ),
        (
          'weather',
          (t) async {
            final app = await openWeatherSheet(t);
            await press(t, find.text('9:20 am'));
            return app;
          },
          find.text('Weather stop at 9:20 am'),
        ),
      ];

  for (final (name, open, send) in changes) {
    testPhone('$name: said, read again everywhere, sent once', (t) async {
      final app = await open(t);
      final readAgain = await holdPages(t, app);
      final answer = app.adapter.reply;
      app.adapter.reply = (o) =>
          o.method == 'GET' ? answer(o) : jsonReply(200, <String, dynamic>{});
      final before = app.adapter.requests.length;
      await press(t, send);
      expect(find.text(unreadableAnswer), findsOneWidget);
      // The times fill the screen: the lesson is read once it shows again.
      if (name == 'move') await press(t, find.byTooltip('Close'));
      final since = app.adapter.requests.skip(before).toList();
      expect(readAgain(), ['home', 'schedule', 'requests']);
      expect(
        since.where(
          (o) =>
              o.method == 'GET' &&
              RegExp(r'^/api/v1/coach/lessons/[^/]+$').hasMatch(o.path),
        ),
        hasLength(1),
      );
      expect(since.where((o) => o.method != 'GET'), hasLength(1));
    });
  }
}
