import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/class_card.dart';
import '../../core/models/lesson_card.dart';
import '../../core/widgets/day_strip.dart' show HcWeekdayHeads;
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/time_block.dart';
import 'schedule_models.dart';

/// The Singapore date of an instant, as midnight UTC of that date (read year,
/// month, day and weekday from it directly).
DateTime sgDay(DateTime instant) {
  final sg = SgFormat.toSingapore(instant);
  return DateTime.utc(sg.year, sg.month, sg.day);
}

/// The Monday of the week that holds [day] (a date from [sgDay]).
DateTime mondayOf(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day - (day.weekday - 1));

DateTime addDays(DateTime day, int days) =>
    DateTime.utc(day.year, day.month, day.day + days);

/// "Thu 24 – Sun 27 Dec" when both ends are in one month, else
/// "Mon 28 Dec – Sun 3 Jan"; one day alone is "Thu 24 Dec".
String dayRange(DateTime from, DateTime to) {
  if (from == to) return SgFormat.day(from);
  if (from.month == to.month && from.year == to.year) {
    return '${_weekdayAndDate(from)} – ${SgFormat.day(to)}';
  }
  return '${SgFormat.day(from)} – ${SgFormat.day(to)}';
}

/// "Sat 12" (no month) from "Sat 12 Dec".
String _weekdayAndDate(DateTime day) =>
    SgFormat.day(day).split(' ').take(2).join(' ');

bool _sameDay(DateTime a, DateTime b) => a == b;

bool _isHoliday(List<ScheduleHoliday> holidays, DateTime day) =>
    holidays.any((h) => !day.isBefore(h.startsOn) && !day.isAfter(h.endsOn));

/// The four-week grid, then each week's lessons, calendar busy time and
/// holiday (design/canvas/project/Schedule-week.dc.html). The grid is composed
/// here: it joins the design system when a second screen needs it.
class WeekView extends StatelessWidget {
  const WeekView({
    super.key,
    required this.data,
    required this.today,
    required this.onPickDay,
  });

  final ScheduleData data;

  /// Today's Singapore date (from [sgDay]).
  final DateTime today;

  /// Open a day in Day view.
  final ValueChanged<DateTime> onPickDay;

  @override
  Widget build(BuildContext context) {
    final first = mondayOf(data.from);
    final lastMonday = mondayOf(data.to);
    final weekCount = lastMonday.difference(first).inDays ~/ 7 + 1;
    final mondays = [for (var i = 0; i < weekCount; i++) addDays(first, 7 * i)];
    final calendar = [
      _Grid(data: data, today: today, mondays: mondays, onPickDay: onPickDay),
      // On one line, or each on its own where the three don't fit; never two
      // and one.
      OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: HiCoachShape.space4,
        children: [
          for (final (label, page) in const [
            ('Set a holiday', Routes.holidayWho),
            ('Your holidays', Routes.holidays),
            ('Students away', Routes.studentsAway),
          ])
            TextButton(
              onPressed: () => context.push(page),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space4,
                ),
              ),
              child: Text(label),
            ),
        ],
      ),
    ];
    if (HcLayout.wideOf(context) && MediaQuery.sizeOf(context).width >= 860) {
      // On a computer: the calendar beside the weeks' lessons.
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 420,
                child: HcPageList(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space32,
                    HiCoachShape.space20,
                    0,
                    HiCoachShape.space20,
                  ),
                  children: calendar,
                ),
              ),
              const SizedBox(width: HiCoachShape.space24),
              Expanded(
                child: HcPageList(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    0,
                    HiCoachShape.space32,
                    HiCoachShape.space20,
                  ),
                  children: [
                    for (final monday in mondays) ...[
                      const SizedBox(height: HiCoachShape.space20),
                      _Week(data: data, monday: monday, today: today),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      children: [
        ...calendar,
        for (final monday in mondays) ...[
          const SizedBox(height: HiCoachShape.space20),
          _Week(data: data, monday: monday, today: today),
        ],
      ],
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.data,
    required this.today,
    required this.mondays,
    required this.onPickDay,
  });

  final ScheduleData data;
  final DateTime today;
  final List<DateTime> mondays;
  final ValueChanged<DateTime> onPickDay;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: HiCoachShape.space12,
        horizontal: HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HiCoachShape.space8,
              0,
              HiCoachShape.space8,
              HiCoachShape.space4,
            ),
            child: HcLabelAndValue(
              oneStop: false,
              gap: 0,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              label: Text(
                '${SgFormat.day(mondays.first)} – '
                '${SgFormat.day(addDays(mondays.last, 6))}',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              value: Text(
                '${mondays.length} weeks',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ),
          ),
          const HcWeekdayHeads(),
          LayoutBuilder(
            builder: (context, box) {
              // One size for every number, the largest that keeps "22" off
              // "23" with large text on a small phone, as for a holiday.
              final scaler = scalerToFit(
                context,
                [for (var d = 1; d <= 31; d++) '$d'],
                drawnStyle(
                  context,
                  DefaultTextStyle.of(context).style.merge(_Cell.style),
                ),
                box.maxWidth / 7 - HiCoachShape.space8,
              );
              return Column(
                children: [
                  for (final monday in mondays)
                    _GridWeek(grid: this, monday: monday, scaler: scaler),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HiCoachShape.space8,
              HiCoachShape.space8,
              HiCoachShape.space8,
              0,
            ),
            child: ExcludeSemantics(
              child: Wrap(
                spacing: HiCoachShape.space16,
                runSpacing: HiCoachShape.space4,
                children: [
                  _Legend(
                    mark: _Dot(color: c.emerald700),
                    label: 'A lesson or class',
                  ),
                  _Legend(
                    mark: Container(
                      width: 14,
                      height: 10,
                      decoration: BoxDecoration(
                        color: c.paper2,
                        border: Border.all(color: c.grey2),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    label: 'Holiday',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.mark, required this.label});

  final Widget mark;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      mark,
      const SizedBox(width: 6),
      // Wraps with large text rather than running past the screen's edge.
      Flexible(
        child: Text(
          label,
          style: HiCoachText.caption.copyWith(color: context.colors.grey),
        ),
      ),
    ],
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 5,
    height: 5,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _GridWeek extends StatelessWidget {
  const _GridWeek({
    required this.grid,
    required this.monday,
    required this.scaler,
  });

  final _Grid grid;
  final DateTime monday;

  /// The size of the days' numbers.
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) {
    final holidays = grid.data.holidays;
    final days = [for (var i = 0; i < 7; i++) addDays(monday, i)];
    // Runs of holiday days share one dashed block; other days stand alone.
    final children = <Widget>[];
    var i = 0;
    while (i < 7) {
      final off = _isHoliday(holidays, days[i]);
      var j = i;
      while (j < 7 && _isHoliday(holidays, days[j]) == off) {
        j++;
        if (!off) break;
      }
      final cells = [
        for (var k = i; k < j; k++)
          Expanded(
            child: _Cell(
              day: days[k],
              today: grid.today,
              lessons: grid.data.lessons
                  .where((l) => sgDay(l.startsAt) == days[k])
                  .length,
              classes: grid.data.groupClasses
                  .where((g) => sgDay(g.startsAt) == days[k])
                  .length,
              holiday: off,
              scaler: scaler,
              onTap: () => grid.onPickDay(days[k]),
            ),
          ),
      ];
      children.add(
        off
            ? Expanded(
                flex: j - i,
                child: _HolidayBlock(cells: cells),
              )
            : cells.single,
      );
      i = j;
    }
    return Row(children: children);
  }
}

class _HolidayBlock extends StatelessWidget {
  const _HolidayBlock({required this.cells});

  final List<Widget> cells;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);
    return CustomPaint(
      foregroundPainter: HcDashedBorderPainter(color: c.grey2, radius: radius),
      child: DecoratedBox(
        decoration: BoxDecoration(color: c.paper2, borderRadius: radius),
        child: Stack(
          children: [
            Row(children: cells),
            // Not with large text: the word would lie over the days' numbers.
            // The legend under the weeks says what the dashed block is.
            if (!HcLayout.crowdedOf(context))
              Positioned(
                left: 2,
                right: 2,
                bottom: HiCoachShape.space4,
                // One day on a narrow phone is a little narrower than the word.
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Holiday',
                      style: HiCoachText.caption.copyWith(
                        color: c.grey,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.day,
    required this.today,
    required this.lessons,
    required this.classes,
    required this.holiday,
    required this.scaler,
    required this.onTap,
  });

  final DateTime day;
  final DateTime today;
  final int lessons;

  /// Group classes that day; each has a dot, like a lesson.
  final int classes;
  final bool holiday;
  final TextScaler scaler;
  final VoidCallback onTap;

  static final style = HiCoachText.label.copyWith(fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isToday = _sameDay(day, today);
    // The first of a month also says the month, as the design draws it ("1 Jan",
    // in the caption size). Not today: it doesn't fit in the circle.
    final withMonth = day.day == 1 && !isToday;
    final label = [
      SgFormat.day(day),
      if (isToday) 'today',
      if (holiday) 'holiday',
      ?lessonsAndClasses(lessons, classes),
    ].join(', ');
    return HcTapSemantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        radius: BorderRadius.circular(HiCoachShape.radiusSm),
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : null,
            borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
          ),
          child: Column(
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                alignment: Alignment.center,
                decoration: isToday
                    ? BoxDecoration(color: c.emerald500, shape: BoxShape.circle)
                    : null,
                // Clear of a holiday's dashed line beside it.
                padding: EdgeInsets.symmetric(horizontal: withMonth ? 3 : 0),
                // Drawn smaller rather than split when a seventh of the
                // width is too narrow (200% text).
                child: HcWholeText(
                  alignment: Alignment.center,
                  withMonth
                      ? '1 ${SgFormat.day(day).split(' ').last}'
                      : '${day.day}',
                  textScaler: withMonth ? null : scaler,
                  style:
                      (withMonth
                              ? HiCoachText.caption.copyWith(
                                  fontWeight: FontWeight.w600,
                                )
                              : style)
                          .copyWith(
                            color: holiday && !isToday ? c.grey : c.ink,
                          ),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 5,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    for (var i = 0; i < (lessons + classes).clamp(0, 3); i++)
                      _Dot(color: c.emerald700),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One entry of a week, in time order.
class _Entry {
  _Entry(this.sortKey, this.widget);

  final DateTime sortKey;
  final Widget widget;
}

class _Week extends StatelessWidget {
  const _Week({required this.data, required this.monday, required this.today});

  final ScheduleData data;
  final DateTime monday;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final sunday = addDays(monday, 6);
    bool inWeek(DateTime day) => !day.isBefore(monday) && !day.isAfter(sunday);
    final thisWeek = inWeek(today);
    // Upcoming starts at today: the days before it are under Completed and,
    // from the grid, in Day view.
    final from = thisWeek ? today : monday;
    final title = '${thisWeek ? 'This week · ' : ''}${dayRange(from, sunday)}';
    bool shown(DateTime day) => inWeek(day) && !day.isBefore(from);

    final entries = <_Entry>[
      for (final l in data.lessons)
        if (shown(sgDay(l.startsAt)) || (inWeek(sgDay(l.startsAt)) && _asks(l)))
          _Entry(
            SgFormat.toSingapore(l.startsAt),
            _LessonRow(lesson: l, monday: monday, today: today),
          ),
      for (final g in data.groupClasses)
        if (shown(sgDay(g.startsAt)))
          _Entry(
            SgFormat.toSingapore(g.startsAt),
            _ClassRow(groupClass: g, monday: monday, over: g.ended != null),
          ),
      for (final b in data.busy)
        if (shown(sgDay(b.endsAt)) && inWeek(sgDay(b.startsAt)))
          _Entry(
            SgFormat.toSingapore(b.startsAt),
            ScheduleBusyRow(busy: b, label: data.busyLabel, showDay: true),
          ),
      // A holiday shows once, in the first week it reaches in this range.
      for (final h in data.holidays)
        if (!h.endsOn.isBefore(from) &&
            inWeek(h.startsOn.isBefore(data.from) ? data.from : h.startsOn))
          _Entry(h.startsOn, ScheduleHolidayRow(holiday: h)),
    ]..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HcSectionLabel(title),
        const SizedBox(height: HiCoachShape.space8),
        if (entries.isEmpty)
          HcEmptyStateCard(
            // The week began before today, and only the days left are free.
            title: from != monday ? 'Nothing more this week' : 'Free week',
            text: '',
            actionLabel: 'Send a lesson link',
            onAction: () => context.go(Routes.lessonLinkFrom(1)),
          )
        else
          HcList(children: [for (final e in entries) e.widget]),
      ],
    );
  }
}

class _DateAndTime extends StatelessWidget {
  const _DateAndTime({
    required this.date,
    required this.time,
    this.muted = false,
    this.onAmber = false,
  });

  final String? date;
  final String time;
  final bool muted;

  /// On the amber fill of a row that needs an answer: Grey is too faint there.
  final bool onAmber;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: math.max(72, hcTimeWidth(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (date != null)
            Text(
              date!,
              style: HiCoachText.caption.copyWith(
                color: onAmber ? c.amberDeep : c.grey,
              ),
            ),
          Text(
            time,
            style: HiCoachText.startTime.copyWith(
              color: muted ? c.grey : c.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the eye should go first in a week's list (Joshua, 21 Dec 2026: every
/// row looked the same). One tint each, and most rows have none:
/// - amber, a lesson that waits for the coach's answer (docs/brand.md, "Amber");
/// - the palest green, a booked lesson that is today;
/// - none, a lesson booked for another day or waiting for the student;
/// - none and grey words, a lesson that is over (done, cancelled, declined).
enum _RowWeight { needsAnswer, today, plain, over }

/// Whether [lesson] waits for the coach's answer.
bool _asks(LessonCard lesson) => switch (StatusChipKind.forLesson(lesson)) {
  StatusChipKind.requested ||
  StatusChipKind.waitingForYou ||
  StatusChipKind.rescheduleRequested => true,
  _ => false,
};

class _LessonRow extends StatelessWidget {
  const _LessonRow({
    required this.lesson,
    required this.monday,
    required this.today,
  });

  final LessonCard lesson;
  final DateTime monday;
  final DateTime today;

  _RowWeight _weight(StatusChipKind kind, DateTime day) => switch (kind) {
    StatusChipKind.requested ||
    StatusChipKind.waitingForYou ||
    StatusChipKind.waitingForAnswer ||
    StatusChipKind.rescheduleRequested => _RowWeight.needsAnswer,
    StatusChipKind.completed ||
    StatusChipKind.stoppedByWeather ||
    StatusChipKind.cancelled ||
    StatusChipKind.cancelledLate ||
    StatusChipKind.expired ||
    StatusChipKind.missedByCoach ||
    StatusChipKind.declined => _RowWeight.over,
    StatusChipKind.confirmed || StatusChipKind.rescheduleSent =>
      day == today ? _RowWeight.today : _RowWeight.plain,
    StatusChipKind.waitingForConfirmation => _RowWeight.plain,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = SgFormat.toSingapore(lesson.startsAt);
    final day = sgDay(lesson.startsAt);
    final date = day.month == monday.month
        ? _weekdayAndDate(day)
        : SgFormat.day(day);
    final kind = StatusChipKind.forLesson(lesson);
    final place = lesson.placeOrMissing;
    final large = HcLayout.largeTextOf(context);
    final weight = _weight(kind, day);
    final over = weight == _RowWeight.over;
    final fill = switch (weight) {
      _RowWeight.needsAnswer => c.amberSoft,
      _RowWeight.today => c.emerald50,
      _RowWeight.plain || _RowWeight.over => null,
    };
    return HcPressable(
      onTap: () => context.push(Routes.lesson(lesson.id)),
      builder: (context, pressed) => Semantics(
        button: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          color: pressed ? (fill == null ? c.emerald50 : c.emerald100) : fill,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          // With large text the time goes above the lesson: beside it, the
          // rest had too little room for "Reschedule requested".
          child: Flex(
            direction: large ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DateAndTime(
                date: date,
                time: SgFormat.time(start),
                muted: over,
                onAmber: weight == _RowWeight.needsAnswer,
              ),
              const SizedBox(
                width: HiCoachShape.space12,
                height: HiCoachShape.space4,
              ),
              Expanded(
                flex: large ? 0 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HcWholeWords(
                      lesson.whoLabel,
                      style: HiCoachText.bodyStrong.copyWith(
                        color: over ? c.grey : c.ink,
                      ),
                    ),
                    if (place != null)
                      HcWholeWords(
                        place,
                        style: HiCoachText.label.copyWith(
                          color: weight == _RowWeight.needsAnswer
                              ? c.amberDeep
                              : c.grey,
                        ),
                      ),
                    if (kind != StatusChipKind.confirmed ||
                        lesson.series != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: HiCoachShape.space12,
                        runSpacing: HiCoachShape.space8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (kind != StatusChipKind.confirmed)
                            HcStatusChip(kind: kind),
                          if (lesson.series != null)
                            HcSeriesMark(weekday: lesson.series!.weekday),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A group class in a week's list: its name, place and how many have joined.
class _ClassRow extends StatelessWidget {
  const _ClassRow({
    required this.groupClass,
    required this.monday,
    required this.over,
  });

  final ClassCard groupClass;
  final DateTime monday;

  /// The class has ended.
  final bool over;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = SgFormat.toSingapore(groupClass.startsAt);
    final day = sgDay(groupClass.startsAt);
    final date = day.month == monday.month
        ? _weekdayAndDate(day)
        : SgFormat.day(day);
    final large = HcLayout.largeTextOf(context);
    return HcPressable(
      onTap: () => context.push(Routes.groupClass(groupClass.id)),
      builder: (context, pressed) => Semantics(
        button: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          color: pressed ? c.emerald50 : null,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          // As on a lesson's row: the time above the class with large text.
          child: Flex(
            direction: large ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DateAndTime(date: date, time: SgFormat.time(start), muted: over),
              const SizedBox(
                width: HiCoachShape.space12,
                height: HiCoachShape.space4,
              ),
              Expanded(
                flex: large ? 0 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HcWholeWords(
                      groupClass.title,
                      style: HiCoachText.bodyStrong.copyWith(
                        color: over ? c.grey : c.ink,
                      ),
                    ),
                    HcWholeWords(
                      groupClass.placeLine,
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                    const SizedBox(height: 6),
                    if (StatusChipKind.forClass(groupClass)
                        case final kind?) ...[
                      HcStatusChip(kind: kind),
                      const SizedBox(height: HiCoachShape.space8),
                    ],
                    HcClassMark(groupClass: groupClass, over: over),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calendar busy time as a muted row. Only built when a calendar is connected
/// (the API sends no busy time otherwise).
class ScheduleBusyRow extends StatelessWidget {
  const ScheduleBusyRow({
    super.key,
    required this.busy,
    required this.label,
    required this.showDay,
  });

  final ScheduleBusy busy;

  /// The server's `busy_label` ("Busy · Google Calendar", "Busy · Apple
  /// Calendar"). It is only null when no calendar is connected, and then
  /// there are no busy rows; "Busy" is Schedule's word for one all the same.
  final String? label;

  /// Show the date above the time (Week view); Day view already says the day.
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = SgFormat.toSingapore(busy.startsAt);
    final end = SgFormat.toSingapore(busy.endsAt);
    final until = sgDay(busy.startsAt) == sgDay(busy.endsAt)
        ? SgFormat.time(end)
        : '${SgFormat.day(end)}, ${SgFormat.time(end)}';
    final large = HcLayout.largeTextOf(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      color: c.paper2,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      // As on a lesson's row: the time above the words with large text.
      child: Row(
        crossAxisAlignment: large
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Flex(
              direction: large ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: large
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                _DateAndTime(
                  date: showDay ? _weekdayAndDate(sgDay(busy.startsAt)) : null,
                  time: SgFormat.time(start),
                  muted: true,
                ),
                const SizedBox(
                  width: HiCoachShape.space12,
                  height: HiCoachShape.space4,
                ),
                Expanded(
                  flex: large ? 0 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label ?? 'Busy',
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                      Text(
                        "Until $until. Students can't book this time.",
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Icon(Symbols.event_busy_rounded, size: 20, color: c.grey),
        ],
      ),
    );
  }
}

/// A holiday as a muted row with a dashed icon box.
class ScheduleHolidayRow extends StatelessWidget {
  const ScheduleHolidayRow({super.key, required this.holiday});

  final ScheduleHoliday holiday;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);
    final id = holiday.id;
    return HcPressable(
      // Opens the holiday, to change its dates or remove it.
      onTap: id == null ? null : () => context.push(Routes.holidayDetails(id)),
      builder: (context, pressed) => Semantics(
        button: id != null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          color: pressed ? c.emerald50 : c.paper2,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          child: Row(
            children: [
              CustomPaint(
                foregroundPainter: HcDashedBorderPainter(
                  color: c.grey2,
                  radius: radius,
                ),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.paper,
                    borderRadius: radius,
                  ),
                  child: Icon(
                    Symbols.beach_access_rounded,
                    size: 20,
                    color: c.grey,
                  ),
                ),
              ),
              const SizedBox(width: HiCoachShape.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HcWholeWords(
                      'Holiday · ${dayRange(holiday.startsOn, holiday.endsOn)}',
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    HcWholeWords(
                      'Lessons on these days are cancelled. '
                      'Your weekly lessons resume after it.',
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                  ],
                ),
              ),
              if (id != null)
                Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey2),
            ],
          ),
        ),
      ),
    );
  }
}
