import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/features/home/home_controller.dart';
import 'package:hi_coach/features/schedule/schedule_controller.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart' show readExample;
import '../schedule/schedule_support.dart';

export '../schedule/schedule_support.dart'
    show deepCopy, example, saturdayMorning, testPhone;

/// A signed-in coach whose lesson details answer with [body], or with
/// [lessonReply] when given. Home and the rest answer as in the schedule tests.
TestApp lessonApp(
  Map<String, dynamic> body, {
  ResponseBody Function(RequestOptions)? lessonReply,
  ResponseBody Function(RequestOptions)? optionsReply,
  ResponseBody Function(RequestOptions)? proposeReply,
  ResponseBody Function(RequestOptions)? weekOptionsReply,
  ResponseBody Function(RequestOptions)? skipReply,
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? cancelReply,
  ResponseBody Function(RequestOptions)? waiverReply,
  ResponseBody Function(RequestOptions)? weatherOptionsReply,
  ResponseBody Function(RequestOptions)? weatherReportReply,
  ResponseBody Function(RequestOptions)? answerReply,
  ResponseBody Function(RequestOptions)? requestsReply,
  ResponseBody Function(RequestOptions)? bookingReply,
  ResponseBody Function(RequestOptions)? noShowReply,
  ResponseBody Function(RequestOptions)? studentNoShowReply,
  DateTime? now,
  List<Override> overrides = const [],
}) => TestApp(
  token: 'tok',
  now: now ?? saturdayMorning,
  overrides: overrides,
  reply: (o) {
    if (o.path.endsWith('/reschedule_options') && o.method == 'GET') {
      return optionsReply != null
          ? optionsReply(o)
          : jsonReply(200, example('coach_reschedule_options'));
    }
    if (o.path.endsWith('/cancellation_preview') && o.method == 'GET') {
      return previewReply != null
          ? previewReply(o)
          : jsonReply(200, example('coach_cancellation_preview'));
    }
    if (o.path.endsWith('/cancellation') && o.method == 'POST') {
      return cancelReply != null
          ? cancelReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path.endsWith('/weather_options') && o.method == 'GET') {
      return weatherOptionsReply != null
          ? weatherOptionsReply(o)
          : jsonReply(200, example('coach_weather_options'));
    }
    if (o.path.endsWith('/weather_report') && o.method == 'POST') {
      return weatherReportReply != null
          ? weatherReportReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path.contains('/no_show_report/') && noShowReply != null) {
      return noShowReply(o);
    }
    if (o.path.endsWith('/student_no_show') && studentNoShowReply != null) {
      return studentNoShowReply(o);
    }
    if (o.path.endsWith('/waiver') && o.method == 'POST') {
      return waiverReply != null
          ? waiverReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path.endsWith('/skipped_weeks') && o.method == 'POST') {
      return skipReply != null ? skipReply(o) : errorReply(404, 'not_found');
    }
    if (o.path.endsWith('/week_options') && o.method == 'GET') {
      return weekOptionsReply != null
          ? weekOptionsReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path.startsWith('/api/v1/coach/reschedule_requests/') &&
        o.method == 'POST') {
      return answerReply != null
          ? answerReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path.startsWith('/api/v1/coach/bookings/') && o.method == 'POST') {
      return bookingReply != null
          ? bookingReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path == '/api/v1/coach/requests' && requestsReply != null) {
      return requestsReply(o);
    }
    if (o.path.endsWith('/reschedule_requests') && o.method == 'POST') {
      return proposeReply != null
          ? proposeReply(o)
          : errorReply(404, 'not_found');
    }
    if (o.path.startsWith('/api/v1/coach/lessons/') && o.method == 'GET') {
      return lessonReply != null ? lessonReply(o) : jsonReply(200, body);
    }
    return switch (o.path) {
      '/api/v1/me' => jsonReply(200, {'user': userJson()}),
      '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
      '/api/v1/coach/schedule' => jsonReply(200, example('coach_schedule')),
      '/api/v1/coach/requests' => jsonReply(200, example('coach_requests')),
      _ => errorReply(404, 'not_found'),
    };
  },
);

/// Opens the lesson details of [example] (changed by [change]) on top of Home.
Future<TestApp> pumpLesson(
  WidgetTester t, {
  String example = 'coach_lesson',
  void Function(Map<String, dynamic> json)? change,
  ResponseBody Function(RequestOptions)? lessonReply,
  ResponseBody Function(RequestOptions)? optionsReply,
  ResponseBody Function(RequestOptions)? proposeReply,
  ResponseBody Function(RequestOptions)? weekOptionsReply,
  ResponseBody Function(RequestOptions)? skipReply,
  ResponseBody Function(RequestOptions)? previewReply,
  ResponseBody Function(RequestOptions)? cancelReply,
  ResponseBody Function(RequestOptions)? waiverReply,
  ResponseBody Function(RequestOptions)? weatherOptionsReply,
  ResponseBody Function(RequestOptions)? weatherReportReply,
  ResponseBody Function(RequestOptions)? answerReply,
  ResponseBody Function(RequestOptions)? requestsReply,
  ResponseBody Function(RequestOptions)? bookingReply,
  DateTime? now,
  List<Override> overrides = const [],
}) async {
  final body = _example(example);
  change?.call(body);
  final app = lessonApp(
    body,
    lessonReply: lessonReply,
    optionsReply: optionsReply,
    proposeReply: proposeReply,
    weekOptionsReply: weekOptionsReply,
    skipReply: skipReply,
    previewReply: previewReply,
    cancelReply: cancelReply,
    waiverReply: waiverReply,
    weatherOptionsReply: weatherOptionsReply,
    weatherReportReply: weatherReportReply,
    requestsReply: requestsReply,
    bookingReply: bookingReply,
    answerReply: answerReply,
    now: now,
    overrides: overrides,
  );
  await app.pump(t);
  final id = (body['lesson'] as Map)['id'] as String;
  app.container.read(routerProvider).push(Routes.lesson(id));
  await t.pumpAndSettle();
  return app;
}

Map<String, dynamic> _example(String name) =>
    deepCopy(readExample(name)) as Map<String, dynamic>;

/// Keeps Home, Schedule and Requests loaded, and answers which of them have
/// been read again since.
Future<List<String> Function()> holdPages(WidgetTester t, TestApp app) async {
  final container = ProviderScope.containerOf(
    t.element(find.byType(Scaffold).first),
  );
  container
    ..listen(homeControllerProvider, (_, _) {})
    ..listen(scheduleProvider, (_, _) {})
    ..listen(requestsProvider, (_, _) {});
  await t.pumpAndSettle();
  const pages = ['home', 'schedule', 'requests'];
  int reads(String page) => app.requestsTo('GET', '/api/v1/coach/$page').length;
  final before = {for (final p in pages) p: reads(p)};
  return () => [
    for (final p in pages)
      if (reads(p) > before[p]!) p,
  ];
}

/// Keeps the coach's requests loaded, as the requests pop-up does all day, and
/// answers how often they have been read so far.
Future<int Function()> holdRequests(WidgetTester t, TestApp app) async {
  ProviderScope.containerOf(t.element(find.byType(Scaffold).first))
      .listen(requestsProvider, (_, _) {});
  await t.pumpAndSettle();
  return () => app.requestsTo('GET', '/api/v1/coach/requests').length;
}
