import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'earnings_screen.dart';

/// A name with its figure, a bar under them, and what is behind the figure.
class FigureBar extends StatelessWidget {
  const FigureBar({
    super.key,
    required this.label,
    required this.line,
    required this.share,
    this.aside,
    this.below,
    this.color,
    this.lineColor,
  });

  final String label;

  /// Follows the label in grey: "from 52 people".
  final String? aside;
  final String line;

  /// 0 to 1, beside the longest bar.
  final double share;
  final String? below;
  final Color? color;
  final Color? lineColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final grey = HiCoachText.label.copyWith(color: c.grey);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: HiCoachShape.space12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // With large text the figure goes under the name.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: HiCoachShape.space8,
              children: [
                Text.rich(
                  TextSpan(
                    text: label,
                    style: HiCoachText.labelStrong.copyWith(color: c.ink),
                    children: [
                      if (aside != null) TextSpan(text: ' $aside', style: grey),
                    ],
                  ),
                ),
                EarningsNumber(line, color: lineColor),
              ],
            ),
            const SizedBox(height: 6),
            ShareBar(share: share, color: color),
            if (below != null) ...[
              const SizedBox(height: 4),
              Text(below!, style: grey),
            ],
          ],
        ),
      ),
    );
  }
}

/// A chart's colour on a white card. One too pale to be seen there (under 3
/// to 1) gets an Emerald 700 edge, 4.92 to 1.
BoxDecoration chartFill(HiCoachColors c, Color color, {double radius = 3}) {
  final contrast =
      (c.paper.computeLuminance() + 0.05) / (color.computeLuminance() + 0.05);
  return BoxDecoration(
    color: color,
    border: contrast < 3 ? Border.all(color: c.emerald700) : null,
    borderRadius: BorderRadius.circular(radius),
  );
}

/// A rounded bar, filled for [share] of its length.
class ShareBar extends StatelessWidget {
  const ShareBar({super.key, required this.share, this.color});

  final double share;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final round = BorderRadius.circular(HiCoachShape.radiusPill);
    return ClipRRect(
      borderRadius: round,
      child: Container(
        height: 6,
        color: c.paper2,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: share.clamp(0.0, 1.0),
          child: Container(
            decoration: BoxDecoration(
              color: color ?? c.emerald600,
              borderRadius: round,
            ),
          ),
        ),
      ),
    );
  }
}
