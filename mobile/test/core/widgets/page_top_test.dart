import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/page_top.dart';
import 'package:material_ui/material_ui.dart';

const _tall = Size(390, 844);
const _side = Size(568, 320);

/// A 200 high top with a box to type in, over a long list that can be pulled
/// down to read it again.
Future<void> _pump(
  WidgetTester t, {
  Size size = _tall,
  double text = 1,
  VoidCallback? onRefresh,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: HcPageTop(
          top: const SizedBox(height: 200, child: TextField()),
          page: RefreshIndicator(
            onRefresh: () async => onRefresh?.call(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 60, child: Text('Row $i')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _scroll(WidgetTester t, double by) async {
  await t.drag(find.byType(ListView), Offset(0, by), warnIfMissed: false);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the top stays while there is room for it', (t) async {
    await _pump(t);
    await _scroll(t, -400);
    expect(t.getRect(find.byType(TextField)).top, greaterThanOrEqualTo(0));
    expect(find.text('Row 0'), findsNothing);
  });

  for (final (name, size, text) in [
    ('with large text', _tall, 2.0),
    ('on a phone on its side', _side, 1.0),
  ]) {
    testWidgets('$name it scrolls away with the page, and comes back', (
      t,
    ) async {
      await _pump(t, size: size, text: text);
      await _scroll(t, -240);
      expect(find.byType(TextField).hitTestable(), findsNothing);
      expect(find.text('Row 2'), findsOneWidget);
      await _scroll(t, 600);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
    });

    // What the keyboard's Tab, a screen reader and a refusal do.
    testWidgets('$name a row further down is brought into view', (t) async {
      await _pump(t, size: size, text: text);
      final row = find.text(
        'Row ${size == _side ? 4 : 12}',
        skipOffstage: false,
      );
      expect(row.hitTestable(), findsNothing);
      t.renderObject(row).showOnScreen();
      await t.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      await _scroll(t, 2000);
      expect(row.hitTestable(), findsNothing);
      await t.ensureVisible(row);
      await t.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
    });

    testWidgets('$name the page is still read again when pulled down', (
      t,
    ) async {
      var reads = 0;
      await _pump(t, size: size, text: text, onRefresh: () => reads++);
      await t.drag(find.text('Row 0'), const Offset(0, 300));
      await t.pumpAndSettle();
      expect(reads, 1);
    }, variant: TargetPlatformVariant.mobile());
  }

  testWidgets('turning the phone keeps what was typed', (t) async {
    await _pump(t);
    await t.enterText(find.byType(TextField), 'Lis');
    t.view.physicalSize = _side;
    await t.pumpAndSettle();
    expect(find.text('Lis'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
