import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/holiday/date_range_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump.dart';
import '../students/students_screen_test.dart' show loadAppFonts;

void main() {
  testWidgets("the days are one size and keep apart at 320 px and 2x text", (
    t,
  ) async {
    await t.runAsync(loadAppFonts);
    await t.pumpWidget(
      wrap(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(
              width: 280,
              child: DateRangeGrid(
                month: DateTime.utc(2027),
                today: DateTime.utc(2027, 1, 19),
                from: null,
                to: null,
                onMonth: (_) {},
                onPick: (_) {},
                unavailable: (_) => null,
              ),
            ),
          ),
        ),
      ),
    );
    final days = [for (var d = 25; d <= 31; d++) t.getRect(find.text('$d'))];
    for (var i = 1; i < days.length; i++) {
      expect(days[i].left - days[i - 1].right, greaterThan(6));
    }
    expect({for (final r in days) r.height.round()}, hasLength(1));
  });
}
