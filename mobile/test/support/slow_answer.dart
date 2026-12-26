import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/auth/session_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';

/// Holds every answer from here until the returned call: a slow server.
void Function() slow(TestApp app) {
  final gate = Completer<void>();
  app.adapter.hold = gate.future;
  return () {
    app.adapter.hold = null;
    gate.complete();
  };
}

/// Presses [button], which sends something over a slow network, runs [leave]
/// (the page or sheet goes) and then lets the answers through. Nothing may
/// break on the way.
Future<void> answeredAfter(
  WidgetTester t,
  TestApp app,
  Finder button,
  Future<void> Function() leave,
) async {
  await t.ensureVisible(button);
  await t.pump();
  final answer = slow(app);
  await t.tap(button);
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
  await leave();
  answer();
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

/// Signs out while an answer is held and, with [another], signs in another
/// coach, whose own answers come at once.
Future<void> changeSignIn(
  WidgetTester t,
  TestApp app, {
  required bool another,
}) async {
  final reply = app.adapter.reply;
  app.adapter
    ..hold = null
    ..reply = (o) => (o.method, o.path) == ('POST', '/api/v1/sessions')
        ? jsonReply(201, {
            'token': 'another',
            'user': {...userJson(), 'id': 'another', 'name': 'Ben Ong'},
          })
        : reply(o);
  final session = app.container.read(sessionControllerProvider.notifier);
  unawaited(session.signOut());
  await t.pumpAndSettle();
  if (another) {
    unawaited(session.signInWithEmail('ben@example.sg', 'a password'));
    await t.pumpAndSettle();
  }
  final now = app.container.read(sessionControllerProvider);
  expect(now is SignedIn ? now.user.id : null, another ? 'another' : null);
}

/// Goes to another page, as a tab or a notice does.
Future<void> goTo(WidgetTester t, TestApp app, String route) async {
  app.container.read(routerProvider).go(route);
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Closes the sheet by a tap above it. Only starts it: the answer can land
/// while the sheet is still sliding away.
Future<void> startClosingSheet(WidgetTester t) async {
  await t.tapAt(const Offset(195, 20));
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

/// Closes the sheet by a tap above it, and waits until it is gone.
Future<void> closeSheet(WidgetTester t) async {
  await startClosingSheet(t);
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(find.byType(BottomSheet), findsNothing);
}
