import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'whole_text.dart';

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
  const HcLessonActionBar({
    super.key,
    required this.actions,
    this.label = 'Lesson actions',
  });

  final List<HcLessonAction> actions;

  /// What a screen reader calls the row.
  final String label;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: label,
      child: LayoutBuilder(
        builder: (context, box) {
          // One row while every item is wide enough for the longest word of
          // any label, at this text size; else rows of the same column count,
          // so five actions on a phone sit 3 + 2 instead of splitting words.
          const gap = HiCoachShape.space8;
          final narrowest = itemWidthFor(context, [
            for (final a in actions) a.label,
          ]);
          var columns = actions.length;
          while (columns > 1 &&
              (box.maxWidth - gap * (columns - 1)) / columns < narrowest) {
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

  /// The narrowest an item may be: room for the longest word of [labels]
  /// ("cancellation", say) on one line at the reader's text size, and never
  /// under 72. A word is measured, not guessed, so "Weather cancellation" and
  /// 200% text don't break mid-word (coach screens audit, findings 1 and 3).
  static double itemWidthFor(BuildContext context, Iterable<String> labels) {
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final word in labels.expand((l) => l.split(' '))) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: drawnStyle(context, _labelStyle)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    // The item's side padding and its border, both sides.
    return math.max(72, widest.ceilToDouble() + 2 * (_sidePadding + 1));
  }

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
      radius: BorderRadius.circular(HiCoachShape.radiusMd),
      onTap: action.onTap,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        button: true,
        container: true,
        excludeSemantics: true,
        label: action.label,
        onTap: action.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: _sidePadding,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: pressed ? (action.danger ? c.paper2 : c.emerald50) : c.paper,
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
                style: _labelStyle.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const double _sidePadding = 4;

final TextStyle _labelStyle = HiCoachText.caption.copyWith(
  fontWeight: FontWeight.w600,
);
