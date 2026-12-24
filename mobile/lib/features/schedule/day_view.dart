import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/class_card.dart';
import '../../core/models/day_item.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/label_and_value.dart';
import '../rain/rain.dart';
import '../links/link_times.dart' show sgDateIso;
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
    required this.now,
    required this.onPickDay,
  });

  final ScheduleData data;

  /// The day shown, and today (both from [sgDay]).
  final DateTime day;
  final DateTime today;

  /// The time now, to find today's next lesson.
  final DateTime now;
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
    final items = DayItem.sorted(lessons, classes);
    // Today, the next lesson or class is marked as on Home (docs/brand.md,
    // "Colour means now or yes").
    final nextIndex = isToday ? DayItem.nextIndex(items, now) : -1;
    final cards = [
      for (final (i, item) in items.indexed)
        if (item.lesson case final l?)
          HcLessonCard(
            lesson: l,
            next: i == nextIndex,
            underWay: item.startedBy(now),
            quietWhenConfirmed: true,
            onTap: () => context.push(Routes.lesson(l.id)),
            onAskAboutRain: () => askAboutRain(context, l),
            onOfferPackage: switch (l.credit?.offer) {
              final offer? => () => context.push(
                Routes.packageSendTo(offer.learnerId, offer.payerId),
              ),
              null => null,
            },
          )
        else if (item.groupClass case final g?)
          HcClassCard(
            groupClass: g,
            next: i == nextIndex,
            underWay: item.startedBy(now),
            over: day.isBefore(today) || (isToday && !g.endsAt.isAfter(now)),
            onTap: () => context.push(Routes.groupClass(g.id)),
          ),
    ];
    final count = lessonsAndClasses(lessons.length, classes.length);
    final busy = [
      for (final b in data.busy)
        if (sgDay(b.startsAt) == day) b,
    ];
    final holiday = data.holidays
        .where((h) => !day.isBefore(h.startsOn) && !day.isAfter(h.endsOn))
        .firstOrNull;
    final title = isToday ? 'Today · ${SgFormat.day(day)}' : SgFormat.day(day);
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      children: [
        _WeekStepper(day: day, from: data.from, to: data.to, onPick: onPickDay),
        _Strip(
          monday: mondayOf(day),
          selected: day,
          today: today,
          data: data,
          onPick: onPickDay,
        ),
        const SizedBox(height: HiCoachShape.space16),
        if (count == null)
          HcSectionLabel(title)
        else
          HcLabelAndValue(
            oneStop: false,
            gap: 0,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            label: HcSectionLabel(title),
            value: Text(
              count,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ),
        const SizedBox(height: HiCoachShape.space8),
        if (holiday != null || busy.isNotEmpty) ...[
          HcList(
            children: [
              if (holiday != null) ScheduleHolidayRow(holiday: holiday),
              for (final b in busy)
                ScheduleBusyRow(busy: b, label: data.busyLabel, showDay: false),
            ],
          ),
          const SizedBox(height: HiCoachShape.space8),
        ],
        for (final (i, card) in cards.indexed) ...[
          if (i > 0) const SizedBox(height: HiCoachShape.space8),
          card,
        ],
        if (lessons.any((l) => l.rain != null) ||
            classes.any((g) => g.rain != null))
          const RainCredit(),
        if (cards.isEmpty) ...[
          // A holiday's own row says why there is nothing on.
          if (holiday == null)
            HcEmptyStateCard(
              title: day.isBefore(today) || busy.isNotEmpty
                  ? 'No lessons'
                  : 'Free day',
              text: '',
              actionLabel: day.isBefore(today) ? null : 'Send a lesson link',
              onAction: () => context.go(
                Routes.lessonLinkFrom(1, date: isToday ? null : sgDateIso(day)),
              ),
            ),
        ] else if (isToday)
          Padding(
            padding: const EdgeInsets.only(top: HiCoachShape.space8),
            child: Text(
              'No more lessons today',
              textAlign: TextAlign.center,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
          ),
      ],
    );
  }
}

/// The week on show ("Mon 14 – Sun 20 Dec") between arrows that move Day
/// view a week back or on, to the same weekday, within the weeks Schedule
/// loaded ([from] to [to]).
class _WeekStepper extends StatelessWidget {
  const _WeekStepper({
    required this.day,
    required this.from,
    required this.to,
    required this.onPick,
  });

  final DateTime day;
  final DateTime from;
  final DateTime to;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final monday = mondayOf(day);
    final canGoBack = monday.isAfter(mondayOf(from));
    final canGoOn = monday.isBefore(mondayOf(to));
    void step(int days) {
      final d = addDays(day, days);
      onPick(d.isBefore(from) ? from : (d.isAfter(to) ? to : d));
    }

    return Row(
      children: [
        IconButton(
          tooltip: 'Previous week',
          onPressed: canGoBack ? () => step(-7) : null,
          icon: Icon(
            Symbols.chevron_left_rounded,
            color: canGoBack ? c.ink : c.grey2,
          ),
        ),
        Expanded(
          child: Text(
            dayRange(monday, addDays(monday, 6)),
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
        IconButton(
          tooltip: 'Next week',
          onPressed: canGoOn ? () => step(7) : null,
          icon: Icon(
            Symbols.chevron_right_rounded,
            color: canGoOn ? c.ink : c.grey2,
          ),
        ),
      ],
    );
  }
}

/// The seven days of one week, Monday first, each with a dot for every lesson
/// and class it has.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.monday,
    required this.selected,
    required this.today,
    required this.data,
    required this.onPick,
  });

  final DateTime monday;
  final DateTime selected;
  final DateTime today;
  final ScheduleData data;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: _scalerFor(context, box.maxWidth)),
      child: Builder(builder: _days),
    ),
  );

  /// With large text every day is drawn at the size that fits the widest, so
  /// that the seven stay alike: each on its own, "Fri" was larger than "Thu".
  TextScaler _scalerFor(BuildContext context, double width) {
    final asked = MediaQuery.textScalerOf(context);
    if (!HcLayout.largeTextOf(context)) return asked;
    // Seven days, 4 between them, a 1px edge at each side of one.
    final room = (width - 6 * HiCoachShape.space4) / 7 - 2;
    var widest = 0.0;
    for (var i = 0; i < 7; i++) {
      final d = addDays(monday, i);
      for (final (words, style) in [
        (SgFormat.day(d).split(' ').first, HiCoachText.caption),
        ('${d.day}', HiCoachText.price),
      ]) {
        final painter = TextPainter(
          text: TextSpan(text: words, style: drawnStyle(context, style)),
          textDirection: TextDirection.ltr,
        )..layout();
        widest = math.max(widest, painter.width);
        painter.dispose();
      }
    }
    return TextScaler.linear(math.min(asked.scale(1), room / widest));
  }

  Widget _days(BuildContext context) {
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
                final lessons = data.lessons
                    .where((l) => sgDay(l.startsAt) == d)
                    .length;
                final classes = data.groupClasses
                    .where((g) => sgDay(g.startsAt) == d)
                    .length;
                return HcTapSemantics(
                  button: true,
                  selected: isSelected,
                  label: [
                    SgFormat.day(d),
                    if (isToday) 'today',
                    ?lessonsAndClasses(lessons, classes),
                  ].join(', '),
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
                          // Whole, drawn smaller at large text, not "1 / 4".
                          HcWholeText(
                            name,
                            alignment: Alignment.center,
                            style: HiCoachText.caption.copyWith(
                              color: isSelected && !pressed ? c.ink : c.grey,
                            ),
                          ),
                          HcWholeText(
                            '${d.day}',
                            alignment: Alignment.center,
                            style: HiCoachText.price.copyWith(color: c.ink),
                          ),
                          const SizedBox(height: 2),
                          LessonDots(
                            lessons + classes,
                            color: isSelected && !pressed
                                ? c.ink
                                : c.emerald700,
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
