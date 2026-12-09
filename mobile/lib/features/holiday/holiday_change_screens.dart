import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/lesson_card.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../schedule/schedule_controller.dart';
import '../schedule/schedule_models.dart';
import '../schedule/week_view.dart' show dayRange, sgDay;
import 'date_range_grid.dart';
import 'holiday_change.dart';
import 'holiday_change_controller.dart';
import 'holiday_dates_screen.dart' show HolidayHeader;
import 'holiday_done_screen.dart' show backToSchedule;

/// The holiday [id] as Schedule last read it, or null.
ScheduleHoliday? _holiday(WidgetRef ref, String id) => ref
    .watch(scheduleProvider)
    .value
    ?.holidays
    .where((h) => h.id == id)
    .firstOrNull;

/// Padding shared by the bodies of these screens.
const _body = EdgeInsets.fromLTRB(
  HiCoachShape.space20,
  HiCoachShape.space8,
  HiCoachShape.space20,
  HiCoachShape.space16,
);

const _footer = EdgeInsets.fromLTRB(
  HiCoachShape.space20,
  HiCoachShape.space8,
  HiCoachShape.space20,
  HiCoachShape.space16,
);

class _Title extends StatelessWidget {
  const _Title(this.title, this.sub);

  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space4,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: HiCoachText.title1.copyWith(color: c.ink)),
        ),
        if (sub != null)
          Text(sub!, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
      ],
    );
  }
}

/// A coach's holiday, opened from Schedule: change its dates or remove it
/// (spec, 7 Dec 2026: each holiday on its own).
class HolidayScreen extends ConsumerWidget {
  const HolidayScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final holiday = _holiday(ref, id);
    final controller = ref.read(holidayChangeControllerProvider.notifier);
    ref.watch(holidayChangeControllerProvider);
    final today = sgDay(ref.watch(clockProvider)());
    final over = holiday != null && holiday.endsOn.isBefore(today);
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: _body,
                child: holiday == null
                    ? Text(
                        "That holiday isn't in your schedule.",
                        style: HiCoachText.bodyText.copyWith(color: c.grey),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: HiCoachShape.space16,
                        children: [
                          _Title(
                            'Your holiday',
                            dayRange(holiday.startsOn, holiday.endsOn),
                          ),
                          Text(
                            over
                                ? 'This holiday is over.'
                                : 'Lessons on these days are cancelled. '
                                      'Your series resume after it.',
                            style: HiCoachText.label.copyWith(color: c.grey),
                          ),
                        ],
                      ),
              ),
            ),
            if (holiday != null && !over)
              Padding(
                padding: _footer,
                child: Column(
                  spacing: HiCoachShape.space8,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: () {
                        controller.change(holiday);
                        context.push(Routes.holidayChangeDates(id));
                      },
                      child: const Text('Change dates'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        controller
                            .remove(holiday)
                            .then<void>((_) {}, onError: (Object _) {});
                        context.push(Routes.holidayChangeReview(id));
                      },
                      style: OutlinedButton.styleFrom(
                        backgroundColor: c.paper,
                        foregroundColor: c.danger,
                        side: BorderSide(color: c.danger, width: 1.5),
                      ),
                      child: const Text('Remove holiday'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// New dates for a holiday: the month with its days picked; tap a new first
/// day, then a last. A holiday that has started keeps its first day.
class HolidayChangeDatesScreen extends ConsumerStatefulWidget {
  const HolidayChangeDatesScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<HolidayChangeDatesScreen> createState() =>
      _HolidayChangeDatesScreenState();
}

class _HolidayChangeDatesScreenState
    extends ConsumerState<HolidayChangeDatesScreen> {
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final today = sgDay(ref.watch(clockProvider)());
    final draft = ref.watch(holidayChangeControllerProvider);
    final controller = ref.read(holidayChangeControllerProvider.notifier);
    final first = draft.from ?? today;
    final shown = first.isBefore(today) ? today : first;
    final month = _month ?? DateTime.utc(shown.year, shown.month);
    final from = draft.from;
    final to = draft.to;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const HolidayHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: _body,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    _Title(
                      'Change dates',
                      from == null
                          ? null
                          : (to == null
                                ? SgFormat.day(from)
                                : dayRange(from, to)),
                    ),
                    Text(
                      controller.started
                          ? 'Your holiday has started, so its first day '
                                'stays. Tap your new last day.'
                          : 'Tap your first day away, then your last.',
                      style: HiCoachText.label.copyWith(color: c.grey),
                    ),
                    DateRangeGrid(
                      month: month,
                      today: today,
                      from: from,
                      to: to,
                      unavailable: controller.unavailable,
                      onPick: controller.pick,
                      onMonth: (delta) => setState(
                        () => _month = DateTime.utc(
                          month.year,
                          month.month + delta,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: _footer,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: draft.changed
                      ? () {
                          controller.preview().then<void>(
                            (_) {},
                            onError: (Object _) {},
                          );
                          context.push(Routes.holidayChangeReview(widget.id));
                        }
                      : null,
                  child: const Text('Continue'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What removing the holiday, or its new dates, would do, before the coach
/// confirms: lessons back on, lessons that stay cancelled, lessons the new
/// days cancel, who is told. Every sentence is the API's.
class HolidayChangeReviewScreen extends ConsumerStatefulWidget {
  const HolidayChangeReviewScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<HolidayChangeReviewScreen> createState() =>
      _HolidayChangeReviewScreenState();
}

class _HolidayChangeReviewScreenState
    extends ConsumerState<HolidayChangeReviewScreen> {
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(holidayChangeControllerProvider.notifier).send();
      if (mounted) {
        context.pushReplacement(Routes.holidayChangeDone(widget.id));
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final draft = ref.watch(holidayChangeControllerProvider);
    final preview = draft.preview;
    final value = preview?.value;
    final removing = draft.removing;
    final Widget body;
    if (preview == null || preview.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (value == null) {
      final error = preview.error;
      body = Text(
        error is ApiError ? error.message : 'Something went wrong.',
        style: HiCoachText.bodyText.copyWith(color: c.danger),
      );
    } else {
      body = _ChangeReview(change: value, removing: removing);
    }
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            HolidayHeader(enabled: !_sending),
            Expanded(
              child: SingleChildScrollView(padding: _body, child: body),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space20,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: HiCoachText.label.copyWith(color: c.danger),
                  ),
                ),
              ),
            Padding(
              padding: _footer,
              child: SizedBox(
                width: double.infinity,
                child: removing
                    ? OutlinedButton(
                        onPressed: value == null || _sending ? null : _send,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: c.paper,
                          foregroundColor: c.danger,
                          disabledForegroundColor: c.grey,
                          side: BorderSide(
                            color: value == null || _sending
                                ? c.line
                                : c.danger,
                            width: 1.5,
                          ),
                        ),
                        child: const Text('Remove holiday'),
                      )
                    : FilledButton(
                        onPressed: value == null || _sending ? null : _send,
                        child: const Text('Save new dates'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _when(LessonCard l) {
  final sg = SgFormat.toSingapore(l.startsAt);
  return '${SgFormat.day(sg)}, ${SgFormat.time(sg)}';
}

class _ChangeReview extends StatelessWidget {
  const _ChangeReview({required this.change, required this.removing});

  final HolidayChange change;
  final bool removing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final after = change.afterStartsOn == null
        ? null
        : dayRange(change.afterStartsOn!, change.afterEndsOn!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space16,
      children: [
        _Title(
          removing ? 'Remove this holiday?' : 'Change your holiday?',
          removing
              ? dayRange(change.startsOn, change.endsOn)
              : '${dayRange(change.startsOn, change.endsOn)} → ${after ?? ''}',
        ),
        if (change.warning != null)
          Text(
            change.warning!,
            style: HiCoachText.bodyStrong.copyWith(color: c.danger),
          ),
        if (change.backLine != null) ...[
          const HcSectionLabel('Back on'),
          Text(
            change.backLine!,
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
          HcList(
            children: [
              for (final l in change.back)
                HcListRow(
                  icon: Symbols.event_available_rounded,
                  title: l.learnerName,
                  sub: _when(l),
                ),
            ],
          ),
        ],
        if (change.stayingLine != null) ...[
          const HcSectionLabel('Stays cancelled'),
          Text(
            change.stayingLine!,
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
        ],
        if (change.cancelled.isNotEmpty) ...[
          const HcSectionLabel('Cancelled by the new dates'),
          HcList(
            children: [
              for (final l in change.cancelled)
                HcListRow(
                  icon: Symbols.event_busy_rounded,
                  title: '${l.card.learnerName} · ${_when(l.card)}',
                  sub: l.outcome.join(' '),
                ),
            ],
          ),
        ],
        if (change.classes.isNotEmpty) ...[
          const HcSectionLabel('Classes cancelled by the new dates'),
          HcList(
            children: [
              for (final k in change.classes)
                HcListRow(
                  icon: Symbols.groups_rounded,
                  title:
                      '${k.card.title} · '
                      '${SgFormat.day(SgFormat.toSingapore(k.card.startsAt))}',
                  sub: k.outcome,
                ),
            ],
          ),
        ],
        if (change.requests.line != null)
          Text(
            change.requests.line!,
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
        if (change.students.isNotEmpty) ...[
          const HcSectionLabel('Told'),
          HcList(
            children: [
              for (final s in change.students)
                HcListRow(
                  icon: Symbols.notifications_rounded,
                  title: s.name,
                  sub: s.line,
                ),
            ],
          ),
        ],
        if (change.whatHappens.isNotEmpty) _Lines(lines: change.whatHappens),
      ],
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines({required this.lines});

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
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          const HcSectionLabel('What happens'),
          for (final line in lines)
            Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
        ],
      ),
    );
  }
}

/// Done: the API's title, lines and who was told.
class HolidayChangeDoneScreen extends ConsumerWidget {
  const HolidayChangeDoneScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final change = ref.watch(holidayChangeControllerProvider).done;
    final done = change?.done;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) backToSchedule(context);
      },
      child: Scaffold(
        backgroundColor: c.paper,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    HiCoachShape.space40,
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: HiCoachShape.space24,
                    children: [
                      Semantics(
                        liveRegion: true,
                        container: true,
                        child: _Title(
                          done?.title ?? 'Done',
                          change?.afterStartsOn == null
                              ? null
                              : dayRange(
                                  change!.afterStartsOn!,
                                  change.afterEndsOn!,
                                ),
                        ),
                      ),
                      if (done != null)
                        HcList(
                          children: [
                            for (final line in done.lines)
                              HcListRow(
                                icon: Symbols.event_note_rounded,
                                title: line,
                              ),
                            if (done.told != null)
                              HcListRow(
                                icon: Symbols.notifications_rounded,
                                title: done.told!,
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: _footer,
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => backToSchedule(context),
                    child: const Text('Back to schedule'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
