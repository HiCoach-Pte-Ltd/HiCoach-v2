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
import '../../core/widgets/left_early.dart';
import '../../core/widgets/tab_bar.dart' show HcTabBar;
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../schedule/week_view.dart' show dayRange, sgDay;
import 'date_range_grid.dart';
import 'holiday_change.dart';
import 'holiday_change_controller.dart';
import 'holiday_dates_screen.dart' show HolidayHeader;
import 'holiday_done_screen.dart' show backToSchedule, seeYourHolidays;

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
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(holidayChangeControllerProvider.notifier);
    try {
      final change = await keepUntilDone(
        context,
        holidayChangeControllerProvider,
        controller.send,
      );
      if (mounted && stillOpen(this)) {
        context.pushReplacement(Routes.holidayChangeDone(widget.id));
      } else {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(change.done!.title)));
      }
    } on ApiError catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = e.message);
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
                        style:
                            OutlinedButton.styleFrom(
                              backgroundColor: c.paper,
                              foregroundColor: c.danger,
                              disabledForegroundColor: c.grey,
                            ).copyWith(
                              side: hcButtonSide(
                                c,
                                rest: BorderSide(
                                  color: value == null || _sending
                                      ? c.line
                                      : c.danger,
                                  width: 1.5,
                                ),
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

/// Done: the dates before and after, each lesson back on or cancelled, who
/// was told, and the way back to Schedule or to "Your holidays".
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
                    spacing: HiCoachShape.space16,
                    children: [
                      _DoneHead(title: done?.title ?? 'Done', change: change),
                      if (change != null && done != null) ...[
                        const SizedBox(height: HiCoachShape.space4),
                        ..._doneLessons(change, done),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: _footer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space8,
                  children: [
                    FilledButton(
                      onPressed: () => backToSchedule(context),
                      child: const Text('Back to schedule'),
                    ),
                    OutlinedButton(
                      onPressed: () => seeYourHolidays(context),
                      child: const Text('See your holidays'),
                    ),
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

/// The lessons the change brought back or cancelled, then who was told. The
/// API's own lines stand in when it sent no lessons.
List<Widget> _doneLessons(HolidayChange change, HolidayChangeDone done) {
  final lessons = [
    if (change.back.isNotEmpty)
      _DoneGroup(
        label: 'Back on',
        rows: [
          for (final l in change.back)
            _DoneRow(kind: _Kind.back, title: l.learnerName, sub: _when(l)),
        ],
      ),
    if (change.staying.isNotEmpty)
      _DoneGroup(
        label: 'Stays cancelled',
        rows: [
          for (final l in change.staying)
            _DoneRow(
              kind: _Kind.off,
              title: l.card.learnerName,
              sub: _when(l.card),
              action: l.payerId == null ? null : _SendLink(l),
            ),
        ],
      ),
    if (change.cancelled.isNotEmpty)
      _DoneGroup(
        label: 'Cancelled by the new dates',
        rows: [
          for (final l in change.cancelled)
            _DoneRow(
              kind: _Kind.off,
              title: l.card.learnerName,
              sub: _when(l.card),
            ),
        ],
      ),
    if (change.classes.isNotEmpty)
      _DoneGroup(
        label: 'Classes cancelled',
        rows: [
          for (final k in change.classes)
            _DoneRow(
              kind: _Kind.off,
              title: k.card.title,
              sub: SgFormat.day(SgFormat.toSingapore(k.card.startsAt)),
            ),
        ],
      ),
  ];
  return [
    if (lessons.isNotEmpty)
      ...lessons
    else if (done.lines.isNotEmpty)
      HcList(
        children: [
          for (final line in done.lines)
            _DoneRow(kind: _Kind.note, title: line),
        ],
      ),
    if (done.told != null)
      HcList(
        children: [_DoneRow(kind: _Kind.told, title: done.told!)],
      ),
  ];
}

/// A check, the title, and the dates: the old ones struck through, then the
/// new ones (none when the holiday was removed).
class _DoneHead extends StatelessWidget {
  const _DoneHead({required this.title, required this.change});

  final String title;
  final HolidayChange? change;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final change = this.change;
    final after = change?.afterStartsOn == null
        ? null
        : dayRange(change!.afterStartsOn!, change.afterEndsOn!);
    return Semantics(
      liveRegion: true,
      container: true,
      label: [
        title,
        if (change != null)
          after == null
              ? 'was ${dayRange(change.startsOn, change.endsOn)}'
              : 'now $after, was ${dayRange(change.startsOn, change.endsOn)}',
      ].join(', '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space12,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: c.emerald50,
                border: Border.all(color: c.emerald100),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
              ),
              child: Icon(Symbols.check_rounded, size: 28, color: c.emerald700),
            ),
            Text(title, style: HiCoachText.title1.copyWith(color: c.ink)),
            if (change != null)
              Wrap(
                spacing: HiCoachShape.space8,
                runSpacing: HiCoachShape.space4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    dayRange(change.startsOn, change.endsOn),
                    key: const ValueKey('holiday-was'),
                    style: HiCoachText.bodyText.copyWith(
                      color: c.grey,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: c.grey,
                    ),
                  ),
                  if (after != null) ...[
                    Icon(
                      Symbols.arrow_forward_rounded,
                      size: 18,
                      color: c.grey,
                    ),
                    Text(
                      after,
                      key: const ValueKey('holiday-now'),
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DoneGroup extends StatelessWidget {
  const _DoneGroup({required this.label, required this.rows});

  final String label;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space8,
    children: [
      HcSectionLabel(label),
      HcList(children: rows),
    ],
  );
}

/// What a done row is about: a lesson back on, one cancelled, a line of the
/// API's, or who was told.
enum _Kind { back, off, note, told }

class _DoneRow extends StatelessWidget {
  const _DoneRow({
    required this.kind,
    required this.title,
    this.sub,
    this.action,
  });

  final _Kind kind;
  final String title;
  final String? sub;

  /// A button under the row.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (icon, fill, ink) = switch (kind) {
      _Kind.back => (
        Symbols.event_available_rounded,
        c.emerald50,
        c.emerald700,
      ),
      _Kind.off => (Symbols.event_busy_rounded, c.paper2, c.grey),
      _Kind.note => (Symbols.event_note_rounded, c.emerald50, c.emerald700),
      _Kind.told => (Symbols.notifications_rounded, c.emerald50, c.emerald700),
    };
    final row = HcListRow(
      lead: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: fill,
          border: kind == _Kind.off ? Border.all(color: c.line) : null,
          borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
        ),
        child: ExcludeSemantics(child: Icon(icon, size: 22, color: ink)),
      ),
      title: title,
      sub: sub,
    );
    final action = this.action;
    if (action == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Container(
          color: c.paper,
          padding: const EdgeInsets.fromLTRB(
            HiCoachShape.space16,
            0,
            HiCoachShape.space16,
            HiCoachShape.space12,
          ),
          alignment: Alignment.centerLeft,
          child: action,
        ),
      ],
    );
  }
}

/// "Send Marcus a lesson link" under a lesson that stays cancelled: opens New
/// lesson for that student (and child), with the lesson's sport and length,
/// and its time when that is still ahead (spec, "Removing a coach holiday").
class _SendLink extends ConsumerWidget {
  const _SendLink(this.lesson);

  final StayingLesson lesson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = lesson.card;
    final first = card.learnerName.trim().split(' ').first;
    final startsAt = SgFormat.toSingapore(card.startsAt);
    final ahead = card.startsAt.isAfter(ref.read(clockProvider)());
    // The button keeps its own tap and focus for a screen reader; the label
    // adds the time, for a student with two lessons in the list.
    return OutlinedButton(
      onPressed: () => context.push(
        Routes.lessonLinkFor(
          lesson.learnerId,
          lesson.payerId!,
          tab: HcTabBar.scheduleIndex,
          sportId: lesson.sportId,
          minutes: card.duration.inMinutes,
          date: ahead ? startsAt.toIso8601String().substring(0, 10) : null,
          start: ahead ? startsAt.hour * 60 + startsAt.minute : null,
        ),
      ),
      child: Text(
        'Send $first a lesson link',
        semanticsLabel: 'Send $first a lesson link for ${_when(card)}',
      ),
    );
  }
}
