import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/radio_row.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester t, {String? chosen, bool off = false}) =>
      t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => HcRadioList(
                label: 'Reason',
                children: [
                  for (final l in ['Weather', 'Other'])
                    HcRadioRow(
                      label: l,
                      selected: chosen == l,
                      onTap: off ? null : () => setState(() => chosen = l),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

  FontWeight? weight(WidgetTester t, String label) =>
      t.widget<Text>(find.text(label)).style?.fontWeight;

  testWidgets('the chosen row is semibold with a filled dot', (t) async {
    await pump(t, chosen: 'Weather');
    expect(weight(t, 'Weather'), FontWeight.w600);
    expect(weight(t, 'Other'), FontWeight.w400);
    await t.tap(find.text('Other'));
    await t.pump();
    expect(weight(t, 'Other'), FontWeight.w600);
    expect(weight(t, 'Weather'), FontWeight.w400);
  });

  testWidgets('rows are radio buttons, checked when chosen', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, chosen: 'Weather');
    final chosen = t.getSemantics(find.text('Weather'));
    expect(chosen.flagsCollection.isChecked.name, 'isTrue');
    expect(chosen.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(
      t.getSemantics(find.text('Other')).flagsCollection.isChecked.name,
      'isFalse',
    );
    handle.dispose();
  });

  testWidgets('a disabled row ignores taps', (t) async {
    await pump(t, off: true);
    await t.tap(find.text('Other'));
    await t.pump();
    expect(weight(t, 'Other'), FontWeight.w400);
  });
}
