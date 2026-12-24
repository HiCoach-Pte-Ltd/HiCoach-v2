import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet;

import 'fake_api.dart';

/// Taps [send] in the open sheet, closes the sheet by hand (a tap outside)
/// while the call is on its way, and only then lets the answer come.
Future<void> closeSheetBeforeAnswer(
  WidgetTester t,
  TestApp app,
  Finder send,
) async {
  final gate = Completer<void>();
  app.adapter.hold = gate.future;
  await t.tap(send);
  await t.pump();
  await t.tapAt(const Offset(195, 20));
  await t.pumpAndSettle();
  expect(find.byType(BottomSheet), findsNothing);
  app.adapter.hold = null;
  gate.complete();
  // The answer is read before anything on the page asks for a frame.
  await t.pump(const Duration(milliseconds: 100));
  await t.pumpAndSettle();
}
