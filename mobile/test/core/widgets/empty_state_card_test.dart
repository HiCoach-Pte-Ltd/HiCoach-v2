import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/empty_state_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/home/large_text_test.dart' show testAt;
import '../../features/students/students_screen_test.dart' show loadAppFonts;
import '../../support/pump.dart';

void main() {
  // Seen on Notifications (23 Dec 2026): "No notifica / tions in the".
  testAt('a long word stays whole', const Size(320, 568), 2, (t) async {
    await t.runAsync(loadAppFonts);
    const title = 'No notifications in the last 90 days';
    await t.pumpWidget(
      wrap(
        const Padding(
          padding: EdgeInsets.all(20),
          child: HcEmptyStateCard(title: title, text: 'Changes show here.'),
        ),
      ),
    );
    final words = t.renderObject<RenderParagraph>(
      find.descendant(of: find.text(title), matching: find.byType(RichText)),
    );
    final lines = words
        .getBoxesForSelection(
          TextSelection(
            baseOffset: title.indexOf('notifications'),
            extentOffset: title.indexOf(' in the'),
          ),
        )
        .map((box) => box.top)
        .toSet();
    expect(lines, hasLength(1));
  });
}
