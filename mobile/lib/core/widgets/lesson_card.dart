import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../format/sg_format.dart';
import '../models/lesson_card.dart';
import 'pressable.dart';
import 'status_chip.dart';

/// The series mark: a repeat icon plus the rule in words ("Every Sat").
/// Emerald 700 on light. Shown on every lesson that is part of a series.
class HcSeriesMark extends StatelessWidget {
  const HcSeriesMark({super.key, required this.weekday});

  final int weekday;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.emerald700;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.repeat, size: 14, color: color),
        const SizedBox(width: HiCoachShape.space4),
        Text(
          SgFormat.everyWeekday(weekday),
          style: HiCoachText.caption.copyWith(color: color),
        ),
      ],
    );
  }
}

/// One lesson at a glance (design/system/project/components/LessonCard):
/// time, who, place, the coach's private note, status and series mark.
/// Taller at larger text sizes; nothing is cut off.
class HcLessonCard extends StatelessWidget {
  const HcLessonCard({super.key, required this.lesson, this.onTap});

  final LessonCard lesson;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = SgFormat.toSingapore(lesson.startsAt);
    final note = lesson.privateNote?.split('\n').first.trim();
    final place = lesson.locationName;

    return HcPressable(
      onTap: onTap,
      builder: (context, pressed) => Semantics(
        button: onTap != null,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(HiCoachShape.space16),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: pressed ? c.emerald600 : c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SgFormat.time(start),
                        style: HiCoachText.price.copyWith(color: c.ink),
                      ),
                      Text(
                        SgFormat.length(lesson.duration),
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    ],
                  ),
                  const SizedBox(width: HiCoachShape.space16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lesson.whoLabel,
                          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                        ),
                        if (place != null)
                          _IconLine(icon: Icons.place_outlined, text: place),
                        if (note != null && note.isNotEmpty)
                          _IconLine(icon: Icons.lock_outline, text: note),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HiCoachShape.space12),
              Wrap(
                spacing: HiCoachShape.space12,
                runSpacing: HiCoachShape.space8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  HcStatusChip.forLesson(lesson),
                  if (lesson.series != null)
                    HcSeriesMark(weekday: lesson.series!.weekday),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconLine extends StatelessWidget {
  const _IconLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final grey = context.colors.grey;
    return Padding(
      padding: const EdgeInsets.only(top: HiCoachShape.space4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: grey),
          ),
          const SizedBox(width: HiCoachShape.space4),
          Expanded(
            child: Text(text, style: HiCoachText.label.copyWith(color: grey)),
          ),
        ],
      ),
    );
  }
}
