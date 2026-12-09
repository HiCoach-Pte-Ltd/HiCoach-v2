import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/features/auth/court_rally.dart';
import 'package:material_ui/material_ui.dart';

Widget _rally({bool motion = true, bool reduceMotion = false}) => ProviderScope(
  overrides: [welcomeMotionProvider.overrideWithValue(motion)],
  child: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: const Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(width: 390, height: 400, child: HcCourtRally()),
    ),
  ),
);

CourtRallyPainter _painter(WidgetTester t) =>
    t.widget<CustomPaint>(find.byType(CustomPaint).last).painter!
        as CourtRallyPainter;

/// Where the ball is drawn now.
Offset _ball(WidgetTester t) => rallyBallAt(_painter(t).rally.value);

/// Where the ball is [seconds] into the whole piece.
Offset _at(double seconds) =>
    rallyBallAt(seconds * 1000 / HcCourtRally.length.inMilliseconds);

const _ground = 0.52;

void main() {
  group('the path', () {
    test('two shots cross the court, bouncing once each', () {
      // Struck on the left, lands on the right, struck back to the left.
      expect(_at(0).dx, closeTo(0.16, 1e-9));
      expect(_at(1.4).dx, closeTo(0.84, 1e-9));
      expect(_at(2.8).dx, closeTo(0.16, 1e-9));
      // On the ground at each strike and each bounce.
      for (final s in [0.0, 0.7, 1.4, 2.1, 2.8]) {
        expect(_at(s).dy, closeTo(_ground, 1e-9), reason: '$s');
      }
      // The first arc of each shot is the higher one.
      expect(_at(0.35).dy, closeTo(0.22, 1e-9));
      expect(_at(1.05).dy, closeTo(0.36, 1e-9));
      expect(_at(1.75).dy, closeTo(0.22, 1e-9));
      expect(_at(2.45).dy, closeTo(0.36, 1e-9));
    });

    test('the last shot is not returned: each bounce is lower', () {
      // The top of each bounce after the last strike: every sample that is
      // higher than the one before it and the one after it.
      double up(int ms) => _ground - _at(ms / 1000).dy;
      final tops = <double>[
        for (var ms = 2801; ms < 5200; ms++)
          if (up(ms) > up(ms - 1) && up(ms) >= up(ms + 1)) up(ms),
      ];
      expect(tops.length, greaterThanOrEqualTo(4));
      expect(tops.first, closeTo(0.30, 0.001));
      for (var i = 1; i < tops.length; i++) {
        expect(tops[i], lessThan(tops[i - 1] * 0.7), reason: 'bounce $i');
      }
    });

    test('the ball slows all the way and never turns back', () {
      var last = _at(2.8).dx;
      var lastStep = double.infinity;
      for (var ms = 2900; ms <= 5200; ms += 100) {
        final x = _at(ms / 1000).dx;
        final step = x - last;
        expect(step, greaterThanOrEqualTo(0), reason: '$ms');
        expect(step, lessThan(lastStep), reason: '$ms');
        last = x;
        lastStep = step;
      }
    });

    test('it comes to rest on the ground, clear of the headline', () {
      final rest = rallyBallAt(1);
      expect(rest.dy, closeTo(_ground, 1e-9));
      // "Your business." ends about 263 points in; on a 320-wide phone the
      // ball (13 points across each way) stays clear of it and of the edge.
      expect(rest.dx * 320 - 13, greaterThan(263 + 4));
      expect(rest.dx * 320 + 13, lessThan(320 - 16));
      // Lying still before the piece ends, not stopped mid-bounce.
      expect(_at(5.1).dy, closeTo(_ground, 1e-9));
      expect(_at(5.1).dx, closeTo(rest.dx, 0.002));
    });
  });

  testWidgets('the rally plays once, then the ball rests', (t) async {
    await t.pumpWidget(_rally());
    final before = _painter(t).rally.value;
    await t.pump(const Duration(milliseconds: 700));
    expect(_painter(t).rally.value, greaterThan(before + 0.01));
    expect(_painter(t).rally.isAnimating, isTrue);

    // Nothing is left running, so this returns (a loop would time out).
    await t.pumpAndSettle();
    expect(_painter(t).rally.isAnimating, isFalse);
    expect(_painter(t).rally.isCompleted, isTrue);
    expect(t.binding.transientCallbackCount, 0);
    expect(_ball(t), rallyBallAt(1));

    // And it stays there.
    await t.pump(const Duration(seconds: 30));
    expect(_ball(t), rallyBallAt(1));
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('all the movement is over within 5 seconds', (t) async {
    await t.pumpWidget(_rally());
    await t.pump(const Duration(milliseconds: 4500));
    expect(_painter(t).rally.isAnimating, isTrue);
    await t.pump(const Duration(milliseconds: 500));
    expect(_painter(t).rally.isAnimating, isFalse);
    expect(_ball(t), rallyBallAt(1));
  });

  testWidgets('a rebuild does not start the rally again', (t) async {
    await t.pumpWidget(_rally());
    await t.pump(const Duration(seconds: 1));
    final midway = _painter(t).rally.value;

    // Part-way through: it carries on from where it was.
    await t.pumpWidget(_rally());
    await t.pump(const Duration(milliseconds: 100));
    expect(_painter(t).rally.value, greaterThan(midway));

    // At rest: it stays at rest.
    await t.pumpAndSettle();
    await t.pumpWidget(_rally());
    await t.pump(const Duration(seconds: 1));
    expect(_painter(t).rally.isAnimating, isFalse);
    expect(_ball(t), rallyBallAt(1));
  });

  testWidgets('opening the screen again plays the rally again', (t) async {
    await t.pumpWidget(_rally());
    await t.pumpAndSettle();
    final start = HcCourtRally.startAt;

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_rally());
    expect(_painter(t).rally.value, closeTo(start, 1e-9));
    expect(_painter(t).rally.isAnimating, isTrue);
    await t.pumpAndSettle();
    expect(_ball(t), rallyBallAt(1));
  });

  testWidgets('with motion turned off the ball holds still from the start', (
    t,
  ) async {
    await t.pumpWidget(_rally(reduceMotion: true));
    expect(_painter(t).rally.isAnimating, isFalse);
    // The same picture as before this change: in the air, mid-shot.
    expect(_ball(t).dx, closeTo(0.6768, 1e-4));
    expect(_ball(t).dy, closeTo(0.2206, 1e-4));

    final before = _painter(t).rally.value;
    await t.pump(const Duration(seconds: 6));
    expect(_painter(t).rally.value, before);
    expect(_painter(t).rally.isAnimating, isFalse);
    await t.pumpAndSettle();
    expect(_painter(t).rally.value, before);
  });

  testWidgets('turning motion off part-way stops the ball; back on, it '
      'finishes', (t) async {
    await t.pumpWidget(_rally());
    await t.pump(const Duration(seconds: 1));

    await t.pumpWidget(_rally(reduceMotion: true));
    final stopped = _painter(t).rally.value;
    await t.pump(const Duration(seconds: 2));
    expect(_painter(t).rally.value, stopped);
    expect(_painter(t).rally.isAnimating, isFalse);

    await t.pumpWidget(_rally());
    await t.pump(const Duration(milliseconds: 100));
    expect(_painter(t).rally.value, greaterThan(stopped));
    await t.pumpAndSettle();
    expect(_ball(t), rallyBallAt(1));
  });

  testWidgets('motion turned on later plays the rally once, in full', (
    t,
  ) async {
    await t.pumpWidget(_rally(reduceMotion: true));
    await t.pump(const Duration(seconds: 2));

    await t.pumpWidget(_rally());
    expect(_painter(t).rally.value, closeTo(HcCourtRally.startAt, 1e-9));
    expect(_painter(t).rally.isAnimating, isTrue);
    await t.pumpAndSettle();
    expect(_ball(t), rallyBallAt(1));
  });

  testWidgets('tests can hold it still, so screens settle at once', (t) async {
    await t.pumpWidget(_rally(motion: false));
    final before = _painter(t).rally.value;
    await t.pumpAndSettle();
    expect(_painter(t).rally.isAnimating, isFalse);
    expect(_painter(t).rally.value, before);
  });
}
