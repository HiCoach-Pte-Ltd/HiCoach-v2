import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/milestone_row.dart';

import 'schedule_support.dart';

// Audit 002, finding 2: on Schedule, the holiday row (Paper 2, like the page)
// covered the rounded corners of its card's border, so the card looked torn.
void main() {
  testPhone('a holiday as the last row keeps its card corners', (t) async {
    await openSchedule(t, scheduleApp());
    // "Mon 21 – Sun 27 Dec" ends with the holiday.
    final card = find.ancestor(
      of: find.text('Holiday · Thu 24 – Sun 27 Dec'),
      matching: find.byType(HcList),
    );
    final rect = t.getRect(card);
    final element = card.evaluate().single;
    var boundary = element.renderObject!;
    while (boundary is! RenderRepaintBoundary) {
      boundary = boundary.parent!;
    }
    final origin = boundary.localToGlobal(Offset.zero);
    // The middle of the bottom-left curve (radius 20: about 6px in from each
    // edge) must show the border, darker than the Paper 2 around it.
    final darkest = await t.runAsync(() async {
      final image = await captureImage(element);
      final bytes = (await image.toByteData())!;
      final left = (rect.left - origin.dx).round();
      final bottom = (rect.bottom - origin.dy).round();
      var best = 255;
      for (var y = bottom - 10; y < bottom - 2; y++) {
        for (var x = left + 2; x < left + 10; x++) {
          final at = (y * image.width + x) * 4;
          // Outside the card's corner the capture is see-through: skip it.
          if (bytes.getUint8(at + 3) < 250) continue;
          final green = bytes.getUint8(at + 1);
          if (green < best) best = green;
        }
      }
      image.dispose();
      return best;
    });
    // Paper 2 is #EEF3F0 (green 243), Line is #DDE6E1 (green 230).
    expect(darkest, lessThan(237));
  });
}
