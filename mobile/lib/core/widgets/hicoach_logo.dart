import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';

/// The HiCoach "H" mark, drawn from the brand SVG (viewBox 0 0 100 100) so it
/// stays crisp at any size and is coloured in code (docs/brand.md, Logo).
class HiCoachMark extends StatelessWidget {
  const HiCoachMark({super.key, this.size = 32, this.color});

  /// Width and height. The guide's minimum is 16.
  final double size;

  /// Defaults to Emerald 500 (the primary lockup).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'HiCoach',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _MarkPainter(color ?? context.colors.emerald500),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100;
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    RRect post(double x, double y, double w, double h) =>
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x * s, y * s, w * s, h * s),
          Radius.circular(4.5 * s),
        );
    canvas.drawRRect(post(22, 30, 15.5, 50), paint);
    canvas.drawRRect(post(62.5, 20, 15.5, 60), paint);
    final bar = Path()
      ..moveTo(22 * s, 60 * s)
      ..lineTo(78 * s, 49 * s)
      ..lineTo(78 * s, 60.5 * s)
      ..lineTo(22 * s, 71.5 * s)
      ..close();
    canvas.drawPath(bar, paint);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

/// Mark plus the "HiCoach" wordmark (Sora 700, −0.03em).
/// [reversed] gives the white-on-Ink version for dark screens.
class HiCoachLockup extends StatelessWidget {
  const HiCoachLockup({
    super.key,
    this.wordmarkSize = 24,
    this.reversed = false,
  });

  final double wordmarkSize;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Never wider than the screen, at any text size.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HiCoachMark(
            size: wordmarkSize * 1.2,
            color: reversed ? Colors.white : c.emerald500,
          ),
          SizedBox(width: wordmarkSize * 0.4),
          ExcludeSemantics(
            child: Text(
              'HiCoach',
              style: TextStyle(
                fontFamily: HiCoachText.display,
                fontWeight: FontWeight.w700,
                fontSize: wordmarkSize,
                letterSpacing: -0.03 * wordmarkSize,
                color: reversed ? c.paper : c.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
