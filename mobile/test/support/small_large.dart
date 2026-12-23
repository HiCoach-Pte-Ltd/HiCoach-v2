import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// Turns the phone into a small one (320 by 640) with text at 200%, with the
/// page or sheet still open. Nothing may be cut off there.
Future<void> smallPhoneLargeText(WidgetTester t) async {
  t.view.physicalSize = const Size(320, 640);
  t.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}
