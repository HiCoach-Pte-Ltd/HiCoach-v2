import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../core/widgets/avatar.dart';

/// A student's letter circle on the Home leaderboard, wearing the crown of
/// their row (docs/requirements.md, "Your students"). Joshua, 9 Dec 2026:
/// "crowns but different crowns for first second and third place (ranking by
/// grandiose)", "for 4 and 5 i want there to be like iron circlets", and "it
/// should just be a gold silver bronze iron iron even if there are ties". So
/// the 1st row wears gold, the 2nd silver, the 3rd bronze and the 4th and 5th
/// an iron circlet, whatever the amounts. Decorative: the row says its place
/// in words to screen readers.
class RankedAvatar extends StatelessWidget {
  const RankedAvatar({super.key, required this.name, required this.rank});

  final String name;

  /// 1 to 5: the row, top first.
  final int rank;

  /// The room the crown takes above the letter circle.
  static const crownRoom = 16.0;

  @override
  Widget build(BuildContext context) {
    final crown = Crown.forRank(rank, context.colors);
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
            // The band sits 4 points down over the circle's top.
            Positioned(
              top: crownRoom + 4 - Crown.size.height,
              child: CustomPaint(size: Crown.size, painter: crown),
            ),
          ],
        ),
      ),
    );
  }
}

/// The metals, grandest first.
enum CrownMetal { gold, silver, bronze, iron }

/// One crown, drawn from the shapes Joshua approved from previews on
/// 9 Dec 2026: the points as one outline, a band along the bottom, pearls on
/// the tips and emerald jewels on the front. Gold is tallest with five points
/// and three jewels, silver lower with three points and one jewel, bronze
/// lower again and plain, iron a flat circlet with one rivet.
class Crown extends CustomPainter {
  const Crown._({
    required this.metal,
    required this.outline,
    required this.band,
    required this.fill,
    required this.edge,
    this.pearls = const [],
    this.pearl,
    this.jewels = const [],
    this.jewel,
  });

  /// Every crown is drawn in the same box, so they line up.
  static const size = Size(38, 20);

  static Crown forRank(int rank, HiCoachColors c) => switch (rank) {
    1 => Crown._(
      metal: CrownMetal.gold,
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
      metal: CrownMetal.silver,
      outline: const [
        Offset(4, 18),
        Offset(5, 6),
        Offset(12, 11),
        Offset(19, 3),
        Offset(26, 11),
        Offset(33, 6),
        Offset(34, 18),
      ],
      band: const Rect.fromLTWH(4, 15, 30, 4),
      fill: c.silver,
      edge: c.silverDeep,
      pearls: const [
        (Offset(19, 3), 1.9),
        (Offset(5, 6), 1.5),
        (Offset(33, 6), 1.5),
      ],
      pearl: c.paper,
      jewels: const [(Offset(19, 12.5), 2)],
      jewel: c.emerald500,
    ),
    3 => Crown._(
      metal: CrownMetal.bronze,
      outline: const [
        Offset(6, 18),
        Offset(7, 9),
        Offset(13, 13),
        Offset(19, 6),
        Offset(25, 13),
        Offset(31, 9),
        Offset(32, 18),
      ],
      band: const Rect.fromLTWH(6, 15, 26, 4),
      fill: c.bronze,
      edge: c.bronzeDeep,
      pearls: const [(Offset(19, 6), 1.6)],
      pearl: c.bronzeSoft,
    ),
    _ => Crown._(
      metal: CrownMetal.iron,
      outline: const [],
      band: const Rect.fromLTWH(8, 13, 22, 5),
      fill: c.iron,
      edge: c.ironDeep,
      pearls: const [(Offset(19, 15.5), 1.4)],
      pearl: c.silver,
    ),
  };

  final CrownMetal metal;
  final List<Offset> outline;
  final Rect band;
  final Color fill, edge;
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
      ..strokeWidth = 1.3
      ..strokeJoin = StrokeJoin.round;
    if (outline.isNotEmpty) {
      final points = Path()..addPolygon(outline, true);
      canvas
        ..drawPath(points, body)
        ..drawPath(points, rim);
    }
    final strip = RRect.fromRectAndRadius(
      band,
      Radius.circular(metal == CrownMetal.iron ? band.height / 2 : 1.2),
    );
    canvas
      ..drawRRect(strip, body)
      ..drawRRect(strip, rim);
    for (final (centre, radius) in pearls) {
      canvas.drawCircle(centre, radius, Paint()..color = pearl!);
    }
    for (final (centre, radius) in jewels) {
      canvas.drawCircle(centre, radius, Paint()..color = jewel!);
    }
  }

  @override
  bool shouldRepaint(Crown old) => old.metal != metal || old.fill != fill;
}
