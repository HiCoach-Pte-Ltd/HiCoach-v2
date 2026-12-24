import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/class_card.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_band.dart';
import '../schedule/week_view.dart' show dayRange;
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'coach_holidays.dart';
import 'holiday_controller.dart';
import 'holiday_dates_screen.dart' show holidayBand;
import 'holiday_preview.dart';

/// "Review your holiday": every lesson it would cancel and what each payer
/// gets, who is told and what happens (design/canvas/project/Holiday-review
/// and Holiday-review-short-notice). Every sentence comes from the API; setting
/// the holiday is the one button.
class HolidayReviewScreen extends ConsumerStatefulWidget {
  const HolidayReviewScreen({super.key});

  @override
  ConsumerState<HolidayReviewScreen> createState() =>
      _HolidayReviewScreenState();
}

class _HolidayReviewScreenState extends ConsumerState<HolidayReviewScreen> {
  /// The call is on its way: the button is off until it lands.
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    // The preview was read when the dates were picked; the 24-hour rule counts
    // from now, so read it again as the review opens.
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(holidayControllerProvider.notifier)
          .preview()
          .then<void>((_) {}, onError: (Object _) {});
    });
  }

  Future<void> _set() async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final controller = ref.read(holidayControllerProvider.notifier);
    final container = ProviderScope.containerOf(context);
    try {
      await controller.set();
      // Also here, in case the controller was dropped meanwhile.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider)
        ..invalidate(coachHolidaysProvider);
      if (mounted && stillOpen(this)) {
        replacePage(context, Routes.holidayDone);
      } else {
        router.push(Routes.holidayDone);
      }
    } on ApiError catch (e) {
      if (e.status == 401) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      // Set perhaps, its answer lost: pressing again finds out.
      if (answerLost(e)) return;
      // The review may be stale (a holiday already set, a lesson started).
      await controller.preview().then<void>((_) {}, onError: (Object _) {});
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final draft = ref.watch(holidayControllerProvider);
    final preview = draft.preview;
    final value = preview?.value;
    // Back is off while the holiday is being set: leaving now would lose the
    // answer the Done screen shows.
    return PopScope(
      canPop: !_sending,
      child: HcInnerPage(
        band: holidayBand(
          context,
          title: value == null ? null : 'Review your holiday',
          about: value == null ? null : _about(value),
          enabled: !_sending,
        ),
        fill: value != null
            ? null
            : preview == null
            ? _NoDates(onPick: () => context.go(Routes.holiday))
            : preview.isLoading
            ? CircularProgressIndicator(color: c.emerald700)
            : _Failed(
                error: preview.error,
                onRetry: () => ref
                    .read(holidayControllerProvider.notifier)
                    .preview()
                    .then<void>((_) {}, onError: (Object _) {}),
              ),
        footer: value == null
            ? null
            : _SetButton(preview: value, onSet: _sending ? null : _set),
        children: [if (value != null) _Review(preview: value)],
      ),
    );
  }
}

/// How many of the rows are lessons that get cancelled (a series week that
/// has no lesson yet is skipped, not cancelled).
int _cancelled(HolidayPreview p) => p.lessons.where((l) => l.isCreated).length;

/// The dates and how many days, and when it would be set if that decides who
/// pays.
String _about(HolidayPreview p) {
  final shortNotice =
      p.lessons.any((l) => l.within24Hours) ||
      p.classes.any((k) => k.within24Hours);
  final setAt = SgFormat.toSingapore(p.setAt);
  return [
    '${dayRange(p.startsOn, p.endsOn)} · '
        '${p.days == 1 ? '1 day' : '${p.days} days'}',
    if (shortNotice)
      'If you set it now, ${SgFormat.day(setAt)}, ${SgFormat.time(setAt)}',
  ].join('\n');
}

class _SetButton extends StatelessWidget {
  const _SetButton({required this.preview, required this.onSet});

  final HolidayPreview preview;
  final VoidCallback? onSet;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Empty when the holiday cancels nothing.
    final what = lessonsAndClasses(_cancelled(preview), preview.classes.length);
    // Cancelling lessons or classes is the destructive way; a holiday that
    // cancels none is the one primary button.
    return what.isEmpty
        ? FilledButton(onPressed: onSet, child: const Text('Set holiday'))
        : OutlinedButton(
            onPressed: onSet,
            style:
                OutlinedButton.styleFrom(
                  backgroundColor: c.paper,
                  foregroundColor: c.danger,
                  disabledForegroundColor: c.grey,
                  disabledBackgroundColor: c.paper2,
                ).copyWith(
                  side: hcButtonSide(
                    c,
                    rest: BorderSide(
                      color: onSet == null ? c.line : c.danger,
                      width: 1.5,
                    ),
                  ),
                ),
            child: Text(
              'Set holiday and cancel $what',
              textAlign: TextAlign.center,
            ),
          );
  }
}

class _Review extends StatelessWidget {
  const _Review({required this.preview});

  final HolidayPreview preview;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = _cancelled(preview);
    final whatHappens = [?preview.requests.line, ...preview.whatHappens];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space20,
      children: [
        // A holiday longer than a month: its length, in case of a slip.
        if (preview.warning case final warning?)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space16,
              vertical: HiCoachShape.space12,
            ),
            decoration: BoxDecoration(
              color: c.paper,
              border: Border.all(color: c.danger),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                ExcludeSemantics(
                  child: Icon(Symbols.error_rounded, size: 20, color: c.danger),
                ),
                Expanded(
                  child: Text(
                    warning,
                    style: HiCoachText.label.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        if (preview.lessons.isEmpty && preview.classes.isEmpty)
          const HcEmptyStateCard(
            title: 'No lessons fall in these dates.',
            text: '',
          ),
        if (preview.lessons.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              HcSectionLabel(
                n > 0
                    ? 'Lessons to cancel · $n'
                    : 'Weeks skipped · ${preview.lessons.length}',
              ),
              for (final row in preview.lessons)
                _Row(
                  startsAt: row.card.startsAt,
                  within24Hours: row.within24Hours,
                  card: HcLessonCard(lesson: row.card),
                  outcome: row.outcome,
                ),
            ],
          ),
        if (preview.classes.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              HcSectionLabel('Classes to cancel · ${preview.classes.length}'),
              for (final row in preview.classes)
                _Row(
                  startsAt: row.card.startsAt,
                  within24Hours: row.within24Hours,
                  card: HcClassCard(groupClass: row.card),
                  outcome: [row.outcome],
                ),
            ],
          ),
        if (preview.students.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              const HcSectionLabel('Students who will be told'),
              HcList(
                children: [
                  for (final s in preview.students)
                    HcListRow(
                      lead: HcAvatar(name: s.name, photoUrl: null),
                      title: s.name,
                      sub: s.line,
                    ),
                ],
              ),
              Text(
                'They get your holiday dates and when their lessons resume.',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ],
          ),
        if (whatHappens.isNotEmpty) _WhatHappens(lines: whatHappens),
      ],
    );
  }
}

/// One lesson (or skipped series week) and what it does for its payer, or one
/// class. Not tappable: the coach is deciding, not opening lessons.
class _Row extends StatelessWidget {
  const _Row({
    required this.startsAt,
    required this.within24Hours,
    required this.card,
    required this.outcome,
  });

  final DateTime startsAt;
  final bool within24Hours;
  final Widget card;
  final List<String> outcome;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        // The card shows the time, not the day.
        Text(
          SgFormat.day(SgFormat.toSingapore(startsAt)),
          style: HiCoachText.labelStrong.copyWith(color: c.ink),
        ),
        if (within24Hours)
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                border: Border.all(color: c.danger),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: HiCoachShape.space4,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Symbols.schedule_rounded,
                      size: 14,
                      color: c.danger,
                    ),
                  ),
                  Text(
                    'Within 24 hours',
                    style: HiCoachText.caption.copyWith(color: c.danger),
                  ),
                ],
              ),
            ),
          ),
        card,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space4,
            children: [for (final line in outcome) _OutcomeLine(line)],
          ),
        ),
        const SizedBox(height: HiCoachShape.space4),
      ],
    );
  }
}

/// What a lesson's or a class's cancelling means, under its card.
class _OutcomeLine extends StatelessWidget {
  const _OutcomeLine(this.line);

  final String line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Symbols.chevron_right_rounded, size: 18, color: c.grey),
          ),
        ),
        Expanded(
          child: Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
        ),
      ],
    );
  }
}

class _WhatHappens extends StatelessWidget {
  const _WhatHappens({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          const HcSectionLabel('What happens'),
          for (final line in lines)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Symbols.chevron_right_rounded,
                      size: 18,
                      color: c.grey,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: HiCoachText.label.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The review could not be read: the API's own words when it said something,
/// "Try again" when asking again could help, and a way back to the dates.
class _Failed extends StatelessWidget {
  const _Failed({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final refused =
        error is ApiError &&
        (error! as ApiError).status >= 400 &&
        (error! as ApiError).status < 500;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(HiCoachShape.margin),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: HiCoachShape.space12,
          children: [
            Text(
              error is ApiError
                  ? (error! as ApiError).message
                  : "Couldn't check your holiday.",
              textAlign: TextAlign.center,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            if (!refused)
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            TextButton(
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go(Routes.holiday),
              child: const Text('Change dates'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opened without dates (a restored route): back to picking them.
class _NoDates extends StatelessWidget {
  const _NoDates({required this.onPick});

  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(HiCoachShape.margin),
      child: FilledButton(
        onPressed: onPick,
        child: const Text('Pick your dates'),
      ),
    ),
  );
}
