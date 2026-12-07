import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/widgets/phone_frame.dart';
import 'package:material_ui/material_ui.dart';

Widget _app({required bool enabled}) => MaterialApp(
  builder: (context, child) => PhoneFrame(enabled: enabled, child: child!),
  home: Builder(
    builder: (context) => Text(
      'width ${MediaQuery.sizeOf(context).width.round()}',
      key: const Key('probe'),
    ),
  ),
);

void main() {
  testWidgets('in a wide browser the app keeps a phone width, centred', (
    t,
  ) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(enabled: true));
    expect(find.text('width 480'), findsOneWidget);
    final box = t.getRect(find.byKey(const Key('probe')));
    expect(box.left, (1440 - 480) / 2);
  });

  testWidgets('on a phone-width screen nothing changes', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(enabled: true));
    expect(find.text('width 390'), findsOneWidget);
  });

  testWidgets('outside the browser nothing changes', (t) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(enabled: false));
    expect(find.text('width 1440'), findsOneWidget);
  });
}
