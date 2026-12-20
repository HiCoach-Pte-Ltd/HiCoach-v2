import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, Size;

import 'package:hi_coach/app/router.dart';

import '../../support/fake_api.dart';
import '../../support/parse_example.dart';
import '../../support/word_split.dart';
import '../insights/earnings_screen_test.dart' show earningsApp;
import '../students/students_screen_test.dart' show loadAppFonts, openStudents;
import '../schedule/schedule_support.dart' show openSchedule, scheduleApp;
import 'home_screen_test.dart' show appWith, home;

/// A coach whose Messages tab lists the example's chats.
TestApp messagesApp() => TestApp(
  token: 'tok',
  now: DateTime.utc(2026, 12, 12, 0, 45),
  reply: (o) => switch (o.path) {
    '/api/v1/me' => jsonReply(200, {'user': userJson()}),
    '/api/v1/coach/home' => jsonReply(200, home()),
    '/api/v1/coach/conversations' => jsonReply(
      200,
      readExample('coach_conversations'),
    ),
    _ => errorReply(404, 'not_found'),
  },
);

Future<void> openMessages(WidgetTester t) async {
  await messagesApp().pump(t);
  await t.tap(find.text('Messages').last);
  await t.pumpAndSettle();
}

/// The coach's Home, Schedule and Messages with the phone's text set to 200%: nothing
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

    testAt('Messages fits', phone, 2, (t) async {
      await openMessages(t);
      expect(find.text('New message'), findsOneWidget);
    });

    testAt('Schedule fits', phone, 2, (t) async {
      await openSchedule(t, scheduleApp());
      expect(find.text('Schedule'), findsWidgets);
    });
  }

  // With the app's own fonts, so a word's width is the real one.
  for (final phone in phones) {
    for (final (name, open) in [
      ('Home', (WidgetTester t) => _go(t, Routes.home)),
      ('Wallet', (WidgetTester t) => _go(t, Routes.wallet)),
      ('Schedule', (WidgetTester t) => openSchedule(t, scheduleApp())),
      ('Messages', openMessages),
      (
        'Requests',
        (WidgetTester t) async {
          final app = scheduleApp();
          await app.pump(t);
          app.container.read(routerProvider).go(Routes.scheduleRequests);
          await t.pumpAndSettle();
          await t.scrollUntilVisible(
            find.text('Decline').first,
            300,
            scrollable: find.byType(Scrollable).last,
          );
        },
      ),
      ('Earnings', (WidgetTester t) => _go(t, Routes.earnings)),
      ('Stats', (WidgetTester t) => _go(t, Routes.stats)),
      ('Students', (WidgetTester t) => openStudents(t)),
    ]) {
      testAt('$name breaks no word in the middle', phone, 2, (t) async {
        await t.runAsync(loadAppFonts);
        await open(t);
        expect(splitWords(t), isEmpty);
      });
    }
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

  for (final text in [1.0, 2.0]) {
    testAt('New message beside or under the title', phones.first, text, (
      t,
    ) async {
      await openMessages(t);
      final title = t.getRect(find.text('Messages').first);
      final button = t.getRect(find.text('New message'));
      if (text == 1) {
        expect(button.left, greaterThan(title.right));
      } else {
        expect(button.top, greaterThanOrEqualTo(title.bottom));
      }
    });
  }
}

/// The coach's app (with the Wallet's figures) opened at [route].
Future<void> _go(WidgetTester t, String route) async {
  final app = earningsApp();
  await app.pump(t);
  app.container.read(routerProvider).go(route);
  await t.pumpAndSettle();
}
