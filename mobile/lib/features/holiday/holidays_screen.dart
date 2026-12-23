import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/whole_text.dart';
import 'coach_holidays.dart';
import 'holiday_change_controller.dart';
import 'holiday_dates_screen.dart' show HolidayHeader;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Your holidays": every holiday the coach set that hasn't ended, soonest
/// first, each with Change dates and Remove, and "Add another holiday"
/// (docs/requirements.md, "Your holidays"). Opened from a holiday on Schedule
/// ([highlight] is that one) or from "Who is away?".
class HolidaysScreen extends ConsumerWidget {
  const HolidaysScreen({super.key, this.highlight});

  /// The holiday tapped on Schedule, outlined so the coach sees which it is.
  final String? highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final holidays = ref.watch(coachHolidaysProvider);
    // Kept while Change dates or Remove is open from here.
    ref.watch(holidayChangeControllerProvider);
    final list = holidays.value;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Expanded(
              child: HcPageList(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space32,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Your holidays',
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  const SizedBox(height: HiCoachShape.space8),
                  Text(
                    "The days you're away. Your lessons on them are cancelled, "
                    'and no one can book you.',
                    style: HiCoachText.bodyText.copyWith(color: c.grey),
                  ),
                  const SizedBox(height: HiCoachShape.space20),
                  if (list == null)
                    holidays.hasError && !holidays.isLoading
                        ? _Problem(
                            text: holidays.error is ApiError
                                ? (holidays.error! as ApiError).message
                                : "Couldn't load your holidays.",
                            onRetry: () =>
                                ref.invalidate(coachHolidaysProvider),
                          )
                        : Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: HiCoachShape.space24,
                            ),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: c.emerald700,
                              ),
                            ),
                          )
                  else if (list.isEmpty)
                    const _NoHolidays()
                  else ...[
                    for (final h in list) ...[
                      _HolidayCard(holiday: h, highlighted: h.id == highlight),
                      const SizedBox(height: HiCoachShape.space12),
                    ],
                    const SizedBox(height: HiCoachShape.space4),
                    OutlinedButton.icon(
                      key: const ValueKey('holiday-add'),
                      onPressed: () => context.push(Routes.holiday),
                      icon: const Icon(Symbols.add_rounded, size: 20),
                      label: const Text('Add another holiday'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One holiday: a date tile, its dates, how long and when it starts, and
/// its two actions.
class _HolidayCard extends ConsumerWidget {
  const _HolidayCard({required this.holiday, required this.highlighted});

  final CoachHoliday holiday;
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final h = holiday;
    final controller = ref.read(holidayChangeControllerProvider.notifier);
    final length = h.days == 1 ? '1 day' : '${h.days} days';
    return Container(
      key: ValueKey('holiday-${h.id}'),
      decoration: BoxDecoration(
        color: c.paper2,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        border: Border.all(
          color: highlighted ? c.emerald500 : c.line,
          width: highlighted ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: ['Holiday', h.dates, h.when, length, h.back].join(', '),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space16,
                  HiCoachShape.space16,
                  HiCoachShape.space12,
                  HiCoachShape.space12,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: HiCoachShape.space12,
                  children: [
                    _DateTile(day: h.startsOn, onNow: h.onNow),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: HiCoachShape.space4,
                        children: [
                          Text(
                            h.dates,
                            style: HiCoachText.title2.copyWith(color: c.ink),
                          ),
                          Text(
                            '$length · ${h.back}',
                            style: HiCoachText.label.copyWith(color: c.grey),
                          ),
                          const SizedBox(height: HiCoachShape.space4),
                          _When(text: h.when, onNow: h.onNow),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: c.line),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space8,
              vertical: HiCoachShape.space4,
            ),
            // Side by side, or one under the other on a narrow screen.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  key: ValueKey('holiday-change-${h.id}'),
                  onPressed: () {
                    controller.change(h.asScheduleHoliday);
                    context.push(Routes.holidayChangeDates(h.id));
                  },
                  style: TextButton.styleFrom(foregroundColor: c.ink),
                  icon: const Icon(Symbols.edit_calendar_rounded, size: 20),
                  label: const Text('Change dates'),
                ),
                TextButton.icon(
                  key: ValueKey('holiday-remove-${h.id}'),
                  onPressed: () {
                    controller
                        .remove(h.asScheduleHoliday)
                        .then<void>((_) {}, onError: (Object _) {});
                    context.push(Routes.holidayChangeReview(h.id));
                  },
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  icon: const Icon(Symbols.delete_rounded, size: 20),
                  label: const Text('Remove'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The first day as a calendar page: month over day. Filled emerald while
/// the holiday is on.
class _DateTile extends StatelessWidget {
  const _DateTile({required this.day, required this.onNow});

  final DateTime day;
  final bool onNow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = onNow ? c.paper : c.emerald800;
    return Container(
      width: 56,
      // Taller with large text; the month and day stay whole.
      constraints: const BoxConstraints(minHeight: 60),
      decoration: BoxDecoration(
        color: onNow ? c.emerald600 : c.emerald50,
        border: Border.all(color: onNow ? c.emerald600 : c.emerald100),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          HcWholeText(
            _months[day.month - 1],
            alignment: Alignment.center,
            style: HiCoachText.labelStrong.copyWith(color: ink),
          ),
          HcWholeText(
            '${day.day}',
            alignment: Alignment.center,
            style: HiCoachText.title1.copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

/// "On now" in emerald, or "Starts in 12 days" in grey, with a dot.
class _When extends StatelessWidget {
  const _When({required this.text, required this.onNow});

  final String text;
  final bool onNow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space8,
        vertical: HiCoachShape.space4,
      ),
      decoration: BoxDecoration(
        color: onNow ? c.emerald100 : c.paper,
        border: Border.all(color: onNow ? c.emerald200 : c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: onNow ? c.emerald600 : c.grey2,
              shape: BoxShape.circle,
            ),
          ),
          Flexible(
            child: Text(
              text,
              style: HiCoachText.labelStrong.copyWith(
                color: onNow ? c.emerald800 : c.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// No holiday set yet: what one does, and Add a holiday.
class _NoHolidays extends StatelessWidget {
  const _NoHolidays();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space20),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space12,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: c.emerald50,
              border: Border.all(color: c.emerald100),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
            ),
            child: ExcludeSemantics(
              child: Icon(
                Symbols.beach_access_rounded,
                size: 24,
                color: c.emerald700,
              ),
            ),
          ),
          Text(
            'No holidays set',
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          Text(
            "Set the days you're away. HiCoach cancels your lessons in them "
            'and tells your students.',
            style: HiCoachText.bodyText.copyWith(color: c.grey),
          ),
          FilledButton.icon(
            key: const ValueKey('holiday-add'),
            onPressed: () => context.push(Routes.holiday),
            icon: const Icon(Symbols.add_rounded, size: 20),
            label: const Text('Add a holiday'),
          ),
        ],
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Text(text, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}
