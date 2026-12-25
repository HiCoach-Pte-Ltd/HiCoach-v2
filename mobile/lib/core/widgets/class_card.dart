import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';
import '../models/class_card.dart';
import 'lesson_card.dart' show HcIconLine, HcRainLine;
import 'one_height.dart';
import 'pressable.dart';
import 'status_chip.dart';
import 'time_block.dart';
import 'whole_text.dart';

/// "Group class · 2 of 4 joined" ("Weekly class · ..." for a class that
/// repeats), with people for a class that holds its time and an hourglass for
/// a one-off class still waiting for its first student. Emerald 700 when the
/// class is on, Grey while it waits or once it is [over].
class HcClassMark extends StatelessWidget {
  const HcClassMark({super.key, required this.groupClass, this.over = false});

  final ClassCard groupClass;
  final bool over;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final held = groupClass.held;
    final color = held && !over ? c.emerald700 : c.grey;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          held ? Symbols.groups_rounded : Symbols.hourglass_empty_rounded,
          size: 14,
          color: color,
        ),
        const SizedBox(width: HiCoachShape.space4),
        Flexible(
          child: Text(
            '${groupClass.weekly ? 'Weekly class' : 'Group class'} · '
            '${groupClass.joinedLine}',
            style: HiCoachText.caption.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// One group class at a glance, drawn like a lesson card (`HcLessonCard`):
/// time, the class's name, place, and how many have joined.
///
/// The time block follows docs/brand.md, "Colour means now or yes": Emerald
/// 500 for the [next] thing on, Emerald 50 for a class that holds its time
/// (one with a student in it, or a weekly class), Paper 2 for a one-off class
/// nobody has joined yet (it does not hold the time) or one that is [over].
class HcClassCard extends StatelessWidget {
  const HcClassCard({
    super.key,
    required this.groupClass,
    this.onTap,
    this.next = false,
    this.underWay = false,
    this.over = false,
  });

  final ClassCard groupClass;
  final VoidCallback? onTap;

  /// The coach's next lesson or class: solid Emerald 500 with "Next".
  final bool next;

  /// It has started: [next] then says "Now".
  final bool underWay;

  /// The class has ended.
  final bool over;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = HcLayout.largeTextOf(context);
    // Beside the class the time block is as tall as it.
    Widget oneHeight(Widget card) => large ? card : HcOneHeight(child: card);
    final rain = groupClass.rain;
    final (blockFill, timeColor, lengthColor) = next
        ? (c.emerald500, c.ink, c.ink)
        : groupClass.held && !over
        ? (c.emerald50, c.emerald800, c.emerald800)
        : (c.paper2, over ? c.grey : c.ink, c.grey);

    return HcPressable(
      onTap: onTap,
      tapInBuilder: true,
      radius: BorderRadius.circular(HiCoachShape.radiusLg),
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: onTap != null,
        onTap: onTap,
        child: Container(
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: pressed ? c.emerald600 : c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          // Drawn again over the time block, whose square corners would hide
          // the border's round ones.
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: pressed ? c.emerald600 : c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          // With large text the time goes above the class, as on a lesson card.
          child: oneHeight(
            Flex(
              direction: large ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HcTimeBlock(
                  key: const ValueKey('class-time-block'),
                  startsAt: groupClass.startsAt,
                  duration: groupClass.duration,
                  fill: blockFill,
                  timeColor: timeColor,
                  lengthColor: lengthColor,
                  next: next,
                  underWay: underWay,
                  above: large,
                ),
                Expanded(
                  flex: large ? 0 : 1,
                  child: Padding(
                    padding: const EdgeInsets.all(HiCoachShape.space16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The status beside the name, as on a lesson card.
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: HiCoachShape.space8,
                            runSpacing: HiCoachShape.space4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              HcWholeWords(
                                groupClass.title,
                                style: HiCoachText.bodyStrong.copyWith(
                                  color: c.ink,
                                ),
                              ),
                              if (StatusChipKind.forClass(groupClass)
                                  case final kind?)
                                HcStatusChip(kind: kind),
                            ],
                          ),
                        ),
                        HcIconLine(
                          icon: Symbols.location_on_rounded,
                          text: groupClass.placeLine,
                          textColor: c.grey,
                        ),
                        if (rain != null) HcRainLine(rain: rain),
                        const SizedBox(height: HiCoachShape.space12),
                        HcClassMark(groupClass: groupClass, over: over),
                      ],
                    ),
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
