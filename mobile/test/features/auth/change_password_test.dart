import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:material_ui/material_ui.dart' show Size, TextField, ValueKey;

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';

const _path = '/api/v1/me/password';

/// Someone signed in on [side]; POST /me/password answers [change].
TestApp passwordApp({
  String side = 'coach',
  bool hasPassword = true,
  ResponseBody Function()? change,
}) => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) => switch ((o.method, o.path)) {
    ('GET', '/api/v1/me') => jsonReply(200, {
      'user': userJson(sides: [side], hasPassword: hasPassword),
    }),
    ('POST', _path) =>
      change?.call() ?? jsonReply(200, {'user': userJson(hasPassword: true)}),
    ('GET', '/api/v1/coach/settings') => jsonReply(
      200,
      readExample('coach_settings'),
    ),
    ('GET', '/api/v1/student/account') => jsonReply(
      200,
      readExample('student_account'),
    ),
    _ => errorReply(404, 'not_found'),
  },
);

ResponseBody _refusal(String code, String message) => jsonReply(422, {
  'error': {'code': code, 'message': message},
});

void testPhone(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await body(t);
  });
}

Future<void> _open(WidgetTester t, TestApp app, String at) async {
  await app.pump(t);
  app.container.read(routerProvider).go(at);
  await t.pumpAndSettle();
}

Future<void> _change(WidgetTester t, String current, String password) async {
  await t.enterText(find.byType(TextField).first, current);
  await t.enterText(find.byType(TextField).last, password);
  await t.tap(find.text('Change password').last);
  await t.pumpAndSettle();
}

void main() {
  for (final (side, at, row) in [
    ('coach', Routes.settings, 'settings-password'),
    ('student', Routes.studentAccount, 'account-password'),
  ]) {
    testPhone(
      'a $side changes it from the row, goes back and stays signed in',
      (t) async {
        final app = passwordApp(side: side);
        await _open(t, app, at);
        await t.tap(find.byKey(ValueKey(row)));
        await t.pumpAndSettle();
        expect(
          find.textContaining('Your other phones and browsers'),
          findsOneWidget,
        );
        await _change(t, 'the-old-one', 'a-new-long-one');
        expect(app.requestsTo('POST', _path).single.data, {
          'current_password': 'the-old-one',
          'password': 'a-new-long-one',
        });
        expect(find.text('Password changed'), findsOneWidget);
        expect(app.container.read(routerProvider).state.uri.path, at);
        expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
      },
    );

    testPhone('a $side with Google or Apple only has no row', (t) async {
      await _open(t, passwordApp(side: side, hasPassword: false), at);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byKey(ValueKey(row)), findsNothing);
    });
  }

  testPhone('Change password tapped twice is sent once', (t) async {
    final app = passwordApp(side: 'student');
    await _open(t, app, Routes.studentPassword);
    await t.enterText(find.byType(TextField).first, 'the-old-one');
    await t.enterText(find.byType(TextField).last, 'a-new-long-one');
    final answer = Completer<void>();
    app.adapter.hold = answer.future;
    for (var tap = 0; tap < 2; tap++) {
      await t.tap(find.text('Change password').last, warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
    }
    app.adapter.hold = null;
    answer.complete();
    await t.pumpAndSettle();
    expect(app.requestsTo('POST', _path), hasLength(1));
    expect(find.text('Password changed'), findsOneWidget);
    expect(
      app.container.read(routerProvider).state.uri.path,
      Routes.studentAccount,
    );
  });

  testPhone('a refusal shows under its own box, and typing takes it away', (
    t,
  ) async {
    var answer = _refusal('wrong_password', 'Not that one.');
    final app = passwordApp(change: () => answer);
    await _open(t, app, Routes.settingsPassword);

    await _change(t, '', '');
    expect(find.text('Type your current password.'), findsOneWidget);
    expect(find.text('Type a new password.'), findsOneWidget);
    expect(app.requestsTo('POST', _path), isEmpty);

    String? errorOf(Finder box) =>
        t.widget<TextField>(box).decoration!.errorText;
    await _change(t, 'wrong', 'a-new-long-one');
    expect(errorOf(find.byType(TextField).first), 'Not that one.');
    expect(errorOf(find.byType(TextField).last), isNull);

    answer = _refusal('invalid_password', 'Too short.');
    await _change(t, 'the-old-one', 'short');
    expect(errorOf(find.byType(TextField).first), isNull);
    expect(errorOf(find.byType(TextField).last), 'Too short.');
    // Still signed in: nothing changed.
    expect(app.container.read(sessionControllerProvider), isA<SignedIn>());
  });
}
