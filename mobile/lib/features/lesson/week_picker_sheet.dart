import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/day_strip.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/slot_chip.dart';
import '../../core/widgets/waiting.dart';
import 'reschedule_options.dart';
import 'series_scope_sheet.dart';

/// Another time for one taken week of a series change: the API's suggested
/// times first, then "Or any free time that week" over the week's days.
/// [date] is the week's usual date, [startsAt] the time chosen for the lesson
/// (which sets the week's new time). Answers the time picked, or null for a
/// tap outside, a drag down or "Go back". The app never works out what is
/// free: everything listed comes from `week_options`.
Future<DateTime?> showWeekPicker(
  BuildContext context, {
  required String lessonId,
  required SeriesScope scope,
  String? untilOn,
  required DateTime date,
  required DateTime startsAt,
}) => showLessonSheet<DateTime>(
  context,
  (_) => _WeekSheet(
    query: (
      lessonId: lessonId,
      scope: scope,
      untilOn: untilOn,
      date: isoDate(date),
      startsAt: sgWire(startsAt),
    ),
  ),
);

class _WeekSheet extends ConsumerStatefulWidget {
  const _WeekSheet({required this.query});

  final WeekQuery query;

  @override
  ConsumerState<_WeekSheet> createState() => _WeekSheetState();
}

class _WeekSheetState extends ConsumerState<_WeekSheet> {
  DateTime? _day;

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(weekOptionsProvider(widget.query));
    final options = page.value;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            if (options != null)
              Flexible(
                child: _Body(options: options, day: _day, onDay: _pick),
              )
            else if (page.hasError)
              Flexible(
                child: SingleChildScrollView(
                  child: _Failed(
                    error: page.error!,
                    onRetry: () =>
                        ref.invalidate(weekOptionsProvider(widget.query)),
                  ),
                ),
              )
            else
              const Flexible(
                child: Padding(
                  padding: EdgeInsets.all(HiCoachShape.space24),
                  child: Center(heightFactor: 1, child: HcWaiting()),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Go back'),
            ),
          ],
        ),
      ),
    );
  }

  void _pick(DateTime day) => setState(() => _day = day);
}

class _Failed extends StatelessWidget {
  const _Failed({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = error is ApiError
        ? (error as ApiError).message
        : "Couldn't load times.";
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: HiCoachShape.space16,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
          ),
        ),
        // "Go back" is under it.
        if (!refused(error))
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.options, required this.day, required this.onDay});

  final WeekOptions options;
  final DateTime? day;
  final ValueChanged<DateTime> onDay;

  PickerDay? get _shown {
    final days = options.days;
    if (days.isEmpty) return null;
    for (final d in days) {
      if (d.date == day) return d;
    }
    return days.firstWhere((d) => d.offWord == null, orElse: () => days.first);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final days = options.days;
    final shown = _shown;
    void answer(DateTime startsAt) => Navigator.of(context).pop(startsAt);
    String? range;
    if (days.isNotEmpty) {
      // "Mon 14 – Sun 20 Dec", or with both months when the week spans two.
      final first = days.first.date;
      final last = days.last.date;
      final start = SgFormat.day(first).split(' ');
      range =
          '${start[0]} ${start[1]}'
          '${first.month == last.month ? '' : ' ${start[2]}'} – '
          '${SgFormat.day(last)}';
    }
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space16,
        children: [
          Semantics(
            header: true,
            child: Text(
              options.title,
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
          ),
          if (options.suggestions.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                const HcSectionLabel('Suggested times'),
                HcList(
                  children: [
                    for (final s in options.suggestions)
                      HcListRow(
                        icon: Symbols.schedule_rounded,
                        title: s.label,
                        onTap: () => answer(s.startsAt),
                      ),
                  ],
                ),
              ],
            ),
          if (shown != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                const HcSectionLabel('Or any free time that week'),
                Text(
                  range!,
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
                HcDayStrip(
                  label: range,
                  days: [
                    for (final d in days)
                      HcDayStripDay(
                        name: SgFormat.day(d.date).split(' ').first,
                        date: '${d.date.day}',
                        label: SgFormat.day(d.date),
                        off: d.offWord != null,
                        offWord: d.offWord ?? '',
                        newMonth: d.date.day == 1,
                      ),
                  ],
                  selectedIndex: days.indexWhere((d) => d.date == shown.date),
                  onSelected: (i) => onDay(days[i].date),
                ),
                if (shown.offWord ?? shown.hoursLine case final line?)
                  Text(
                    line,
                    style: HiCoachText.caption.copyWith(color: c.grey),
                  ),
                if (shown.noFreeLine != null)
                  Text(
                    shown.noFreeLine!,
                    style: HiCoachText.label.copyWith(color: c.ink),
                  ),
                Wrap(
                  spacing: HiCoachShape.space8,
                  runSpacing: HiCoachShape.space8,
                  children: [
                    for (final slot in shown.slots)
                      SizedBox(
                        // Wider with larger text, so "10:00 am" stays whole.
                        width: 104 * HcLayout.textSizeOf(context),
                        child: HcSlotChip(
                          time: SgFormat.time(
                            SgFormat.toSingapore(slot.startsAt),
                          ),
                          state: slot.isFree
                              ? SlotChipState.free
                              : SlotChipState.blocked,
                          note: slot.line,
                          onTap: slot.isFree
                              ? () => answer(slot.startsAt)
                              : null,
                        ),
                      ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}
