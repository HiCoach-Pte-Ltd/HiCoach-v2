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
      // Every item as tall as the tallest, so a wrapped word lines the row up.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space8,
          children: [
            for (final a in actions) Expanded(child: _Item(action: a)),
          ],
        ),
      ),
    );
  }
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
