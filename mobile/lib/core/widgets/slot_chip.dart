import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'status_chip.dart' show HcDashedBorderPainter;

/// How a [HcSlotChip] looks and whether it can be picked.
enum SlotChipState { free, chosen, blocked }

/// One start time to pick (design/system/project/components/SlotChip): free,
/// chosen (a check and the word "Chosen") or blocked (dashed, the time struck
/// through, the reason in words under it when there is one). State is never
/// colour alone. Only a free chip takes taps; a chosen one is tapped to
/// choose again, which does nothing new.
class HcSlotChip extends StatelessWidget {
  const HcSlotChip({
    super.key,
    required this.time,
    required this.state,
    this.note,
    this.semanticLabel,
    this.onTap,
  });

  /// "9:00 am".
  final String time;
  final SlotChipState state;

  /// The reason under a blocked time ("Priya Lim"); ignored when chosen.
  final String? note;

  /// What a screen reader says, "8:00 am, Priya Lim's lesson".
  final String? semanticLabel;

  /// Null for a blocked chip.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusMd);
    final blocked = state == SlotChipState.blocked;
    final chosen = state == SlotChipState.chosen;
    final tap = blocked ? null : onTap;
    return Semantics(
      button: true,
      selected: chosen,
      enabled: !blocked,
      label: semanticLabel ?? (chosen ? '$time, chosen' : time),
      excludeSemantics: true,
      onTap: tap,
      child: HcPressable(
        onTap: tap,
        builder: (context, pressed) => CustomPaint(
          foregroundPainter: blocked
              ? HcDashedBorderPainter(color: c.grey2, radius: radius)
              : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: EdgeInsets.symmetric(
              horizontal: chosen ? 1 : 2,
              vertical: chosen ? 3 : 4,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: blocked
                  ? c.paper2
                  : (chosen || pressed)
                  ? c.emerald50
                  : c.paper,
              border: blocked
                  ? null
                  : Border.all(
                      color: pressed
                          ? c.emerald600
                          : chosen
                          ? c.emerald700
                          : c.line,
                      width: chosen ? 2 : 1,
                    ),
              borderRadius: radius,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  time,
                  textAlign: TextAlign.center,
                  style: HiCoachText.bodyStrong.copyWith(
                    color: blocked ? c.grey : c.ink,
                    decoration: blocked ? TextDecoration.lineThrough : null,
                    decorationColor: c.grey,
                  ),
                ),
                if (chosen)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      Icon(
                        Symbols.check_rounded,
                        size: 12,
                        color: c.emerald800,
                      ),
                      Text(
                        'Chosen',
                        style: HiCoachText.caption.copyWith(
                          color: c.emerald800,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  )
                else if (blocked && note != null)
                  Text(
                    note!,
                    textAlign: TextAlign.center,
                    style: HiCoachText.caption.copyWith(
                      color: c.grey,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
