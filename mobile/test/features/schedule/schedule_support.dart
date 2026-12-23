import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

/// Sat 12 Dec 2026, 8:45 am Singapore time, as an instant.
final saturdayMorning = DateTime.utc(2026, 12, 12, 0, 45);

Object? deepCopy(Object? v) => switch (v) {
  Map() => {for (final e in v.entries) e.key as String: deepCopy(e.value)},
  List() => [for (final e in v) deepCopy(e)],
  _ => v,
};

/// An example response, copied so a test can change it.
Map<String, dynamic> example(String name) =>
    deepCopy(readExample(name)) as Map<String, dynamic>;

/// A group class card as Schedule and Home list it: 90 minutes for up to 4,
/// this afternoon unless told otherwise.
Map<String, dynamic> classCard({
  String id = 'c1',
  String start = '2026-12-12T15:00:00+08:00',
  String end = '2026-12-12T16:30:00+08:00',
  int joined = 2,
  bool weekly = false,
  String? ended,
}) => {
  'id': id,
  'title': "Beginners' clinic",
  'starts_at': start,
  'ends_at': end,
  'location_name': 'Kallang Tennis Centre',
  'capacity': 4,
  'joined': joined,
  'joined_line': '$joined of 4 joined',
  'weekly': weekly,
  'ended': ended,
};

/// A signed-in coach on Home. [lessonPages] maps `list:page` (for example
/// `completed:1`) to the body the API sends for it.
TestApp scheduleApp({
  Map<String, dynamic>? schedule,
  Map<String, dynamic>? requests,
  Map<String, Map<String, dynamic>> lessonPages = const {},
  ResponseBody Function(RequestOptions)? scheduleReply,
  FutureOr<ResponseBody> Function(RequestOptions)? answerReply,
  FutureOr<ResponseBody> Function(RequestOptions)? settingReply,
  DateTime? now,
}) {
  final scheduleBody = schedule ?? example('coach_schedule');
  final requestsBody = requests ?? example('coach_requests');
  return TestApp(
    token: 'tok',
    now: now ?? saturdayMorning,
    reply: (o) => switch (o.path) {
      '/api/v1/me' => jsonReply(200, {'user': userJson()}),
      '/api/v1/coach/home' => jsonReply(200, example('coach_home')),
      '/api/v1/coach/schedule' =>
        scheduleReply != null ? scheduleReply(o) : jsonReply(200, scheduleBody),
      '/api/v1/coach/requests' => jsonReply(200, requestsBody),
      '/api/v1/coach/lessons' => () {
        final key = '${o.queryParameters['list']}:${o.queryParameters['page']}';
        final page = lessonPages[key];
        return page == null
            ? errorReply(404, 'not_found')
            : jsonReply(200, page);
      }(),
      '/api/v1/coach/settings'
          when o.method == 'PATCH' && settingReply != null =>
        settingReply(o),
      _ when o.method == 'POST' && answerReply != null => answerReply(o),
      _ => errorReply(404, 'not_found'),
    },
  );
}

/// A widget test on a phone 390 wide and tall enough for a whole page.
void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

/// Opens the app on Home and taps the Schedule tab.
Future<void> openSchedule(WidgetTester t, TestApp app) async {
  await app.pump(t);
  await t.tap(find.text('Schedule'));
  await t.pumpAndSettle();
}
