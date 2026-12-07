import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/auth/court_rally.dart';
import 'package:material_ui/material_ui.dart';

Widget _rally({bool motion = true}) => ProviderScope(
  overrides: [welcomeMotionProvider.overrideWithValue(motion)],
  child: const Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(width: 390, height: 400, child: HcCourtRally()),
  ),
);

CourtRallyPainter _painter(WidgetTester t) =>
    t.widget<CustomPaint>(find.byType(CustomPaint).last).painter!
        as CourtRallyPainter;

void main() {
  test('the ball crosses the court and back, bouncing each way', () {
    expect(rallyBallAt(0).dx, closeTo(0.84, 1e-9));
    expect(rallyBallAt(0.5).dx, closeTo(0.16, 1e-9));
    expect(rallyBallAt(0.999).dx, closeTo(0.84, 0.01));
    // On the ground at the strike, the bounce and the next strike.
    for (final t in [0.0, 0.25, 0.5, 0.75]) {
      expect(rallyBallAt(t).dy, closeTo(0.52, 1e-9), reason: '$t');
    }
    // The first arc of each crossing is the higher one.
    expect(rallyBallAt(0.125).dy, closeTo(0.22, 1e-9));
    expect(rallyBallAt(0.375).dy, closeTo(0.36, 1e-9));
  });

  testWidgets('the ball keeps moving', (t) async {
    await t.pumpWidget(_rally());
    final before = _painter(t).rally.value;
    await t.pump(const Duration(milliseconds: 700));
    expect(_painter(t).rally.value, isNot(closeTo(before, 0.01)));
    expect(_painter(t).rally.isAnimating, isTrue);
  });

  testWidgets('with motion turned off the ball holds still', (t) async {
    await t.pumpWidget(
      ProviderScope(
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(width: 390, height: 400, child: HcCourtRally()),
          ),
        ),
      ),
    );
    final before = _painter(t).rally.value;
    await t.pump(const Duration(seconds: 1));
    expect(_painter(t).rally.value, before);
    expect(_painter(t).rally.isAnimating, isFalse);
  });

  testWidgets('tests can stop it, so screens settle', (t) async {
    await t.pumpWidget(_rally(motion: false));
    await t.pumpAndSettle();
    expect(_painter(t).rally.isAnimating, isFalse);
  });
}
