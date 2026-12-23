import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/list_row.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/home/large_text_test.dart' show testAt;
import '../../features/students/students_screen_test.dart' show loadAppFonts;

Future<void> _pump(WidgetTester t) async {
  await t.runAsync(loadAppFonts);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(
            alignment: Alignment.topCenter,
            child: HcListRow(
              icon: Icons.account_balance,
              title: 'Bank account',
              sub: 'DBS account ending 6789',
              action: TextButton(onPressed: () {}, child: const Text('Change')),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  // Seen on the wallet (23 Dec 2026): beside "Change" the words were drawn
  // much smaller than the size asked for.
  testAt('a button goes under the words', const Size(320, 568), 2, (t) async {
    await _pump(t);
    final change = t.getTopLeft(find.byType(TextButton));
    expect(
      change.dy,
      greaterThanOrEqualTo(
        t.getBottomLeft(find.text('DBS account ending 6789')).dy,
      ),
    );
    for (final words in ['Bank account', 'DBS account ending 6789']) {
      expect(
        t.widget<Text>(find.text(words)).textScaler!.scale(10),
        moreOrLessEquals(20),
      );
    }
  });

  testAt('a button stays at the end', const Size(390, 844), 1, (t) async {
    await _pump(t);
    final row = t.getRect(find.byType(HcListRow));
    final button = t.getRect(find.byType(TextButton));
    expect(button.right, row.right - 16);
    expect(button.center.dy, moreOrLessEquals(row.center.dy, epsilon: 1));
  });
}
