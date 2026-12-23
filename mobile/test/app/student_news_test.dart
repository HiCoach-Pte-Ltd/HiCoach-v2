import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:hi_coach/features/notices/notices.dart';

import '../support/fake_api.dart';
import '../support/parse_example.dart';

// A student's app in a browser gets no push. While its tab is in view it asks
// for the bell's number once a minute, and the mark that comes along says
// whether there is a new notice (docs/requirements.md, Notifications, "The
// student's app in a browser").

const _api = '/api/v1/student';
const _unread = '/api/v1/notifications/unread';
const _list = '/api/v1/notifications';
const _lesson = '00000000-0000-4000-8000-000000000041';
const _class = '00000000-0000-4000-8000-000000000501';

/// Each screen, what it is read from, and the example that answers.
final _screens = <(String, String, String, String)>[
  ('Home', Routes.studentHome, '$_api/home', 'student_home'),
  ('Lessons', Routes.studentLessons, '$_api/lessons', 'student_lessons'),
  (
    'Past lessons',
    Routes.studentHistory,
    '$_api/lessons/history',
    'student_history',
  ),
  (
    'a lesson',
    Routes.studentLesson(_lesson),
    '$_api/lessons/$_lesson',
    'student_lesson',
  ),
  (
    'a class',
    Routes.studentClass(_class),
    '$_api/group_classes/$_class',
    'student_group_class',
  ),
  (
    'Your children',
    Routes.studentChildren,
    '$_api/children',
    'student_children',
  ),
  ('Notifications', Routes.studentNotices, _list, 'notifications'),
];

void main() {
  /// The server's news mark now; '' for a server from before it, null while
  /// there is no connection.
  late String? mark;
  late int unread;

  /// The chat messages not read.
  late int messages;
  setUp(() {
    mark = 'one';
    unread = 0;
    messages = 2;
  });

  TestApp server({bool web = true}) => TestApp(
    web: web,
    token: 'saved',
    // Just after a quarter of an hour: the app reads its open screens again just
    // after each one (AppFrame), whatever the time a test runs.
    now: DateTime.utc(2026, 12, 12, 1),
    reply: (o) {
      if (o.path == _unread && o.method == 'GET') {
        if (mark == null) {
          throw DioException.connectionError(
            requestOptions: o,
            reason: 'no connection',
          );
        }
        return jsonReply(200, {
          'unread': unread,
          if (mark != '') 'news_mark': mark,
          if (mark != '') 'unread_messages': messages,
        });
      }
      for (final (_, _, path, example) in _screens) {
        if (o.path == path && o.method == 'GET') {
          return jsonReply(200, readExample(example)! as Map<String, dynamic>);
        }
      }
      return switch (o.path) {
        '/api/v1/me' => jsonReply(200, {
          'user': userJson(sides: ['student']),
        }),
        '$_api/chats/unread' => jsonReply(200, {'unread': messages}),
        '$_api/chats' => jsonReply(200, {
          ...readExample('student_chats')! as Map<String, dynamic>,
          'unread': messages,
        }),
        _ => errorReply(404, 'not_found'),
      };
    },
  );

  int asked(TestApp app, String path) => app.requestsTo('GET', path).length;

  Future<TestApp> open(
    WidgetTester t,
    String address, {
    bool web = true,
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = server(web: web);
    await app.pump(t);
    app.container.read(routerProvider).go(address);
    await t.pumpAndSettle();
    return app;
  }

  Future<void> aMinute(WidgetTester t) async {
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
  }

  Future<void> away(WidgetTester t) async {
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(t.binding.handleAppLifecycleStateChanged);
    await t.pumpAndSettle();
  }

  Future<void> back(WidgetTester t) async {
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(t.binding.handleAppLifecycleStateChanged);
    await t.pumpAndSettle();
  }

  for (final (name, address, path, _) in _screens) {
    testWidgets('$name is read again once when the mark changes, and only '
        'then', (t) async {
      final app = await open(t, address);
      final before = asked(app, path);
      expect(before, greaterThan(0));
      await aMinute(t);
      expect(asked(app, path), before, reason: 'nothing happened');

      mark = 'two';
      await aMinute(t);
      expect(asked(app, path), before + 1);
      await aMinute(t);
      expect(asked(app, path), before + 1);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('one small request a minute while nothing happens', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson));
    final before = app.adapter.requests.length;
    for (var i = 0; i < 5; i++) {
      await aMinute(t);
    }
    expect(app.adapter.requests.skip(before).map((o) => o.path), [
      for (var i = 0; i < 5; i++) _unread,
    ]);
  });

  testWidgets('the bell counts it, and nothing pops up', (t) async {
    await open(t, Routes.studentHome);
    expect(find.bySemanticsLabel('Notifications, 1 unread'), findsNothing);
    mark = 'two';
    unread = 1;
    await aMinute(t);
    expect(find.bySemanticsLabel('Notifications, 1 unread'), findsOneWidget);
  });

  testWidgets('news before the first look, on a screen with no bell, is not '
      'missed', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson));
    final before = asked(app, '$_api/lessons/$_lesson');
    mark = 'two';
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), before + 1);
  });

  testWidgets('asks nothing while the tab is out of view, and reads once on '
      'coming back', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson));
    await away(t);
    final before = app.adapter.requests.length;
    final screen = asked(app, '$_api/lessons/$_lesson');
    mark = 'two';
    await aMinute(t);
    await aMinute(t);
    expect(app.adapter.requests.length, before);

    await back(t);
    expect(asked(app, '$_api/lessons/$_lesson'), screen + 1);
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), screen + 1);
  });

  testWidgets('coming back with no connection reads the news once there is '
      'one', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson));
    await away(t);
    mark = null;
    await back(t);
    final screen = asked(app, '$_api/lessons/$_lesson');
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), screen);
    mark = 'two';
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), screen + 1);
  });

  testWidgets('a new chat message changes the Messages number within a minute, '
      'and reads no screen again', (t) async {
    final app = await open(t, Routes.studentHome);
    expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
    messages = 3;
    final before = app.adapter.requests.length;
    await aMinute(t);
    expect(find.bySemanticsLabel('Messages, 3 unread'), findsOneWidget);
    expect(app.adapter.requests.skip(before).map((r) => r.path), [_unread]);
  });

  testWidgets('the open Messages list follows a new message', (t) async {
    final app = await open(t, Routes.studentMessages);
    final before = asked(app, '$_api/chats');
    expect(before, 1);
    await aMinute(t);
    expect(asked(app, '$_api/chats'), before);
    messages = 3;
    await aMinute(t);
    expect(asked(app, '$_api/chats'), before + 1);
  });

  testWidgets('news already heard of waits for a connection too', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson));
    final before = asked(app, '$_api/lessons/$_lesson');
    mark = 'two';
    // As the bell does when a Home opens.
    unawaited(app.container.read(unreadNoticesProvider.notifier).refresh());
    await t.pumpAndSettle();
    mark = null;
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), before);
    mark = 'two';
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), before + 1);
  });

  testWidgets('a phone, which has push, does not ask', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson), web: false);
    final before = app.adapter.requests.length;
    await aMinute(t);
    expect(app.adapter.requests.length, before);
  });

  testWidgets('signed out, it does not ask', (t) async {
    final app = await open(t, Routes.studentLesson(_lesson));
    // Not waited for: its request is answered by the pump.
    unawaited(app.container.read(sessionControllerProvider.notifier).signOut());
    await t.pumpAndSettle();
    final before = asked(app, _unread);
    await aMinute(t);
    expect(asked(app, _unread), before);
  });

  testWidgets('a server that sends no mark works as before', (t) async {
    mark = '';
    final app = await open(t, Routes.studentLesson(_lesson));
    final before = asked(app, '$_api/lessons/$_lesson');
    await aMinute(t);
    await aMinute(t);
    expect(asked(app, '$_api/lessons/$_lesson'), before);
    expect(t.takeException(), isNull);
  });
}
