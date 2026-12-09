import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/class_card.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/new_lesson_button.dart';
import '../../core/widgets/pressable.dart';
import '../rain/rain.dart';
import 'schedule_models.dart';
import 'week_view.dart';

/// One day: a strip for its week, then the day's lessons and group classes
/// in time order
/// (design/canvas/project/Schedule-day.dc.html).
class DayView extends StatelessWidget {
  const DayView({
    super.key,
    required this.data,
    required this.day,
    required this.today,
    required this.onPickDay,
  });

  final ScheduleData data;

  /// The day shown, and today (both from [sgDay]).
  final DateTime day;
  final DateTime today;
  final ValueChanged<DateTime> onPickDay;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isToday = day == today;
    final lessons = [
      for (final l in data.lessons)
        if (sgDay(l.startsAt) == day) l,
    ];
    final classes = [
      for (final g in data.groupClasses)
        if (sgDay(g.startsAt) == day) g,
    ];
    // Lessons and classes together, by start time.
    final cards = <(DateTime, Widget)>[
      for (final l in lessons)
        (
          l.startsAt,
          HcLessonCard(
            lesson: l,
            onTap: () => context.push(Routes.lesson(l.id)),
            onAskAboutRain: () => askAboutRain(context, l),
            onOfferPackage: switch (l.credit?.offer) {
              final offer? => () => context.push(
                Routes.packageSendTo(offer.learnerId, offer.payerId),
              ),
              null => null,
            },
          ),
        ),
      for (final g in classes)
        (
          g.startsAt,
          HcClassCard(
            groupClass: g,
            over: day.isBefore(today),
            onTap: () => context.push(Routes.groupClass(g.id)),
          ),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final count = lessonsAndClasses(lessons.length, classes.length);
    final busy = [
      for (final b in data.busy)
        if (sgDay(b.startsAt) == day) b,
    ];
    final holiday = data.holidays
        .where((h) => !day.isBefore(h.startsOn) && !day.isAfter(h.endsOn))
        .firstOrNull;
    final title = isToday ? 'Today · ${SgFormat.day(day)}' : SgFormat.day(day);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space20 + NewLessonButton.clearance,
      ),
      children: [
        _Strip(
          monday: mondayOf(day),
          selected: day,
          today: today,
          onPick: onPickDay,
        ),
        const SizedBox(height: HiCoachShape.space16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: HcSectionLabel(title)),
            if (count != null)
              Text(count, style: HiCoachText.caption.copyWith(color: c.grey)),
          ],
        ),
        const SizedBox(height: HiCoachShape.space8),
        if (holiday != null || busy.isNotEmpty) ...[
          HcList(
            children: [
              if (holiday != null) ScheduleHolidayRow(holiday: holiday),
              for (final b in busy) ScheduleBusyRow(busy: b, showDay: false),
            ],
          ),
          const SizedBox(height: HiCoachShape.space8),
        ],
        for (final (i, card) in cards.indexed) ...[
          if (i > 0) const SizedBox(height: HiCoachShape.space8),
          card.$2,
        ],
        if (lessons.any((l) => l.rain != null) ||
            classes.any((g) => g.rain != null))
          const RainCredit(),
        if (cards.isEmpty)
          Column(
            children: [
              const _Note('Free day'),
              TextButton(
                onPressed: () => context.go(Routes.lessonLinkFrom(1)),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: const Text('Send a lesson link'),
              ),
            ],
          )
        else if (isToday)
          const Padding(
            padding: EdgeInsets.only(top: HiCoachShape.space8),
            child: _Note('No more lessons today'),
          ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: HiCoachText.caption.copyWith(color: context.colors.grey),
  );
}

/// The seven days of one week, Monday first.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.monday,
    required this.selected,
    required this.today,
    required this.onPick,
  });

  final DateTime monday;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      spacing: HiCoachShape.space4,
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(
              builder: (context) {
                final d = addDays(monday, i);
                final isSelected = d == selected;
                final isToday = d == today;
                final name = SgFormat.day(d).split(' ').first;
                return Semantics(
                  button: true,
                  selected: isSelected,
                  label: isToday
                      ? '${SgFormat.day(d)}, today'
                      : SgFormat.day(d),
                  excludeSemantics: true,
                  onTap: () => onPick(d),
                  child: HcPressable(
                    onTap: () => onPick(d),
                    radius: BorderRadius.circular(HiCoachShape.radiusMd),
                    builder: (context, pressed) => Container(
                      constraints: const BoxConstraints(minHeight: 56),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: pressed
                            ? c.emerald50
                            : (isSelected ? c.emerald500 : c.paper),
                        border: Border.all(
                          color: pressed
                              ? c.emerald600
                              : isSelected
                              ? c.emerald500
                              : (isToday ? c.ink : c.paper),
                        ),
                        borderRadius: BorderRadius.circular(
                          HiCoachShape.radiusMd,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            name,
                            style: HiCoachText.caption.copyWith(
                              color: isSelected && !pressed ? c.ink : c.grey,
                            ),
                          ),
                          Text(
                            '${d.day}',
                            style: HiCoachText.price.copyWith(color: c.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
