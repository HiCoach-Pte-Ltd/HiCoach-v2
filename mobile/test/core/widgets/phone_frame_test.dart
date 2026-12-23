import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/widgets/ink_band.dart';
import 'package:hi_coach/core/widgets/phone_frame.dart';
import 'package:material_ui/material_ui.dart';

/// A screen with a field and, at its top, a dark band.
Widget _app() => MaterialApp(
  theme: buildHiCoachTheme(),
  builder: (context, child) => PhoneFrame(child: child!),
  home: Scaffold(
    body: Builder(
      builder: (context) => Column(
        children: [
          const HcInkBand(child: SizedBox(height: 40)),
          Text(
            'width ${MediaQuery.sizeOf(context).width.round()}, '
            'left ${MediaQuery.paddingOf(context).left.round()}',
          ),
          const TextField(),
        ],
      ),
    ),
  ),
);

Future<void> _open(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app());
}

SystemUiOverlayStyle _clock(WidgetTester t, double x) => t
    .binding
    .renderViews
    .first
    .debugLayer!
    .find<SystemUiOverlayStyle>(Offset(x, 5))!;

void main() {
  testWidgets('on a tablet the app keeps a phone layout, centred', (t) async {
    await _open(t, const Size(820, 1180));
    expect(find.text('width 560, left 0'), findsOneWidget);
    expect(t.getRect(find.byType(TextField)).left, (820 - 560) / 2);
    expect(t.getSize(find.byType(TextField)).width, 560);
  });

  testWidgets('a phone, and half an iPad, are filled', (t) async {
    await _open(t, const Size(390, 844));
    expect(find.text('width 390, left 0'), findsOneWidget);
    t.view.physicalSize = const Size(507, 1180);
    await t.pump();
    expect(find.text('width 507, left 0'), findsOneWidget);
  });

  testWidgets('turning the device keeps what is typed', (t) async {
    await _open(t, const Size(390, 844));
    await t.enterText(find.byType(TextField), 'Half typed');
    t.view.physicalSize = const Size(844, 390);
    await t.pump();
    expect(find.text('width 560, left 0'), findsOneWidget);
    expect(find.text('Half typed'), findsOneWidget);
  });

  testWidgets('a notch at the side takes the space beside the frame', (
    t,
  ) async {
    t.view.padding = const FakeViewPadding(left: 59, right: 59);
    await _open(t, const Size(844, 390));
    expect(find.text('width 560, left 0'), findsOneWidget);
    // Not enough space beside the frame: the rest stays inside it.
    t.view.physicalSize = const Size(600, 390);
    await t.pump();
    expect(find.text('width 560, left 39'), findsOneWidget);
  });

  testWidgets('the clock is dark beside the frame, over the page colour', (
    t,
  ) async {
    t.view.padding = const FakeViewPadding(top: 24);
    await _open(t, const Size(820, 1180));
    expect(_clock(t, 10), darkStatusBar);
    // Where the phone itself looks: the middle of the top edge.
    expect(_clock(t, 410), darkStatusBar);
    t.view.physicalSize = const Size(390, 844);
    await t.pump();
    expect(_clock(t, 195), lightStatusBar);
  });
}
