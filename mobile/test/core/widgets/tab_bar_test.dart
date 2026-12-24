import 'dart:ui' show Tristate;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Size, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/tab_bar.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart'
    show
        MaterialApp,
        MediaQuery,
        MediaQueryData,
        Scaffold,
        SizedBox,
        TextScaler;

import '../../support/pump.dart';

void main() {
  testWidgets('in a Scaffold bottom slot it is bar height, not the screen', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildHiCoachTheme(),
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: HcTabBar(currentIndex: 0, onSelected: (_) {}),
        ),
      ),
    );
    expect(t.getSize(find.byType(HcTabBar)).height, lessThan(120));
  });

  testWidgets('five tabs in the fixed order', (t) async {
    await t.pumpWidget(wrap(HcTabBar(currentIndex: 0, onSelected: (_) {})));
    final labels = ['Home', 'Schedule', 'Students', 'Messages', 'Wallet'];
    for (final l in labels) {
      expect(find.text(l), findsOneWidget);
    }
    final xs = [for (final l in labels) t.getTopLeft(find.text(l)).dx];
    expect([...xs]..sort(), xs);
  });

  testWidgets('tapping a tab reports its index', (t) async {
    int? picked;
    await t.pumpWidget(
      wrap(HcTabBar(currentIndex: 0, onSelected: (i) => picked = i)),
    );
    await t.tap(find.text('Schedule'));
    expect(picked, 1);
  });

  testWidgets('current tab is marked selected for screen readers', (t) async {
    await t.pumpWidget(wrap(HcTabBar(currentIndex: 1, onSelected: (_) {})));
    Tristate selected(String label) =>
        t.getSemantics(find.bySemanticsLabel(label)).flagsCollection.isSelected;
    expect(selected('Schedule'), Tristate.isTrue);
    expect(selected('Home'), Tristate.isFalse);
  });

  // A browser moves its own focus, and so tells a screen reader, only to a
  // node that says it has the focus.
  testWidgets('Tab lands on each tab for a screen reader too', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      wrap(HcTabBar(currentIndex: 0, requestsWaiting: 4, onSelected: (_) {})),
    );
    for (final name in ['Home', RegExp('^Schedule, 4 '), 'Students']) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(
        find.semantics.byLabel(name),
        isSemantics(isButton: true, isFocusable: true, isFocused: true),
      );
    }
    handle.dispose();
  });

  // Seen on Android, 23 Dec 2026: at 200% the number covered its icon.
  testWidgets('the number on a tab grows no more than the labels', (t) async {
    Future<double> height(double scale) async {
      await t.pumpWidget(
        wrap(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: HcTabBar(
              currentIndex: 0,
              requestsWaiting: 4,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      return t.getSize(find.byKey(const ValueKey('hc-tab-badge'))).height;
    }

    expect(await height(2), await height(1.2));
  });

  testWidgets('one request waiting is read out as one', (t) async {
    final handle = t.ensureSemantics();
    for (final (count, said) in [
      (1, 'Schedule, 1 request waiting'),
      (2, 'Schedule, 2 requests waiting'),
    ]) {
      await t.pumpWidget(
        wrap(
          HcTabBar(currentIndex: 0, onSelected: (_) {}, requestsWaiting: count),
        ),
      );
      expect(find.bySemanticsLabel(said), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('unread badge sits on Messages and is read out', (t) async {
    await t.pumpWidget(
      wrap(HcTabBar(currentIndex: 0, onSelected: (_) {}, unreadMessages: 3)),
    );
    expect(find.text('3'), findsOneWidget);
    expect(find.bySemanticsLabel('Messages, 3 unread'), findsOneWidget);
  });

  // The badge filled the whole tab's width on a phone (7 Dec 2026).
  testWidgets('a badge is a small pill, not the width of the tab', (t) async {
    await t.pumpWidget(
      wrap(
        HcTabBar(
          currentIndex: 0,
          onSelected: (_) {},
          requestsWaiting: 3,
          unreadMessages: 12,
        ),
      ),
    );
    for (final badge in find.byKey(const ValueKey('hc-tab-badge')).evaluate()) {
      expect(badge.size!.width, lessThan(40));
    }
    expect(find.byKey(const ValueKey('hc-tab-badge')), findsNWidgets(2));
  });

  // Coach screens audit, finding 21: on the bar's top edge it read as a line
  // under whatever scrolled behind the bar.
  testWidgets('the current-tab bar is inside the tab bar, under its label', (
    t,
  ) async {
    await t.pumpWidget(wrap(HcTabBar(currentIndex: 1, onSelected: (_) {})));
    final mark = t.getRect(find.byKey(const ValueKey('hc-tab-indicator')));
    final bar = t.getRect(find.byType(HcTabBar));
    expect(mark.top, greaterThan(t.getRect(find.text('Schedule')).bottom));
    expect(mark.bottom, lessThan(bar.bottom - 4));
  });

  testWidgets('the current-tab bar, the icon and the label share one centre', (
    t,
  ) async {
    t.view.physicalSize = const Size(480, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (var i = 0; i < 5; i++) {
      await t.pumpWidget(
        wrap(HcTabBar(currentIndex: i, onSelected: (_) {}, requestsWaiting: 4)),
      );
      final bar = t.getCenter(find.byKey(const ValueKey('hc-tab-indicator')));
      final label = ['Home', 'Schedule', 'Students', 'Messages', 'Wallet'][i];
      expect(t.getCenter(find.text(label)).dx, closeTo(bar.dx, 0.5));
      final icon = [
        Symbols.home_rounded,
        Symbols.calendar_today_rounded,
        Symbols.group_rounded,
        Symbols.chat_bubble_rounded,
        Symbols.account_balance_wallet_rounded,
      ][i];
      expect(t.getCenter(find.byIcon(icon)).dx, closeTo(bar.dx, 0.5));
    }
    // The badge sits at the Schedule icon's top right.
    final icon = t.getRect(find.byIcon(Symbols.calendar_today_rounded));
    final badge = t.getRect(find.byKey(const ValueKey('hc-tab-badge')));
    expect(badge.center.dx, greaterThan(icon.center.dx));
    expect(badge.left, lessThan(icon.right));
  });

  testWidgets('no badge at zero', (t) async {
    await t.pumpWidget(wrap(HcTabBar(currentIndex: 0, onSelected: (_) {})));
    expect(find.text('0'), findsNothing);
  });

  testWidgets('Schedule shows the requests waiting badge and label', (t) async {
    await t.pumpWidget(
      wrap(
        HcTabBar(
          currentIndex: 0,
          onSelected: (_) {},
          requestsWaiting: 4,
          unreadMessages: 2,
        ),
      ),
    );
    expect(find.text('4'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Schedule, 4 requests waiting'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
  });

  testWidgets('tab, badge and current-tab bar sizes follow the component', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(HcTabBar(currentIndex: 1, onSelected: (_) {}, requestsWaiting: 4)),
    );
    expect(
      t.getSize(find.byKey(const ValueKey('hc-tab-badge'))).width,
      greaterThanOrEqualTo(20),
    );
    expect(
      t.getSize(find.byKey(const ValueKey('hc-tab-badge'))).height,
      greaterThanOrEqualTo(20),
    );
    expect(
      t.getSize(find.byKey(const ValueKey('hc-tab-indicator'))),
      const Size(28, 3),
    );
    expect(
      t.getSize(find.bySemanticsLabel('Home')).height,
      greaterThanOrEqualTo(52),
    );
  });
}
