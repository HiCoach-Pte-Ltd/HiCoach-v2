import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'whole_text.dart';

/// One step "on your way", in the under-way look: icon on Emerald 50, the
/// count in words and, when [progress] is given, a bar
/// (design/system/project/components/MilestoneRow). [progress] is 0 to 1.
/// Put rows in an [HcList].
class HcMilestoneRow extends StatelessWidget {
  const HcMilestoneRow({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    this.progress,
  });

  final IconData icon;
  final String title;
  final String sub;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.emerald50,
                shape: BoxShape.circle,
              ),
              child: ExcludeSemantics(
                child: Icon(icon, size: 24, color: c.emerald700),
              ),
            ),
            const SizedBox(width: HiCoachShape.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HcWholeWords(
                    title,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: 2),
                  HcWholeWords(
                    sub,
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                  if (progress != null) ...[
                    const SizedBox(height: HiCoachShape.space4),
                    ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          HiCoachShape.radiusPill,
                        ),
                        child: Container(
                          height: 6,
                          color: c.emerald200,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            key: const ValueKey('milestone-bar-fill'),
                            widthFactor: progress!.clamp(0.0, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: c.emerald600,
                                borderRadius: BorderRadius.circular(
                                  HiCoachShape.radiusPill,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The `hc-list` container: Paper, 1px Line border, radius 20, hairlines
/// between rows.
class HcList extends StatelessWidget {
  const HcList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    const corner = Radius.circular(HiCoachShape.radiusLg);
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.paper, borderRadius: radius),
      // The edge is drawn over the rows, so a row with its own fill (a
      // holiday, busy time) never hides it (audit 002, finding 2).
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: radius,
      ),
      child: Column(
        // A row of short words starts at the left edge like the others.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(color: c.line),
            HcRowCorners(
              // The row's own key, so a row keeps its state when the list
              // changes.
              key: switch (children[i].key) {
                final key? => ValueKey(key),
                null => null,
              },
              corners: BorderRadius.vertical(
                top: i == 0 ? corner : Radius.zero,
                bottom: i == children.length - 1 ? corner : Radius.zero,
              ),
              child: children[i],
            ),
          ],
        ],
      ),
    );
  }
}
