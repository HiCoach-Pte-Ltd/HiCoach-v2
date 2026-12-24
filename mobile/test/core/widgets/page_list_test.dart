import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/hc_text_field.dart';
import 'package:hi_coach/core/widgets/page_band.dart';
import 'package:hi_coach/core/widgets/page_foot.dart';
import 'package:hi_coach/core/widgets/page_list.dart';
import 'package:material_ui/material_ui.dart';

// A box at the end of a page, with no focus node of its own, is the same box
// when something comes or goes under it.

final _box = find.byType(EditableText);

Future<void> _type(WidgetTester t) async {
  await t.enterText(find.byType(TextField), 'Ethan');
  await t.pumpAndSettle();
  _stillTyping(t);
}

void _stillTyping(WidgetTester t) {
  final box = t.widget<EditableText>(_box);
  expect(box.focusNode.hasPrimaryFocus, isTrue);
  expect(box.controller.text, 'Ethan');
  // The keyboard is still up for it.
  expect(t.testTextInput.isVisible, isTrue);
}

void main() {
  testWidgets('a line that comes and goes under the last box leaves it be', (
    t,
  ) async {
    Future<void> show({required bool line}) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HcPageList(
            children: [
              const Text('A name'),
              const TextField(),
              if (line) const Text('Type a name.'),
            ],
          ),
        ),
      ),
    );
    await show(line: false);
    await _type(t);
    for (final line in [true, false]) {
      await show(line: line);
      await t.pumpAndSettle();
      expect(find.text('Type a name.'), line ? findsOne : findsNothing);
      _stillTyping(t);
    }
  });

  testWidgets("so does the page's foot, and a line over it there", (t) async {
    t.view.physicalSize = const Size(320, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<void> show({required double foot, bool line = false}) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HcPageFoot(
              page: (end) => HcPageList(
                end: end,
                children: [
                  const TextField(),
                  if (line) const Text('Type a name.'),
                ],
              ),
              foot: SizedBox(height: foot, child: const Text('Save')),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    bool inPage() => find
        .descendant(of: find.byType(HcPageList), matching: find.text('Save'))
        .evaluate()
        .isNotEmpty;

    await show(foot: 100);
    await _type(t);
    for (final (foot, line) in [
      (400.0, false),
      (400.0, true),
      (400.0, false),
      (100.0, false),
      (400.0, true),
      (100.0, true),
    ]) {
      await show(foot: foot, line: line);
      expect(inPage(), foot == 400);
      _stillTyping(t);
    }
  });

  // What a coach receives comes while they type on: the cursor went back to the
  // box before, and the next digit there.
  for (final (name, page) in <(String, Widget Function(List<Widget>))>[
    ('a list', (children) => HcPageList(children: children)),
    (
      'an inner page',
      (children) => HcInnerPage(
        band: HcPageBand(onBack: () {}, title: 'New package'),
        children: children,
      ),
    ),
  ]) {
    testWidgets('a line that comes and goes over a box of $name leaves it be', (
      t,
    ) async {
      final price = TextEditingController(text: '720');
      final weeks = TextEditingController();
      addTearDown(price.dispose);
      addTearDown(weeks.dispose);
      Future<void> show({required bool line}) => t.pumpWidget(
        MaterialApp(
          theme: buildHiCoachTheme(),
          home: Scaffold(
            body: page([
              HcTextField(label: 'Price', controller: price),
              if (line) const Text('You receive S\$688.58.'),
              HcTextField(label: 'Weeks', controller: weeks),
            ]),
          ),
        ),
      );
      await show(line: false);
      await t.tap(find.byType(EditableText).first);
      await t.enterText(find.byType(EditableText).last, '5');
      for (final line in [true, false]) {
        await show(line: line);
        await t.pumpAndSettle();
        t.testTextInput.enterText('52');
        await t.pumpAndSettle();
        expect((price.text, weeks.text), ('720', '52'));
        expect(
          t
              .widget<EditableText>(find.byType(EditableText).last)
              .focusNode
              .hasPrimaryFocus,
          isTrue,
        );
      }
    });
  }
}
