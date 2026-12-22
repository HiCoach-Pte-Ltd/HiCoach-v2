import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/milestone_row.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('every row of a list starts at the left edge, short or long', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildHiCoachTheme(),
        home: const Scaffold(
          body: HcList(children: [Text('Short'), Text('A longer row')]),
        ),
      ),
    );
    final left = t.getTopLeft(find.byType(HcList)).dx;
    expect(t.getTopLeft(find.text('Short')).dx, left);
    expect(t.getTopLeft(find.text('A longer row')).dx, left);
  });
}
