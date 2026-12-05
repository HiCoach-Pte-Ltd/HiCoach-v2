import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/tab_bar.dart';

import '../../support/pump.dart';

void main() {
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

  testWidgets('unread badge sits on Messages and is read out', (t) async {
    await t.pumpWidget(
      wrap(HcTabBar(currentIndex: 0, onSelected: (_) {}, unreadMessages: 3)),
    );
    expect(find.text('3'), findsOneWidget);
    expect(find.bySemanticsLabel('Messages, 3 unread'), findsOneWidget);
  });

  testWidgets('no badge at zero', (t) async {
    await t.pumpWidget(wrap(HcTabBar(currentIndex: 0, onSelected: (_) {})));
    expect(find.text('0'), findsNothing);
  });
}
