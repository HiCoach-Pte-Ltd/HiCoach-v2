import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';

/// Whether the welcome screen's ball moves. Tests turn it off, so a screen
/// settles at once rather than after the rally.
final welcomeMotionProvider = Provider<bool>((_) => true);

/// The welcome screen's backdrop (docs/requirements.md, "Coach welcome
/// screen"): Ink with diagonal Ink 2 bands like a court's surface, and a ball
/// that plays one short rally across the top half, then comes to rest on the
/// ground. It plays once each time the screen is opened, and all of it is
/// over within 5 seconds (docs/brand.md, "Design rules"). With motion turned
/// off, or in tests, the ball holds still. Decorative: screen readers skip it.
class HcCourtRally extends ConsumerStatefulWidget {
  const HcCourtRally({super.key});

  /// The whole piece: two shots across the court ([_crossing] each), then the
  /// last shot ([_lastShot]), which nobody returns.
  static const length = Duration(milliseconds: 5200);

  /// Where the rally starts, as a fraction of [length]: just after the first
  /// strike, with the ball already in the air. From here to the end is 4.9
  /// seconds.
  static const startAt = 336 / 5200;

  /// The still picture shown when motion is turned off: the ball in the air,
  /// part-way through the second shot.
  static const stillAt = 1736 / 5200;

  /// A tennis ball's optic yellow. The one colour outside the palette, used
  /// only for this ball (docs/brand.md, Joshua 7 Dec 2026).
  static const ballYellow = Color(0xFFDFFF4F);

  @override
  ConsumerState<HcCourtRally> createState() => _HcCourtRallyState();
}

class _HcCourtRallyState extends ConsumerState<HcCourtRally>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rally = AnimationController(
    vsync: this,
    duration: HcCourtRally.length,
    value: HcCourtRally.stillAt,
  );

  /// Whether the rally has started since this screen was opened.
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  /// Plays the rally once, to its end. A rebuild never starts it again, and
  /// turning motion off part-way stops the ball where it is.
  void _follow() {
    final moving =
        ref.read(welcomeMotionProvider) &&
        !MediaQuery.disableAnimationsOf(context);
    if (!moving) {
      if (_rally.isAnimating) _rally.stop();
      return;
    }
    if (_rally.isAnimating || _rally.isCompleted) return;
    if (!_begun) {
      _begun = true;
      _rally.value = HcCourtRally.startAt;
    }
    _rally.forward();
  }

  @override
  void dispose() {
    _rally.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(welcomeMotionProvider, (_, _) => _follow());
    final c = context.colors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: CourtRallyPainter(
            rally: _rally,
            ground: c.ink,
            band: c.ink2,
            ball: HcCourtRally.ballYellow,
            seam: c.paper,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

// The court, as fractions of the space: the ball is struck at 16% and 84%
// across, and the ground sits 52% down.
const _left = 0.16, _right = 0.84, _ground = 0.52;

/// Seconds for one shot to cross the court, and for the last shot to die.
const _crossing = 1.4, _lastShot = 2.4;

/// How high the first bounce of a shot rises, and how long it lasts.
const _firstHeight = 0.30, _firstBounce = 0.7;

/// The last shot's bounces: each lasts 73% as long as the one before, which
/// makes it about half as high, as a real ball's would be.
const _bounces = 6, _shorter = 0.73;

/// How far the last shot travels: it is the winner, hit a little harder than
/// the rally, and slows steadily to a stop 88% across. There the ball rests
/// clear of the headline on the narrowest phones (320 wide), whose longest
/// line, "Your business.", ends about 82% across.
const _lastDistance = 0.88 - _left;

/// Where the ball is at [t] (0 to 1 through [HcCourtRally.length]), as
/// fractions of the space. Two shots cross the court, left to right and
/// back, bouncing once each way with the first arc the higher. The last shot
/// is not returned: it bounces lower and lower as it slows, and the ball
/// comes to rest on the ground near the right-hand side.
Offset rallyBallAt(double t) {
  final seconds = t * HcCourtRally.length.inMilliseconds / 1000;
  if (seconds < 2 * _crossing) {
    final toRight = seconds < _crossing;
    final p = (toRight ? seconds : seconds - _crossing) / _crossing;
    final x = toRight
        ? _left + (_right - _left) * p
        : _right - (_right - _left) * p;
    final firstArc = p < 0.5;
    final local = firstArc ? p * 2 : (p - 0.5) * 2;
    final height = firstArc ? _firstHeight : 0.16;
    return Offset(x, _ground - height * math.sin(math.pi * local));
  }

  var into = seconds - 2 * _crossing;
  final left = 1 - (into / _lastShot).clamp(0.0, 1.0);
  final x = _left + _lastDistance * (1 - left * left);
  var bounce = _firstBounce, height = _firstHeight;
  for (var n = 0; n < _bounces; n++) {
    if (into < bounce) {
      return Offset(x, _ground - height * math.sin(math.pi * into / bounce));
    }
    into -= bounce;
    bounce *= _shorter;
    height *= _shorter * _shorter;
  }
  return Offset(x, _ground);
}

class CourtRallyPainter extends CustomPainter {
  CourtRallyPainter({
    required this.rally,
    required this.ground,
    required this.band,
    required this.ball,
    required this.seam,
  }) : super(repaint: rally);

  final Animation<double> rally;
  final Color ground, band, ball, seam;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);

    // Diagonal bands, flat (no gradients: docs/brand.md).
    const bandWidth = 34.0, gap = 46.0;
    final slant = size.height * 0.55;
    final bands = Paint()..color = band;
    for (var x = -slant; x < size.width + slant; x += bandWidth + gap) {
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + bandWidth, size.height)
          ..lineTo(x + bandWidth + slant, 0)
          ..lineTo(x + slant, 0)
          ..close(),
        bands,
      );
    }

    final at = rallyBallAt(rally.value);
    final centre = Offset(at.dx * size.width, at.dy * size.height);
    const r = 13.0;
    // Its shadow on the ground, fainter the higher the ball.
    final lift = (_ground - at.dy) / _firstHeight;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centre.dx, _ground * size.height + r),
        width: r * 2.4 * (1 - 0.4 * lift),
        height: r * 0.6,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.35 * (1 - lift)),
    );
    canvas.drawCircle(centre, r, Paint()..color = ball);
    // The seam, as on a tennis ball: two curves that run from edge to edge,
    // bowing towards each other. Each is part of a circle beside the ball,
    // clipped to the ball, and thick enough to read at this size.
    final seamPaint = Paint()
      ..color = seam
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.17;
    canvas
      ..save()
      ..clipPath(Path()..addOval(Rect.fromCircle(center: centre, radius: r)))
      ..drawCircle(centre.translate(-r * 1.35, 0), r, seamPaint)
      ..drawCircle(centre.translate(r * 1.35, 0), r, seamPaint)
      ..restore();
  }

  @override
  bool shouldRepaint(CourtRallyPainter old) =>
      old.ground != ground ||
      old.band != band ||
      old.ball != ball ||
      old.seam != seam;
}
