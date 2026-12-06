import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/eyebrow.dart';
import 'reschedule_options.dart';

/// The name of a taken week from the API's line: "Sun 20 Dec is taken" is
/// the week "Sun 20 Dec". Shown as it is when the line has another shape.
String takenWeekName(TakenWeek week) =>
    week.line.replaceFirst(RegExp(r' is taken$'), '');

/// "Sun 20 Dec moves to Sat 19 Dec, 5:00 pm", or on the same day "Sun 20 Dec
/// moves to 8:00 am". The new time is the API's own suggestion or free slot.
String movedLine(TakenWeek week, DateTime startsAt) {
  final name = takenWeekName(week);
  final sg = SgFormat.toSingapore(startsAt);
  final time = SgFormat.time(sg);
  final day = SgFormat.day(sg);
  return day == name ? '$name moves to $time' : '$name moves to $day, $time';
}

/// What to do with the later weeks whose new time is taken, listed before the
/// series change is sent. [choices] holds a week's other time, or null for
/// "Skip this week" (the default, also for a week with no entry). Picking
/// another time asks the screen to open the week picker through [onChanged]
/// (`pickAnother` true); choosing to skip says so (`pickAnother` false).
class TakenWeeksSection extends StatelessWidget {
  const TakenWeeksSection({
    super.key,
    required this.weeks,
    required this.choices,
    required this.payerName,
    required this.onChanged,
  });

  final List<TakenWeek> weeks;

  /// By the week's usual date: its other time, or null to skip it.
  final Map<DateTime, DateTime?> choices;

  /// Who is told, for the caption ("Lisa").
  final String payerName;
  final void Function(TakenWeek week, {required bool pickAnother}) onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space12,
      children: [
        const HcEyebrow('Some weeks are taken at this time'),
        for (final week in weeks)
          _Week(
            week: week,
            moved: choices[week.date],
            onChanged: (pick) => onChanged(week, pickAnother: pick),
          ),
        Text(
          "Skipped weeks aren't charged. $payerName can pick another time "
          'for them.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
      ],
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({
    required this.week,
    required this.moved,
    required this.onChanged,
  });

  final TakenWeek week;
  final DateTime? moved;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space8),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space16,
              vertical: HiCoachShape.space4,
            ),
            child: Text(
              week.line,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
          ),
          _Option(
            label: 'Skip this week',
            selected: moved == null,
            onTap: () => onChanged(false),
          ),
          _Option(
            label: moved == null
                ? 'Pick another time'
                : movedLine(week, moved!),
            selected: moved != null,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space16),
          child: Row(
            spacing: HiCoachShape.space12,
            children: [
              ExcludeSemantics(
                child: Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 22,
                  color: selected ? c.emerald700 : c.grey,
                ),
              ),
              Expanded(
                child: Text(
                  label,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
