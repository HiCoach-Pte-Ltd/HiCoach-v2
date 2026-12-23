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
import '../../core/widgets/avatar.dart';
import '../../core/widgets/day_strip.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_list.dart';
import '../../core/widgets/slot_chip.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'reschedule_options.dart';
import 'series_scope_sheet.dart';
import 'taken_weeks_section.dart';
import 'week_picker_sheet.dart';

/// How far ahead the picker offers times (docs/api/README.md: from today to
/// 33 days ahead). Only used to switch the Next week arrow off.
const _pickerDaysAhead = 33;

/// Pick a new time for one lesson (design/canvas/project/Reschedule-pick). The
/// times and every sentence come from the API; nothing here works out what is
/// free. Sending asks the student to accept; the lesson keeps its time until
/// they do.
class RescheduleScreen extends ConsumerStatefulWidget {
  const RescheduleScreen({
    super.key,
    required this.lessonId,
    this.scope = SeriesScope.thisLesson,
    this.untilOn,
  });

  final String lessonId;
  final SeriesScope scope;

  /// `YYYY-MM-DD`, for scope `until`.
  final String? untilOn;

  @override
  ConsumerState<RescheduleScreen> createState() => _RescheduleScreenState();
}

class _RescheduleScreenState extends ConsumerState<RescheduleScreen> {
  /// The first day of the page asked for (`YYYY-MM-DD`); null is today.
  String? _from;

  /// The day whose times are shown; null is the first day with hours.
  DateTime? _day;

  /// A series change: the one time chosen.
  RescheduleSlot? _chosen;

  /// Moving this lesson only: every time picked so far, in the order picked;
  /// the student picks one of them (decided 7 Dec 2026). Kept from page to
  /// page, so times on different weeks can be offered together.
  List<RescheduleSlot> _picked = const [];

  bool get _several => widget.scope == SeriesScope.thisLesson;

  /// What Send sends: the times picked, or the one chosen.
  List<RescheduleSlot> get _toSend => _several ? _picked : [?_chosen];

  /// What to do with each taken week of the chosen time (a series change):
  /// by the week's usual date, its other time, or null to skip it. A week with
  /// no entry is skipped.
  Map<DateTime, DateTime?> _weeks = const {};

  /// The last page that loaded, kept on screen while the next one loads.
  RescheduleOptions? _last;

  /// The request is on its way: Send is off until it lands, so a double tap
  /// sends once.
  bool _sending = false;

  RescheduleQuery get _query => (
    lessonId: widget.lessonId,
    scope: widget.scope,
    untilOn: widget.untilOn,
    from: _from,
  );

  void _leave() {
    // Already sliding away: Close was tapped just as the answer landed, and
    // leaving again would close the lesson under it too.
    if (ModalRoute.of(context)?.isActive == false) return;
    context.canPop()
        ? context.pop()
        : context.go(Routes.lesson(widget.lessonId));
  }

  // Another page shows other days, so the time chosen on this one goes.
  void _openPage(DateTime first, {DateTime? day}) => setState(() {
    _from = isoDate(first);
    _day = day;
    _chosen = null;
    _weeks = const {};
  });

  void _choose(RescheduleSlot slot) => setState(() {
    if (_several) {
      final had = _picked.any((p) => p.startsAt == slot.startsAt);
      _picked = had
          ? [
              for (final p in _picked)
                if (p.startsAt != slot.startsAt) p,
            ]
          : [..._picked, slot];
      return;
    }
    if (_chosen?.startsAt != slot.startsAt) _weeks = const {};
    _chosen = slot;
  });

  /// Skip a taken week, or open the week picker for another time for it.
  Future<void> _changeWeek(TakenWeek week, {required bool pickAnother}) async {
    final slot = _chosen;
    if (slot == null || _sending) return;
    if (!pickAnother) {
      setState(() => _weeks = {..._weeks, week.date: null});
      return;
    }
    final picked = await showWeekPicker(
      context,
      lessonId: widget.lessonId,
      scope: widget.scope,
      untilOn: widget.untilOn,
      date: week.date,
      startsAt: slot.startsAt,
    );
    // Going back keeps what was there; so does a time chosen meanwhile.
    if (picked == null || !mounted || _chosen?.startsAt != slot.startsAt) {
      return;
    }
    setState(() => _weeks = {..._weeks, week.date: picked});
  }

  /// One entry per taken week of the chosen time: skip, or its other time.
  List<Map<String, String>> _weekEntries(RescheduleSlot slot) => [
    for (final w in slot.takenWeeks)
      if (_weeks[w.date] case final other?)
        {'date': isoDate(w.date), 'choice': 'move', 'starts_at': sgWire(other)}
      else
        {'date': isoDate(w.date), 'choice': 'skip'},
  ];

  Future<void> _send() async {
    final slots = [..._toSend]
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    if (slots.isEmpty || _sending) return;
    final slot = slots.first;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final id = widget.lessonId;
    // Kept apart from this screen's `ref`: Close may be tapped while the
    // request is on its way, and its answer still belongs on the lesson.
    final container = ProviderScope.containerOf(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lessons/$id/reschedule_requests',
            body: {
              if (slots.length > 1)
                'times': [for (final s in slots) s.startsAtWire]
              else
                'starts_at': slot.startsAtWire,
              'scope': widget.scope.wire,
              'until_on': ?widget.untilOn,
              if (widget.scope != SeriesScope.thisLesson)
                'weeks': _weekEntries(slot),
            },
          );
      final details = LessonDetails.fromJson(json);
      container.read(lessonDetailsProvider(id).notifier).replace(details);
      // Home and the schedule now show the lesson as "Reschedule requested".
      container
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider);
      if (mounted) _leave();
    } on ApiError catch (e) {
      if (e.status == 401) return;
      _failed(messenger, container, e.message);
    } on FormatException {
      _failed(
        messenger,
        container,
        'The server sent something the app does not understand.',
      );
    }
  }

  /// Tells the coach what went wrong, then reads the picker and the lesson
  /// again: the time may be gone, or a request may already be waiting.
  void _failed(
    ScaffoldMessengerState messenger,
    ProviderContainer container,
    String message,
  ) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    // The lesson may have changed under the coach (a request already waiting),
    // also when Close was tapped while the call was on its way.
    container.invalidate(lessonDetailsProvider(widget.lessonId));
    if (!mounted) return;
    setState(() {
      _sending = false;
      _chosen = null;
      _picked = const [];
      _weeks = const {};
    });
    ref.invalidate(rescheduleOptionsProvider(_query));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final page = ref.watch(rescheduleOptionsProvider(_query));
    final fresh = page.value;
    if (fresh != null) _last = fresh;
    final options = _last;
    final signedOut = page.hasError && _isSignOut(page.error);
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            _Header(onClose: _leave),
            Expanded(
              child: options == null
                  ? page.hasError && !signedOut
                        ? _Failed(
                            error: page.error!,
                            onRetry: () => ref.invalidate(
                              rescheduleOptionsProvider(_query),
                            ),
                          )
                        : Center(
                            child: CircularProgressIndicator(
                              color: c.emerald700,
                            ),
                          )
                  : _Picker(
                      options: options,
                      loading: page.isLoading,
                      error: page.hasError && !signedOut ? page.error : null,
                      scope: widget.scope,
                      day: _day,
                      chosen: _several ? _picked.lastOrNull : _chosen,
                      chosenStarts: {for (final s in _toSend) s.startsAt},
                      weeks: _weeks,
                      sending: _sending,
                      onDay: (d) => setState(() => _day = d),
                      onChoose: _choose,
                      onWeek: _changeWeek,
                      onPage: _openPage,
                      onRetry: () =>
                          ref.invalidate(rescheduleOptionsProvider(_query)),
                    ),
            ),
            if (options != null)
              _Footer(
                pendingLine: options.pendingLine,
                pickedLine: _picked.length > 1
                    ? _pickedLine(
                        options.lesson.payerName ?? options.lesson.learnerName,
                      )
                    : null,
                button: switch (_toSend) {
                  [] => 'Pick a time',
                  [final one] => one.button ?? 'Pick a time',
                  final many => 'Send ${many.length} times',
                },
                // Send is off until a time is chosen and while one is sent.
                onSend: _toSend.isEmpty || _sending ? null : _send,
              ),
          ],
        ),
      ),
    );
  }

  /// "Lisa picks one: Sun 13 Dec, 9:00 am · Wed 16 Dec, 7:00 am".
  String _pickedLine(String payer) {
    final times = [..._picked]
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final labels = [
      for (final t in times)
        () {
          final at = SgFormat.toSingapore(t.startsAt);
          return '${SgFormat.day(at)}, ${SgFormat.time(at)}';
        }(),
    ];
    return '${_firstName(payer)} picks one: ${labels.join(' · ')}';
  }
}

bool _isSignOut(Object? error) => error is ApiError && error.status == 401;

class _Header extends StatelessWidget {
  const _Header({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space8,
        HiCoachShape.space4,
        HiCoachShape.space8,
        0,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: IconButton(
              tooltip: 'Close',
              onPressed: onClose,
              icon: Icon(Symbols.close_rounded, color: c.ink),
            ),
          ),
          Expanded(
            child: Text(
              'Reschedule',
              textAlign: TextAlign.center,
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// The picker could not be read: the API's own words when it said something.
class _Failed extends StatelessWidget {
  const _Failed({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = error is ApiError
        ? (error as ApiError).message
        : "Couldn't load times.";
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(HiCoachShape.margin),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: HiCoachText.bodyStrong.copyWith(
                  color: context.colors.ink,
                ),
              ),
            ),
            const SizedBox(height: HiCoachShape.space16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

class _Picker extends ConsumerWidget {
  const _Picker({
    required this.options,
    required this.loading,
    required this.error,
    required this.scope,
    required this.day,
    required this.chosen,
    required this.chosenStarts,
    required this.weeks,
    required this.sending,
    required this.onDay,
    required this.onChoose,
    required this.onWeek,
    required this.onPage,
    required this.onRetry,
  });

  final RescheduleOptions options;

  /// Another page is on its way.
  final bool loading;
  final Object? error;
  final SeriesScope scope;
  final DateTime? day;
  final RescheduleSlot? chosen;

  /// The starts of every time chosen (several when moving this lesson only).
  final Set<DateTime> chosenStarts;
  final Map<DateTime, DateTime?> weeks;
  final bool sending;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<RescheduleSlot> onChoose;
  final void Function(TakenWeek week, {required bool pickAnother}) onWeek;
  final void Function(DateTime first, {DateTime? day}) onPage;
  final VoidCallback onRetry;

  // The day picked, or the lesson's own when this week has it, or the first with
  // hours.
  PickerDay get _shown {
    final days = options.days;
    final t = SgFormat.toSingapore(options.lesson.startsAt);
    final own = DateTime.utc(t.year, t.month, t.day);
    return days.where((d) => d.date == day).firstOrNull ??
        days.where((d) => d.date == own && d.offWord == null).firstOrNull ??
        days.firstWhere((d) => d.offWord == null, orElse: () => days.first);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final lesson = options.lesson;
    final days = options.days;
    final shown = days.isEmpty ? null : _shown;
    final booked = SgFormat.toSingapore(lesson.startsAt);
    final place = lesson.locationName;
    final today = () {
      final t = SgFormat.toSingapore(ref.watch(clockProvider)());
      return DateTime.utc(t.year, t.month, t.day);
    }();
    return HcPageList(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space8,
        HiCoachShape.space20,
        HiCoachShape.space16,
      ),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space16,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space12,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Pick a new time',
                    style: HiCoachText.title1.copyWith(color: c.ink),
                  ),
                ),
                if (scope == SeriesScope.thisLesson)
                  Text(
                    'Pick one time, or several for '
                    '${_firstName(lesson.payerName ?? lesson.learnerName)} '
                    'to choose from.',
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                HcList(
                  children: [
                    HcListRow(
                      lead: HcAvatar(name: lesson.learnerName, photoUrl: null),
                      title: lesson.whoLabel,
                      sub:
                          'Booked ${SgFormat.day(booked)}, '
                          '${SgFormat.time(booked)}'
                          '${place == null ? '' : ' · $place'}',
                    ),
                  ],
                ),
                if ((chosen?.scopeLine ?? options.scopeLine) != null)
                  _ScopeLine(
                    // "This lesson only." is the sheet's answer, as drawn; the
                    // other scopes' lines say it all themselves.
                    lead: scope == SeriesScope.thisLesson
                        ? 'This lesson only.'
                        : null,
                    // An all-later change says what it comes to once a time
                    // is chosen.
                    line: (chosen?.scopeLine ?? options.scopeLine)!,
                  ),
              ],
            ),
            if (days.isNotEmpty && shown != null) ...[
              _Week(
                days: days,
                shown: shown,
                today: today,
                onDay: onDay,
                onPage: onPage,
              ),
              if (loading)
                Padding(
                  padding: const EdgeInsets.all(HiCoachShape.space24),
                  child: Center(
                    child: CircularProgressIndicator(color: c.emerald700),
                  ),
                )
              else if (error != null)
                _Failed(error: error!, onRetry: onRetry)
              else
                _Times(
                  options: options,
                  day: shown,
                  chosenStarts: chosenStarts,
                  onChoose: onChoose,
                  onNextFree: (n) => onPage(n.date, day: n.date),
                ),
              if (!loading &&
                  error == null &&
                  chosen != null &&
                  chosen!.takenWeeks.isNotEmpty)
                IgnorePointer(
                  ignoring: sending,
                  child: TakenWeeksSection(
                    weeks: chosen!.takenWeeks,
                    choices: weeks,
                    payerName: _firstName(
                      lesson.payerName ?? lesson.learnerName,
                    ),
                    onChanged: onWeek,
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

class _ScopeLine extends StatelessWidget {
  const _ScopeLine({required this.lead, required this.line});

  final String? lead;
  final String line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      spacing: HiCoachShape.space8,
      children: [
        ExcludeSemantics(
          child: Icon(Symbols.repeat_rounded, size: 18, color: c.emerald700),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (lead != null)
                  TextSpan(
                    text: '$lead ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                TextSpan(text: line),
              ],
            ),
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// The week's day strip, with the arrows to the week before and after.
class _Week extends StatelessWidget {
  const _Week({
    required this.days,
    required this.shown,
    required this.today,
    required this.onDay,
    required this.onPage,
  });

  final List<PickerDay> days;
  final PickerDay shown;
  final DateTime today;
  final ValueChanged<DateTime> onDay;
  final void Function(DateTime first, {DateTime? day}) onPage;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final first = days.first.date;
    final last = days.last.date;
    // "Sun 13 to Sat 19 Dec", or with both months when the week spans two.
    final start = SgFormat.day(first).split(' ');
    final range =
        '${start[0]} ${start[1]}'
        '${first.month == last.month ? '' : ' ${start[2]}'} to '
        '${SgFormat.day(last)}';
    final canGoBack = first.isAfter(today);
    final canGoOn = last.isBefore(
      today.add(const Duration(days: _pickerDaysAhead)),
    );
    final earlier = first.subtract(const Duration(days: 7));
    return Column(
      spacing: HiCoachShape.space8,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous week',
              onPressed: canGoBack
                  ? () => onPage(earlier.isBefore(today) ? today : earlier)
                  : null,
              icon: Icon(
                Symbols.chevron_left_rounded,
                color: canGoBack ? c.ink : c.grey2,
              ),
            ),
            Expanded(
              child: Text(
                range,
                textAlign: TextAlign.center,
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ),
            IconButton(
              tooltip: 'Next week',
              onPressed: canGoOn
                  ? () => onPage(last.add(const Duration(days: 1)))
                  : null,
              icon: Icon(
                Symbols.chevron_right_rounded,
                color: canGoOn ? c.ink : c.grey2,
              ),
            ),
          ],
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
                today: d.date == today,
              ),
          ],
          selectedIndex: days.indexWhere((d) => d.date == shown.date),
          onSelected: (i) => onDay(days[i].date),
        ),
      ],
    );
  }
}

class _Times extends StatelessWidget {
  const _Times({
    required this.options,
    required this.day,
    required this.chosenStarts,
    required this.onChoose,
    required this.onNextFree,
  });

  final RescheduleOptions options;
  final PickerDay day;
  final Set<DateTime> chosenStarts;
  final ValueChanged<RescheduleSlot> onChoose;
  final ValueChanged<NextFreeDay> onNextFree;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final slots = day.slots;
    final next = day.nextFree;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: HcSectionLabel(
                '${SgFormat.day(day.date)} · ${options.lengthLine}',
              ),
            ),
            if (slots.isNotEmpty)
              Text(
                'Crossed out: busy',
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
          ],
        ),
        Text(
          day.offWord ?? day.hoursLine ?? '',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        if (day.noFreeLine != null)
          Semantics(
            liveRegion: true,
            child: Text(
              day.noFreeLine!,
              style: HiCoachText.label.copyWith(color: c.ink),
            ),
          ),
        if (next != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => onNextFree(next),
              child: Text(next.button),
            ),
          ),
        for (var i = 0; i < slots.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: HiCoachShape.space8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: HiCoachShape.space8,
                children: [
                  for (var j = i; j < i + 2; j++)
                    Expanded(
                      child: j < slots.length
                          ? _Slot(
                              slot: slots[j],
                              chosen: chosenStarts.contains(slots[j].startsAt),
                              onChoose: onChoose,
                            )
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({
    required this.slot,
    required this.chosen,
    required this.onChoose,
  });

  final RescheduleSlot slot;
  final bool chosen;
  final ValueChanged<RescheduleSlot> onChoose;

  @override
  Widget build(BuildContext context) {
    final time = SgFormat.time(SgFormat.toSingapore(slot.startsAt));
    final line = slot.line;
    return HcSlotChip(
      time: time,
      state: !slot.isFree
          ? SlotChipState.blocked
          : chosen
          ? SlotChipState.chosen
          : SlotChipState.free,
      note: line,
      semanticLabel: !slot.isFree && line != null ? '$time, $line' : null,
      onTap: slot.isFree ? () => onChoose(slot) : null,
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.pendingLine,
    required this.pickedLine,
    required this.button,
    required this.onSend,
  });

  final String pendingLine;

  /// The times picked, when there are several.
  final String? pickedLine;
  final String button;
  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space8,
        HiCoachShape.space20,
        HiCoachShape.space16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space16,
              vertical: HiCoachShape.space12,
            ),
            decoration: BoxDecoration(
              color: c.paper2,
              border: Border.all(color: c.line),
              borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
            ),
            child: Text(
              pendingLine,
              style: HiCoachText.label.copyWith(color: c.ink),
            ),
          ),
          if (pickedLine != null)
            Semantics(
              liveRegion: true,
              child: Text(
                pickedLine!,
                style: HiCoachText.label.copyWith(color: c.ink),
              ),
            ),
          FilledButton(onPressed: onSend, child: Text(button)),
        ],
      ),
    );
  }
}
