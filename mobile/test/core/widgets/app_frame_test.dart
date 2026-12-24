import 'dart:async';

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/router.dart';
import 'package:hi_coach/core/widgets/app_frame.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/core/widgets/side_menu.dart';
import 'package:material_ui/material_ui.dart'
    show
        Focus,
        FilledButton,
        ModalRoute,
        Offset,
        Text,
        showModalBottomSheet,
        OutlinedButton,
        Size,
        TextField,
        ValueKey;

import '../../features/home/home_screen_test.dart'
    show appWith, home, requestsExample;
import '../../features/schedule/schedule_support.dart' show scheduleApp;
import '../../support/fake_api.dart';
import '../../support/focus_ring.dart';
import '../../support/parse_example.dart';

/// A window [width] wide, as on a computer.
Future<void> window(WidgetTester t, double width) async {
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  group('on a computer (1280 wide)', () {
    testWidgets('the side menu replaces the bottom tabs', (t) async {
      final handle = t.ensureSemantics();
      await window(t, 1280);
      await appWith(home(), requests: requestsExample()).pump(t);
      for (var i = 0; i < 5; i++) {
        expect(find.byKey(ValueKey('side-menu-$i')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('hc-tab-badge')), findsNothing);
      expect(find.byKey(const ValueKey('hc-side-badge')), findsOneWidget);
      expect(find.bySemanticsLabel('Schedule, 4 requests waiting'), findsOne);
      handle.dispose();
    });

    testWidgets('Home puts lessons and money side by side', (t) async {
      await window(t, 1280);
      await appWith(home()).pump(t);
      expect(find.text('Morning, Daniel'), findsOneWidget);
      // Marcus is today's lesson, and 5th on the leaderboard beside it.
      final lesson = t.getTopLeft(find.text('Marcus Tan').first);
      final money = t.getTopLeft(find.text('Month to date'));
      expect(money.dx, greaterThan(lesson.dx + 300));
      expect((money.dy - lesson.dy).abs(), lessThan(120));
      // The tab screens use the whole width beside the menu.
      expect(
        t.getSize(find.byKey(const ValueKey('wide-main'))).width,
        1280 - 232,
      );
    });

    testWidgets('the menu opens Schedule', (t) async {
      await window(t, 1280);
      await appWith(home()).pump(t);
      await t.tap(find.byKey(const ValueKey('side-menu-1')));
      await t.pumpAndSettle();
      expect(find.text('Schedule'), findsNWidgets(2)); // menu and title
    });

    testWidgets('other screens sit beside the menu at a phone width', (
      t,
    ) async {
      await window(t, 1280);
      await appWith(home()).pump(t);
      await t.tap(find.text('Invite students'));
      await t.pumpAndSettle();
      expect(t.getSize(find.byKey(const ValueKey('wide-main'))).width, 560);
      expect(find.byKey(const ValueKey('side-menu-0')), findsOneWidget);
    });
  });

  testWidgets('a narrower window keeps the bottom tabs', (t) async {
    await window(t, 900);
    await appWith(home(), requests: requestsExample()).pump(t);
    expect(find.byKey(const ValueKey('side-menu-0')), findsNothing);
    expect(find.byKey(const ValueKey('hc-tab-badge')), findsOneWidget);
    // And New lesson at the top.
    expect(find.widgetWithText(FilledButton, 'New lesson'), findsOneWidget);
  });

  testWidgets('turning an iPad with words half typed keeps them', (t) async {
    t.view.padding = const FakeViewPadding(top: 24);
    await window(t, 820);
    final app = TestApp(
      token: 'tok',
      reply: (o) => switch (o.path) {
        '/api/v1/me' => jsonReply(200, {'user': userJson()}),
        '/api/v1/coach/promo_codes' => jsonReply(
          200,
          readExample('coach_promo_codes'),
        ),
        _ => errorReply(404, 'not_found'),
      },
    );
    await app.pump(t);
    app.container.read(routerProvider).go(Routes.settingsPromoCodeNew);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'HALFTYPED');
    await window(t, 1180);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('side-menu-0')), findsOneWidget);
    expect(find.text('HALFTYPED'), findsOneWidget);
    // The clock and the battery are light, over one dark strip.
    final clock = t.binding.renderViews.first.debugLayer!
        .find<SystemUiOverlayStyle>(const Offset(590, 5));
    expect(clock, lightStatusBar);
    expect(t.getTopLeft(find.byKey(const ValueKey('wide-main'))).dy, 24);
    await window(t, 820);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('side-menu-0')), findsNothing);
    expect(find.text('HALFTYPED'), findsOneWidget);
  });

  testWidgets('on a computer New lesson is in the menu alone', (t) async {
    await window(t, 1280);
    await appWith(home()).pump(t);
    expect(find.widgetWithText(FilledButton, 'New lesson'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Invite students'),
      findsOneWidget,
    );
    await t.tap(find.text('New lesson'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byKey(const ValueKey('wide-main'))).width, 560);
    expect(find.byKey(const ValueKey('side-menu-0')), findsOneWidget);
  });

  testWidgets('no menu item is lit while New lesson or Invite is open', (
    t,
  ) async {
    await window(t, 1280);
    await appWith(home()).pump(t);
    int? lit() => t.widget<HcSideMenu>(find.byType(HcSideMenu)).currentIndex;
    expect(lit(), 0);

    await t.tap(find.text('New lesson'));
    await t.pumpAndSettle();
    expect(lit(), isNull);

    await t.tap(find.text('Invite students'));
    await t.pumpAndSettle();
    expect(lit(), isNull);

    await t.tap(find.byKey(const ValueKey('side-menu-1')));
    await t.pumpAndSettle();
    expect(lit(), 1);
  });

  testWidgets('sign-in has no menu, even on a computer', (t) async {
    await window(t, 1280);
    await TestApp(reply: (_) => errorReply(401, 'unauthorized')).pump(t);
    expect(find.text('Your lessons.'), findsOneWidget);
    expect(find.byKey(const ValueKey('side-menu-0')), findsNothing);
  });

  // Someone moved from the old app without a name, a student or a coach.
  testWidgets('the questions after signing in have no menu', (t) async {
    await window(t, 1280);
    final user = userJson(whatsappNumber: null, nameNeeded: true);
    final app = TestApp(
      token: 'tok',
      reply: (o) => o.path == '/api/v1/me'
          ? jsonReply(200, {'user': user})
          : errorReply(404, 'not_found'),
    );
    await app.pump(t);
    expect(find.text('Your name'), findsOneWidget);
    expect(find.byKey(const ValueKey('side-menu-0')), findsNothing);
    expect(find.text('New lesson'), findsNothing);
  });

  test('screens belong to a menu item', () {
    expect(menuIndexFor(Uri.parse(Routes.home)), 0);
    expect(menuIndexFor(Uri.parse('/lessons/abc')), 1);
    expect(menuIndexFor(Uri.parse(Routes.groupClass('abc'))), 1);
    expect(menuIndexFor(Uri.parse('/holidays/x/dates')), 1);
    expect(menuIndexFor(Uri.parse(Routes.holiday)), 1);
    expect(menuIndexFor(Uri.parse(Routes.wallet)), 4);
    expect(menuIndexFor(Uri.parse(Routes.student('chloe'))), 2);
    expect(menuIndexFor(Uri.parse(Routes.inviteFrom(2))), 2);
    expect(menuIndexFor(Uri.parse('/somewhere')), isNull);
  });

  // First week in the browser, 24 Dec 2026.
  group('from the keyboard', () {
    testWidgets('Esc closes a sheet while the focus is on the menu', (t) async {
      await window(t, 1280);
      await appWith(home()).pump(t);
      final page = t.element(find.text('Morning, Daniel'));
      unawaited(
        showModalBottomSheet<void>(
          context: page,
          builder: (_) => const Text('A sheet'),
        ),
      );
      await t.pumpAndSettle();
      final menu = find.descendant(
        of: find.byKey(const ValueKey('side-menu-1')),
        matching: find.text('Schedule'),
      );
      Focus.of(t.element(menu)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('A sheet'), findsNothing);
    });

    // Schedule's grid gives way to a list once a page opens beside the menu.
    testWidgets('a page opened from Schedule has the focus, not Schedule '
        'under it', (t) async {
      await window(t, 1280);
      final app = scheduleApp();
      await app.pump(t);
      app.container.read(routerProvider).go(Routes.schedule);
      await t.pumpAndSettle();
      for (var i = 0; i < 80 && !focusedWords().startsWith('Sat 12'); i++) {
        await pressTab(t);
      }
      expect(focusedWords(), contains('Marcus'));
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        final on = await pressTab(t);
        expect(ModalRoute.of(on.context!)?.isCurrent, isNot(false));
      }
    });
  });
}
