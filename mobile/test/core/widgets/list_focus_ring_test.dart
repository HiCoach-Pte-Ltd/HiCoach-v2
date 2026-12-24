import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/list_row.dart';
import 'package:hi_coach/core/widgets/milestone_row.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';

// Seen on "Your rate" (23 Dec 2026): the list cut the square ring at its round
// corners, and drew its own edge over half of what was left.
void main() {
  testWidgets('the focus ring follows the round corners of its list', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        HcList(
          children: [
            for (final name in ['First', 'Second', 'Last'])
              HcListRow(icon: Icons.sell, title: name, onTap: () {}),
          ],
        ),
      ),
    );
    final green = t.element(find.byType(HcList)).colors.emerald700;
    const round = Radius.circular(HiCoachShape.radiusLg);
    for (final (name, corners) in [
      ('First', const BorderRadius.vertical(top: round)),
      ('Second', BorderRadius.zero),
      ('Last', const BorderRadius.vertical(bottom: round)),
    ]) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      final row = find.widgetWithText(HcListRow, name);
      final box = Offset.zero & t.getSize(row);
      final ring = corners.toRRect(box);
      expect(
        row,
        corners == BorderRadius.zero
            ? (paints
                ..rect(rect: box)
                ..rect(rect: box.deflate(2), color: green, strokeWidth: 2))
            : (paints..drrect(
                outer: ring.deflate(1),
                inner: ring.deflate(3),
                color: green,
              )),
        reason: name,
      );
    }
  });
}
