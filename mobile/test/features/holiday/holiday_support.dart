import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_api.dart';
import '../schedule/schedule_support.dart';

export '../schedule/schedule_support.dart'
    show example, openSchedule, saturdayMorning, testPhone;

/// The preview example with its `done` as POST /coach/holidays answers it.
Map<String, dynamic> doneBody() => example('coach_holiday_preview')
  ..['done'] = {
    'title': '2 lessons cancelled',
    'lines': [
      "Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; "
          "Lisa's credit is back in the package.",
    ],
    'told': 'Sarah Chen and Lisa Moh have been told',
    'resume': 'Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan.',
  };

/// The schedule example with no holiday (Thu 24 - Sun 27 Dec is free to pick)
/// unless [holidays] says otherwise.
Map<String, dynamic> scheduleWith([
  List<Map<String, String>> holidays = const [],
]) => example('coach_schedule')..['holidays'] = holidays;

/// A signed-in coach on Sat 12 Dec 2026, 8:45 am. The preview and the
/// holiday answer as given (the examples by default).
TestApp holidayApp({
  Map<String, dynamic>? schedule,
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? setReply,
}) => TestApp(
  token: 'tok',
  now: saturdayMorning,
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {'user': userJson()}),
    ('GET', '/api/v1/coach/home') => jsonReply(200, example('coach_home')),
    ('GET', '/api/v1/coach/schedule') => jsonReply(
      200,
      schedule ?? scheduleWith(),
    ),
    ('GET', '/api/v1/coach/requests') => jsonReply(
      200,
      example('coach_requests'),
    ),
    ('GET', '/api/v1/coach/holidays/preview') =>
      previewReply != null
          ? previewReply(o)
          : jsonReply(200, example('coach_holiday_preview')),
    ('GET', '/api/v1/coach/holidays') => jsonReply(200, {'holidays': []}),
    ('POST', '/api/v1/coach/holidays') =>
      setReply != null ? setReply(o) : jsonReply(201, doneBody()),
    ('GET', '/api/v1/coach/students') => jsonReply(200, {'students': []}),
    ('GET', '/api/v1/coach/student_holidays') => jsonReply(200, {
      'holidays': [],
    }),
    _ => errorReply(404, 'not_found'),
  },
);

/// Opens Schedule, Week view, "Set a holiday" and, for who is away, "Me".
Future<TestApp> openDates(
  WidgetTester t, {
  Map<String, dynamic>? schedule,
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? setReply,
}) async {
  final app = holidayApp(
    schedule: schedule,
    previewReply: previewReply,
    setReply: setReply,
  );
  await openSchedule(t, app);
  await t.tap(find.text('Week'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Set a holiday'));
  await t.tap(find.text('Set a holiday'));
  await t.pumpAndSettle();
  await t.tap(find.text('Me'));
  await t.pumpAndSettle();
  return app;
}

/// Taps first and last day (labels as the grid gives them for screen readers).
Future<void> pickDays(WidgetTester t, String first, String last) async {
  await t.tap(find.bySemanticsLabel(first));
  await t.pumpAndSettle();
  await t.tap(find.bySemanticsLabel(last));
  await t.pumpAndSettle();
}
