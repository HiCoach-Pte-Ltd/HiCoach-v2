import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';
import 'whole_text.dart';

/// Fills an empty section with a calm line, never a zero
/// (design/system/project/components/EmptyStateCard). Emerald 50 fill, radius
/// 20. The icon is optional, and so is the action (a good-news line has none).
/// [row] puts the action beside the words, as the day-one Home draws the money
/// card (design/canvas/project/Home-new-coach.dc.html).
class HcEmptyStateCard extends StatelessWidget {
  const HcEmptyStateCard({
    super.key,
    required this.title,
    required this.text,
    this.icon,
    this.sectionLabel,
    this.actionLabel,
    this.onAction,
    this.buttons = const [],
    this.row = false,
  });

  final IconData? icon;
  final bool row;

  /// The section's name ("Today"), when the card stands in for a section.
  final String? sectionLabel;
  final String title;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Two ways on, where one [actionLabel] isn't enough. Not with [row].
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hasAction = actionLabel != null && onAction != null;
    final action = hasAction
        ? TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: HcWholeWords(actionLabel!)),
                const SizedBox(width: HiCoachShape.space4),
                const Icon(Symbols.chevron_right_rounded, size: 20),
              ],
            ),
          )
        : null;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sectionLabel != null) ...[
          Text(
            sectionLabel!,
            style: HiCoachText.labelStrong.copyWith(color: c.emerald800),
          ),
          const SizedBox(height: HiCoachShape.space4),
        ],
        HcWholeWords(title, style: HiCoachText.title2.copyWith(color: c.ink)),
        if (text.isNotEmpty) ...[
          const SizedBox(height: HiCoachShape.space4),
          HcWholeWords(text, style: HiCoachText.label.copyWith(color: c.grey)),
        ],
      ],
    );
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(HiCoachShape.space20),
        decoration: BoxDecoration(
          color: c.emerald50,
          border: Border.all(color: c.emerald100),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        // With large text the action goes under the words: beside it they had
        // too little room for "S$380.60".
        child: row && !HcLayout.largeTextOf(context)
            ? Row(
                children: [
                  Expanded(child: words),
                  if (action != null) ...[
                    const SizedBox(width: HiCoachShape.space12),
                    action,
                  ],
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.paper,
                        border: Border.all(color: c.emerald100),
                        borderRadius: BorderRadius.circular(
                          HiCoachShape.radiusMd,
                        ),
                      ),
                      child: Icon(icon, size: 24, color: c.emerald700),
                    ),
                    const SizedBox(height: HiCoachShape.space12),
                  ],
                  words,
                  ?action,
                  if (buttons.isNotEmpty) ...[
                    const SizedBox(height: HiCoachShape.space16),
                    Wrap(
                      spacing: HiCoachShape.space8,
                      runSpacing: HiCoachShape.space8,
                      children: buttons,
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
