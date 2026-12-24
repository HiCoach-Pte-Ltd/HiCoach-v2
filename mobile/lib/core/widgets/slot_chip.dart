import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'status_chip.dart' show HcDashedBorderPainter;

/// How a [HcSlotChip] looks and whether it can be picked.
enum SlotChipState {
  free,
  chosen,
  blocked,

  /// Free, but not now: it overlaps a time already chosen, or as many as can
  /// be asked for are chosen. Grey on Paper 2, not struck through.
  off,
}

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
    this.freeNote,
    this.semanticLabel,
    this.onTap,
    this.onTapBlocked,
  });

  /// "9:00 am".
  final String time;
  final SlotChipState state;

  /// The reason under a blocked time ("Priya Lim"); ignored when chosen.
  final String? note;

  /// A word under a time that can be picked ("Busy for you").
  final String? freeNote;

  /// What a screen reader says, "8:00 am, Priya Lim's lesson".
  final String? semanticLabel;

  /// Ignored on a blocked chip.
  final VoidCallback? onTap;

  /// A blocked chip that says why it can't be had when tapped.
  final VoidCallback? onTapBlocked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusMd);
    final blocked = state == SlotChipState.blocked;
    final chosen = state == SlotChipState.chosen;
    final off = state == SlotChipState.off;
    final tap = blocked
        ? onTapBlocked
        : off
        ? null
        : onTap;
    return HcTapSemantics(
      button: true,
      selected: chosen,
      enabled: blocked ? tap != null : !off,
      label: semanticLabel ?? (chosen ? '$time, chosen' : time),
      excludeSemantics: true,
      onTap: tap,
      child: HcPressable(
        radius: radius,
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
              color: blocked || off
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
                          : off
                          ? c.line
                          : c.grey,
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
                    color: blocked || off ? c.grey : c.ink,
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
                else if ((blocked ? note : freeNote) case final words?)
                  Text(
                    words,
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
