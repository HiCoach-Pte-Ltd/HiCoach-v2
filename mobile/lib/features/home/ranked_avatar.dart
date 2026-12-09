import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../core/widgets/avatar.dart';

/// A student's letter circle on the Home leaderboard, wearing their place
/// (docs/requirements.md, "Your students", Joshua 9 Dec 2026: "crowns but
/// different crowns for first second and third place (ranking by
/// grandiose)"). 1st wears a gold crown with five points and jewels, 2nd a
/// silver crown, 3rd a small bronze one; 4th and 5th carry their number on
/// the circle's edge. Students who share a place wear the same crown.
/// Decorative: the row says the place in words to screen readers.
class RankedAvatar extends StatelessWidget {
  const RankedAvatar({super.key, required this.name, required this.place});

  final String name;

  /// 1 to 5: the place shown.
  final int place;

  /// The room the crown takes above the letter circle.
  static const crownRoom = 16.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final crown = Crown.forPlace(place, c);
    return ExcludeSemantics(
      child: SizedBox(
        width: 44,
        height: 40 + crownRoom,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: crownRoom,
              child: HcAvatar(name: name, photoUrl: null),
            ),
            if (crown != null)
              Positioned(
                // The crown's band sits 4 points down over the circle's top.
                top: crownRoom + 4 - crown.size.height,
                child: CustomPaint(size: crown.size, painter: crown),
              )
            else
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.paper,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.grey),
                  ),
                  child: Text(
                    '$place',
                    style: HiCoachText.caption.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One of the three crowns, drawn from the shapes Joshua approved on
/// 9 Dec 2026: the points as one outline, a band along the bottom, pearls on
/// the tips and emerald jewels on the front.
class Crown extends CustomPainter {
  const Crown._({
    required this.place,
    required this.size,
    required this.outline,
    required this.band,
    required this.fill,
    required this.edge,
    required this.edgeWidth,
    this.pearls = const [],
    this.pearl,
    this.jewels = const [],
    this.jewel,
  });

  /// The crown for 1st, 2nd or 3rd place; null below that.
  static Crown? forPlace(int place, HiCoachColors c) => switch (place) {
    1 => Crown._(
      place: 1,
      size: const Size(38, 20),
      outline: const [
        Offset(2, 18),
        Offset(4, 5),
        Offset(11, 11),
        Offset(15, 2),
        Offset(19, 9),
        Offset(23, 2),
        Offset(27, 11),
        Offset(34, 5),
        Offset(36, 18),
      ],
      band: const Rect.fromLTWH(3, 15, 32, 4),
      fill: c.gold,
      edge: c.goldDeep,
      edgeWidth: 1.4,
      pearls: const [
        (Offset(4, 4.5), 1.8),
        (Offset(15, 2), 1.8),
        (Offset(23, 2), 1.8),
        (Offset(34, 4.5), 1.8),
      ],
      pearl: c.goldSoft,
      jewels: const [
        (Offset(19, 12), 2.4),
        (Offset(11.5, 13), 1.4),
        (Offset(26.5, 13), 1.4),
      ],
      jewel: c.emerald500,
    ),
    2 => Crown._(
      place: 2,
      size: const Size(28, 16),
      outline: const [
        Offset(2, 14),
        Offset(3, 5),
        Offset(9, 9),
        Offset(14, 2),
        Offset(19, 9),
        Offset(25, 5),
        Offset(26, 14),
      ],
      band: const Rect.fromLTWH(2.5, 11.5, 23, 3.5),
      fill: c.silver,
      edge: c.silverDeep,
      edgeWidth: 1.3,
      pearls: const [(Offset(14, 2.2), 1.6)],
      pearl: c.paper,
      jewels: const [(Offset(14, 9.5), 1.7)],
      jewel: c.emerald500,
    ),
    3 => Crown._(
      place: 3,
      size: const Size(20, 11),
      outline: const [
        Offset(2, 9.5),
        Offset(3, 4),
        Offset(7, 7),
        Offset(10, 2),
        Offset(13, 7),
        Offset(17, 4),
        Offset(18, 9.5),
      ],
      band: const Rect.fromLTWH(2, 8, 16, 2.6),
      fill: c.bronze,
      edge: c.bronzeDeep,
      edgeWidth: 1.1,
    ),
    _ => null,
  };

  /// 1, 2 or 3.
  final int place;
  final Size size;
  final List<Offset> outline;
  final Rect band;
  final Color fill, edge;
  final double edgeWidth;
  final List<(Offset, double)> pearls;
  final Color? pearl;
  final List<(Offset, double)> jewels;
  final Color? jewel;

  @override
  void paint(Canvas canvas, Size _) {
    final body = Paint()..color = fill;
    final rim = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = edgeWidth
      ..strokeJoin = StrokeJoin.round;
    final points = Path()..addPolygon(outline, true);
    canvas
      ..drawPath(points, body)
      ..drawPath(points, rim);
    final strip = RRect.fromRectAndRadius(band, const Radius.circular(1.2));
    canvas
      ..drawRRect(strip, body)
      ..drawRRect(strip, rim..strokeWidth = edgeWidth * 0.7);
    for (final (centre, radius) in pearls) {
      canvas.drawCircle(centre, radius, Paint()..color = pearl!);
    }
    for (final (centre, radius) in jewels) {
      canvas.drawCircle(centre, radius, Paint()..color = jewel!);
    }
  }

  @override
  bool shouldRepaint(Crown old) => old.place != place || old.fill != fill;
}
