import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../schedule/schedule_support.dart' show openSchedule, scheduleApp;
import 'home_screen_test.dart' show appWith, home;

/// The coach's Home and Schedule with the phone's text set to 200%: nothing
/// runs past the screen's edge (a Flutter overflow fails the test), on a
/// 390 by 844 phone and a small 320 by 640 one.

const phones = [Size(390, 844), Size(320, 640)];

void testAt(
  String name,
  Size phone,
  double text,
  Future<void> Function(WidgetTester t) body,
) {
  testWidgets('$name, ${phone.width.toInt()} wide, text at ${text * 100}%', (
    t,
  ) async {
    t.view.physicalSize = phone;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await body(t);
  });
}

void main() {
  for (final phone in phones) {
    testAt('Home fits, the wallet under the month', phone, 2, (t) async {
      await appWith(home({'money.wallet_cents': 52000})).pump(t);
      final month = t.getTopLeft(find.text('Month to date'));
      final wallet = t.getTopLeft(find.text('Wallet').first);
      expect(wallet.dy, greaterThan(month.dy));
      expect(wallet.dx, month.dx);
    });

    testAt('Schedule fits', phone, 2, (t) async {
      await openSchedule(t, scheduleApp());
      expect(find.text('Schedule'), findsWidgets);
    });
  }

  testAt('at normal size the wallet sits beside the month', phones.first, 1, (
    t,
  ) async {
    await appWith(home()).pump(t);
    final month = t.getTopLeft(find.text('Month to date'));
    final wallet = t.getTopLeft(find.text('Wallet').first);
    expect(wallet.dy, month.dy);
    expect(wallet.dx, greaterThan(month.dx));
  });
}
