import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/page_foot.dart';
import 'package:material_ui/material_ui.dart';

const _page = ValueKey('page');

/// A page with a box to type in, and [foot] at its foot.
Future<void> _pump(WidgetTester t, {double foot = 100, Widget? kept}) async {
  t.view.physicalSize = const Size(320, 600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: HcPageFoot(
          page: (end) => ListView(
            key: _page,
            children: [const TextField(), const Text('Read me'), ?end],
          ),
          kept: kept == null ? null : (joined) => kept,
          foot: SizedBox(
            height: foot,
            child: FilledButton(onPressed: () {}, child: const Text('Send')),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

final _send = find.widgetWithText(FilledButton, 'Send');

/// The foot stands under the page, not in it.
bool _stays(WidgetTester t) =>
    find.descendant(of: find.byKey(_page), matching: _send).evaluate().isEmpty;

void main() {
  testWidgets('a foot of up to half the room stays at the bottom', (t) async {
    await _pump(t, foot: 300);
    expect(_stays(t), isTrue);
    expect(t.getRect(_send).bottom, 600);
    expect(t.getSize(find.byKey(_page)).height, 300);
  });

  testWidgets('a taller one goes to the end of the page', (t) async {
    await _pump(t, foot: 301);
    expect(_stays(t), isFalse);
    expect(t.getSize(find.byKey(_page)).height, 600);
    expect(t.getRect(_send).top, t.getRect(find.text('Read me')).bottom);
  });

  testWidgets('one taller than the phone can be scrolled to its end', (
    t,
  ) async {
    await _pump(t, foot: 900);
    await t.drag(find.byKey(_page), const Offset(0, -2000));
    await t.pumpAndSettle();
    expect(t.getRect(_send).bottom, 600);
  });

  testWidgets('it goes while the keyboard is up and comes back after, and '
      'keeps the focus both ways', (t) async {
    await _pump(t, foot: 200);
    expect(_stays(t), isTrue);
    final button = Focus.of(t.element(find.text('Send')))..requestFocus();
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    await t.pumpAndSettle();
    expect(_stays(t), isFalse);
    expect(button.hasPrimaryFocus, isTrue);
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(_stays(t), isTrue);
    expect(button.hasPrimaryFocus, isTrue);
  });

  testWidgets('what is kept stays at the bottom when the foot goes', (t) async {
    await _pump(
      t,
      foot: 200,
      kept: const SizedBox(height: 150, child: Text('Message')),
    );
    expect(_stays(t), isFalse);
    expect(t.getRect(find.text('Message')).top, 450);
    expect(t.getSize(find.byKey(_page)).height, 450);
  });
}
