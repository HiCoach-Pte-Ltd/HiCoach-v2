import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/focus_ring.dart';
import '../../support/parse_example.dart';
import 'home_screen_test.dart' show appWith, home;

void main() {
  // Coach screens audit, finding 8: on a computer Tab went from the lesson card
  // to the leaderboard to the chart, then back up to the left column.
  testWidgets('on a computer Tab finishes the left column before the right', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    await appWith(home(), requests: requests).pump(t);
    await t.pumpAndSettle();

    final leftEdge = t.getTopLeft(find.byType(HcLessonCard).first).dx;
    final rightEdge = t.getTopLeft(find.text('Your earnings')).dx;
    // Below the greeting and its bell, where the two columns start.
    final columnsTop = t.getBottomLeft(find.textContaining('Morning')).dy;

    // Tab once round the page, noting which column each stop is in.
    final columns = <String>[];
    Rect? first;
    for (var i = 0; i < 40; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final rect = FocusManager.instance.primaryFocus!.rect;
      if (rect == first) break;
      first ??= rect;
      if (rect.top < columnsTop || rect.left < leftEdge - 1) continue;
      if (rect.left >= rightEdge - 1) {
        columns.add('right');
      } else if (rect.right < rightEdge) {
        columns.add('left');
      }
    }
    expect(columns, contains('left'));
    expect(columns, contains('right'));
    expect(
      columns.lastIndexOf('left'),
      lessThan(columns.indexOf('right')),
      reason: '$columns',
    );
  });

  testWidgets('on a tablet on its side Home is read again when pulled down', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = appWith(home());
    await app.pump(t);
    await t.pumpAndSettle();
    const path = '/api/v1/coach/home';
    final before = app.requestsTo('GET', path).length;
    await t.fling(find.text('Your earnings'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(app.requestsTo('GET', path), hasLength(before + 1));
  });

  // The same finding: some presses showed no ring anywhere on screen, because
  // Tab had gone back to things scrolled out of sight, and the menu beside the
  // screen was never reached at all.
  testWidgets('on a computer Tab reaches the menu and everything on Home, '
      'each in sight with the ring', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final requests = readExample('coach_requests') as Map<String, dynamic>;
    await appWith(home(), requests: requests).pump(t);
    await t.pumpAndSettle();

    final seen = <String>[];
    FocusNode? first;
    for (var i = 0; i < 40; i++) {
      final focused = await pressTab(t);
      if (focused == first) break;
      first ??= focused;
      final words = focusedWords();
      seen.add(words);
      final box = focused.rect;
      expect(
        box.overlaps(const Rect.fromLTWH(0, 1, 1280, 798)) &&
            (box.height > 798 || (box.top >= 0 && box.bottom <= 800)),
        isTrue,
        reason: '"$words" is out of sight at $box',
      );
      expect(await wearsFocusRing(t), isTrue, reason: 'no ring on "$words"');
    }
    for (final item in [
      'Home',
      'Schedule',
      'Students',
      'Messages',
      'Wallet',
      'New lesson',
      'Invite students',
      'Profile and settings',
      'Withdraw',
      'All time',
    ]) {
      expect(
        seen.where((words) => words == item || words.startsWith('$item ')),
        hasLength(1),
        reason: '$item in $seen',
      );
    }

    // And backwards, from the top of the screen to the end of the menu.
    while (FocusManager.instance.primaryFocus != first) {
      await pressTab(t);
    }
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await pressTab(t);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(focusedWords(), 'Profile and settings');
  });

  testWidgets('on a phone with a keyboard everything in the header has the '
      'ring', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await appWith(home()).pump(t);
    await t.pumpAndSettle();
    for (final what in ['the profile', 'the bell', 'New lesson', 'Invite']) {
      await pressTab(t);
      expect(await wearsFocusRing(t), isTrue, reason: 'no ring on $what');
    }
    expect(focusedWords(), 'Invite');
  });
}
