import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';

/// Whether the welcome screen's ball moves. Tests turn it off, as a
/// never-ending animation never settles.
final welcomeMotionProvider = Provider<bool>((_) => true);

/// The welcome screen's backdrop (docs/requirements.md, "Coach welcome
/// screen"): Ink with diagonal Ink 2 bands like a court's surface, and a ball
/// in a looping rally across the top half. With motion turned off, or in
/// tests, the ball holds still. Decorative: screen readers skip it.
class HcCourtRally extends ConsumerStatefulWidget {
  const HcCourtRally({super.key});

  /// One rally, there and back.
  static const period = Duration(milliseconds: 2800);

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
    duration: HcCourtRally.period,
    // Starts a little into the rally, so the still frame has the ball in
    // the air rather than on the ground.
    value: 0.12,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  void _follow() {
    final moving =
        ref.read(welcomeMotionProvider) &&
        !MediaQuery.disableAnimationsOf(context);
    if (moving && !_rally.isAnimating) {
      _rally.repeat();
    } else if (!moving && _rally.isAnimating) {
      _rally.stop();
    }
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

/// Where the ball is at [t] (0 to 1 through a rally), as fractions of the
/// space: x from 84% across to 16% and back, bouncing once each way, the
/// first arc higher than the second. The ground sits at 52% down.
Offset rallyBallAt(double t) {
  final there = t < 0.5;
  final p = there ? t * 2 : (t - 0.5) * 2;
  final x = there ? 0.84 - 0.68 * p : 0.16 + 0.68 * p;
  final firstArc = p < 0.5;
  final local = firstArc ? p * 2 : (p - 0.5) * 2;
  final height = firstArc ? 0.30 : 0.16;
  final y = 0.52 - height * math.sin(math.pi * local);
  return Offset(x, y);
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
    final lift = (0.52 - at.dy) / 0.30;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centre.dx, 0.52 * size.height + r),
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
