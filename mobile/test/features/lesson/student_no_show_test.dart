import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:material_ui/material_ui.dart' show Size, ValueKey;

import '../../support/fake_api.dart';
import '../../support/word_split.dart';
import '../students/students_screen_test.dart' show loadAppFonts;
import 'lesson_support.dart';

// Chloe doesn't turn up for her lesson with Daniel, and he records it. Lisa,
// who pays, isn't told.

const line = "Chloe didn't show up. You recorded it on Sat 12 Dec, 11:20 am.";
const note =
    "Lisa isn't told, and the payment doesn't change. HiCoach can see it if "
    'the lesson is disputed.';

final row = find.byKey(const ValueKey('student-no-show'));
final record = find.text("Student didn't show up");
final undo = find.text('Undo no-show');

String get lessonId => (example('coach_lesson')['lesson'] as Map)['id'];
String get lessonPath => '/api/v1/coach/lessons/$lessonId';
String get path => '$lessonPath/student_no_show';

/// The lesson once it has started, with the no-show [recorded] or not.
void started(Map<String, dynamic> j, {bool recorded = false}) {
  j['cancel'] = null;
  j['student_no_show'] = recorded
      ? {'recorded_at': '2026-12-12T11:20:00+08:00', 'line': line, 'note': note}
      : null;
  j['actions'] = [
    'message',
    'report_weather',
    if (recorded) 'undo_student_no_show' else 'student_no_show',
  ];
}

/// Chloe's lesson, whose no-show is recorded and undone by the API; [refuse]
/// answers both with that error.
Future<TestApp> open(
  WidgetTester t, {
  bool recorded = false,
  String? refuse,
}) async {
  var now = recorded;
  final app = lessonApp(
    const {},
    lessonReply: (_) {
      final body = example('coach_lesson');
      started(body, recorded: now);
      return jsonReply(200, body);
    },
    studentNoShowReply: (o) {
      if (refuse != null) return errorReply(409, refuse);
      now = o.method == 'POST';
      final body = example('coach_lesson');
      started(body, recorded: now);
      return jsonReply(200, body);
    },
  );
  await app.pump(t);
  app.container.read(routerProvider).go(Routes.lesson(lessonId));
  await t.pumpAndSettle();
  return app;
}

void main() {
  testPhone("recording it says so on the lesson, and that Lisa isn't told", (
    t,
  ) async {
    final app = await open(t);
    expect(row, findsNothing);
    expect(undo, findsNothing);
    await t.tap(record);
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', path), hasLength(1));
    expect(find.text("Recorded. Lisa isn't told."), findsOneWidget);
    expect(record, findsNothing);
    expect(undo, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text(line)), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text(note)), findsOneWidget);
  });

  testPhone('undoing it takes the record off the lesson', (t) async {
    final app = await open(t, recorded: true);
    expect(row, findsOneWidget);
    await t.tap(undo);
    await t.pumpAndSettle();
    expect(app.requestsTo('DELETE', path), hasLength(1));
    expect(
      find.text('Undone. The no-show is no longer recorded.'),
      findsOneWidget,
    );
    expect(row, findsNothing);
    expect(record, findsOneWidget);
  });

  testPhone('a second tap while it is on its way sends nothing more', (
    t,
  ) async {
    for (final (recorded, method, button) in [
      (false, 'POST', record),
      (true, 'DELETE', undo),
    ]) {
      final app = await open(t, recorded: recorded);
      final answered = Completer<void>();
      app.adapter.hold = answered.future;
      await t.tap(button);
      await t.pump();
      await t.tap(button);
      await t.pump();
      answered.complete();
      await t.pumpAndSettle();
      expect(app.requestsTo(method, path), hasLength(1));
      // Answered: the button works again.
      app.adapter.hold = null;
      await t.tap(recorded ? record : undo);
      await t.pumpAndSettle();
      expect(app.requestsTo(recorded ? 'POST' : 'DELETE', path), hasLength(1));
    }
  });

  testPhone('a refusal shows what the API says and reads the lesson again', (
    t,
  ) async {
    final app = await open(t, refuse: 'cant_record_no_show');
    final before = app.requestsTo('GET', lessonPath).length;
    await t.tap(record);
    await t.pumpAndSettle();
    expect(find.text('test message for cant_record_no_show'), findsOneWidget);
    expect(app.requestsTo('GET', lessonPath), hasLength(before + 1));
    expect(row, findsNothing);
  });

  testPhone('both are buttons with a name, at least 48 high', (t) async {
    for (final (recorded, label) in [
      (false, "Student didn't show up"),
      (true, 'Undo no-show'),
    ]) {
      await open(t, recorded: recorded);
      final button = find.bySemanticsLabel(label);
      expect(
        t.getSemantics(button),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      expect(t.getSize(button).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('at 200% text on a narrow phone no word is split', (t) async {
    t.view.physicalSize = const Size(320, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.runAsync(loadAppFonts);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    for (final recorded in [false, true]) {
      await open(t, recorded: recorded);
      expect(recorded ? undo : record, findsOneWidget);
      expect(splitWords(t), isEmpty);
    }
  });

  testPhone('a record too old to undo stays, with no undo', (t) async {
    await pumpLesson(
      t,
      change: (j) {
        started(j, recorded: true);
        j['actions'] = <String>[];
      },
    );
    expect(row, findsOneWidget);
    expect(undo, findsNothing);
    expect(record, findsNothing);
  });

  testPhone('a backend from before no-shows still shows the lesson', (t) async {
    await pumpLesson(t, change: (j) => j.remove('student_no_show'));
    expect(find.text("Chloe's backhand"), findsOneWidget);
    expect(row, findsNothing);
    expect(record, findsNothing);
  });
}
