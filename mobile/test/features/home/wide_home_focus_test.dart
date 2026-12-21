import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/lesson_card.dart';
import 'package:material_ui/material_ui.dart';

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
}
