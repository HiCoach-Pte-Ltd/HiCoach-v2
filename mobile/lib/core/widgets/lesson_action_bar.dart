import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';

/// One action of the [HcLessonActionBar]: an icon over its word.
class HcLessonAction {
  const HcLessonAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The destructive action (Cancel): Danger icon and word.
  final bool danger;
}

/// A lesson's actions in one row, each an icon over its word, the destructive
/// one last (design/system/project/components/LessonActionBar). Shows only the
/// actions it is given; nothing when there are none. The words wrap rather than
/// being cut off.
class HcLessonActionBar extends StatelessWidget {
  const HcLessonActionBar({super.key, required this.actions});

  final List<HcLessonAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: 'Lesson actions',
      child: LayoutBuilder(
        builder: (context, box) {
          // One row while every item is wide enough for its longest word
          // ("Reschedule"); else rows of the same column count, so five
          // actions on a phone sit 3 + 2 instead of splitting words.
          const gap = HiCoachShape.space8;
          var columns = actions.length;
          while (columns > 1 &&
              (box.maxWidth - gap * (columns - 1)) / columns < minItemWidth) {
            columns--;
          }
          // Balance the rows: five that fit four a row sit 3 + 2, not 4 + 1.
          final rows = (actions.length / columns).ceil();
          columns = (actions.length / rows).ceil();
          return Column(
            spacing: gap,
            children: [
              for (var i = 0; i < actions.length; i += columns)
                _row(actions.skip(i).take(columns).toList(), columns),
            ],
          );
        },
      ),
    );
  }

  /// The narrowest an item may be: room for "Reschedule" in the caption face.
  static const double minItemWidth = 72;

  // Every item as tall as the tallest, so a wrapped word lines the row up.
  Widget _row(List<HcLessonAction> row, int columns) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        for (final a in row) Expanded(child: _Item(action: a)),
        for (var i = row.length; i < columns; i++) const Spacer(),
      ],
    ),
  );
}

class _Item extends StatelessWidget {
  const _Item({required this.action});

  final HcLessonAction action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = action.danger ? c.danger : c.ink;
    return HcPressable(
      onTap: action.onTap,
      builder: (context, pressed) => Semantics(
        button: true,
        container: true,
        excludeSemantics: true,
        label: action.label,
        onTap: action.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          decoration: BoxDecoration(
            color: pressed ? (action.danger ? c.paper : c.emerald50) : c.paper2,
            border: Border.all(
              color: pressed
                  ? (action.danger ? c.danger : c.emerald600)
                  : c.line,
            ),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: HiCoachShape.space4,
            children: [
              Icon(action.icon, size: 22, color: color),
              Text(
                action.label,
                textAlign: TextAlign.center,
                style: HiCoachText.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
