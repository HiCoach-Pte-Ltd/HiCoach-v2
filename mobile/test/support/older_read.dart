import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Offset;

import 'fake_api.dart';

/// The app goes to the background and comes back, which reads every open
/// screen again.
void awayAndBack(WidgetTester t) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    t.binding.handleAppLifecycleStateChanged(state);
  }
}

/// The screen is read again from [path] on a slow signal, with the state from
/// before. Meanwhile the coach makes a change ([press]), which is answered at
/// once and [shows]. When the older read lands, the change must stay.
/// [after]: what the server reads from then on. With [pull] the screen is
/// pulled down there in place of coming back to the app.
Future<void> olderReadLands(
  WidgetTester t,
  TestApp app, {
  required String path,
  required Object? after,
  required Future<void> Function() press,
  required void Function() shows,
  Finder? pull,
}) async {
  // The wheel of a pull-down turns until the late answer: it never settles.
  Future<void> rest() async {
    if (pull == null) {
      await t.pumpAndSettle();
      return;
    }
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  final reply = app.adapter.reply;
  final late = Completer<void>();
  var changed = false;
  var older = 0;
  app.adapter.reply = (o) {
    if (o.method != 'GET') {
      // Coming back tells the server about this phone, too.
      if (o.path != '/api/v1/devices') changed = true;
      return reply(o);
    }
    if (o.path != path) return reply(o);
    if (changed) return jsonReply(200, after);
    older++;
    final before = reply(o);
    return late.future.then((_) => before);
  };
  if (pull == null) {
    awayAndBack(t);
    await t.pump();
  } else {
    await t.fling(pull, const Offset(0, 900), 1500);
    await rest();
  }
  await press();
  await rest();
  expect((older, changed), (1, true));
  shows();
  late.complete();
  await t.pumpAndSettle();
  shows();
  expect(t.takeException(), isNull);
}
