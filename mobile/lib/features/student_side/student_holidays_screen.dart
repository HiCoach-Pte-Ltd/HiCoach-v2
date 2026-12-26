import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/page_band.dart';
import '../holiday/date_range_grid.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../student_holiday/student_holiday_screens.dart'
    show HolidayNote, HolidayReviewLines;
import 'holiday_models.dart';
import 'student_lesson_screen.dart' show StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

// "Holidays" in the app (spec, "Student holidays", "Student holidays in the
// app's API"; piece A9, 3): hicoach.app's page and its review pages, in the
// server's words. The app works out nothing a holiday does to lessons or
// money: it picks days, asks the server what they would change, and sends
// back what the server's review says to send.

/// Where a refusal about the form is said: by "Who is away?" for nobody
/// ticked, by the dates for anything else (as hicoach.app's form does).
const _who = 'who';
const _dates = 'dates';

String _field(Object error) =>
    error is ApiError && error.code == 'holiday_nobody' ? _who : _dates;

/// A 401 is a sign-out the session is already acting on.
bool _signedOut(Object error) => error is ApiError && error.status == 401;

/// The days picked so far: a tap on a day is the first day, the next tap on
/// it or later the last, and a third tap starts again. With [fixedFrom] (a
/// holiday that has started) every tap is the last day.
({DateTime? from, DateTime? to}) _pick(
  ({DateTime? from, DateTime? to}) picked,
  DateTime day, {
  DateTime? fixedFrom,
}) {
  final from = picked.from;
  if (fixedFrom != null) return (from: fixedFrom, to: day);
  if (from == null || picked.to != null || day.isBefore(from)) {
    return (from: day, to: null);
  }
  return (from: from, to: day);
}

/// "Holidays", from the Account tab: each holiday set (dates, who, who set
/// it) with Change dates and Remove holiday where the server allows them,
/// the empty state's words, and "Add a holiday". Each change is asked first
/// in a sheet with the server's review; its notice shows in the bar at the
/// bottom and the screen redraws from the answer. A refusal says the
/// server's sentence where the person is looking and keeps what they
/// picked. One change at a time: the buttons are off while one is on its
/// way.
class StudentHolidaysScreen extends ConsumerStatefulWidget {
  const StudentHolidaysScreen({super.key});

  @override
  ConsumerState<StudentHolidaysScreen> createState() =>
      _StudentHolidaysScreenState();
}

class _StudentHolidaysScreenState extends ConsumerState<StudentHolidaysScreen> {
  ({DateTime? from, DateTime? to}) _days = (from: null, to: null);

  /// The first day of the month shown; null is the earliest day's month.
  DateTime? _month;

  /// Who is ticked; null is as the server ticks them.
  Set<String>? _ticked;
  bool _sending = false;

  /// The refusal and where it belongs: [_dates], [_who] or a holiday's id.
  ({String at, String message})? _refusal;

  /// The review whose button was pressed and whose answer was lost: the
  /// holiday may be set by now.
  MyHolidayReview? _lost;

  /// The holiday whose removal was sent and whose answer was lost.
  String? _lostRemoval;

  MyHolidaysController get _holidays => ref.read(myHolidaysProvider.notifier);

  /// Reads a review, asks with it, and does it. A refusal at any step is
  /// said at [at] (or by the form's field for the form).
  Future<void> _run({
    required String? at,
    required Future<MyHolidayReview> Function() review,
    required Future<String> Function(MyHolidayReview review) send,
    VoidCallback? done,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    var confirmed = false;
    try {
      final notice = await _askAndSend(
        this,
        review,
        send,
        // One sent before was confirmed then.
        confirmedBefore: (asked) => identical(asked, _lost),
        onSend: (asked) {
          confirmed = true;
          if (at == null) _lost = asked;
        },
      );
      if (notice == null) return;
      if (at == null) _lost = null;
      sayNotice(messenger, notice);
      if (mounted) done?.call();
    } on Object catch (e) {
      final removedBefore = at != null && at == _lostRemoval;
      if (confirmed && at == null && !answerLost(e)) _lost = null;
      if (confirmed && at != null && answerLost(e)) _lostRemoval = at;
      if (confirmed && saidOnceClosed(this, messenger, e)) return;
      if (!mounted || _signedOut(e)) return;
      // Gone already (removed on another phone): say so and read the list
      // again, so its card does not stay. When this screen asked for it, that
      // is what it did.
      if (e is ApiError && e.status == 404) {
        sayNotice(
          messenger,
          removedBefore ? 'The holiday is removed.' : refusalMessage(e),
        );
        ref.invalidate(myHolidaysProvider);
        return;
      }
      setState(
        () => _refusal = (at: at ?? _field(e), message: refusalMessage(e)),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// What the form asks for, reviewed. The server says what a missing day or
  /// nobody ticked means. When the same was sent before and its answer lost,
  /// the server refuses a new review for the holiday it set: the one sent is
  /// sent again, and answered as the first time.
  Future<MyHolidayReview> _reviewed(
    MyHolidayForm form,
    Set<String> ticked,
  ) async {
    final (from, to) = (_days.from, _days.to);
    final who = [
      for (final p in form.people)
        if (!form.askWho || ticked.contains(p.id)) p.id,
    ];
    try {
      return await _holidays.preview(from, to, form.askWho ? who : null);
    } on ApiError catch (e) {
      final lost = _lost;
      if (e.code != 'holiday_overlaps' ||
          lost == null ||
          from == null ||
          to == null ||
          lost.startsOn != isoDate(from) ||
          lost.endsOn != isoDate(to) ||
          !setEquals(lost.learnerIds.toSet(), who.toSet())) {
        rethrow;
      }
      return lost;
    }
  }

  void _add(MyHolidayForm form, Set<String> ticked) => _run(
    at: null,
    review: () => _reviewed(form, ticked),
    send: _holidays.set,
    done: () => setState(() {
      _days = (from: null, to: null);
      _ticked = null;
    }),
  );

  void _remove(MyHoliday holiday) => _run(
    at: holiday.id,
    review: () => _holidays.removePreview(holiday.id),
    send: (review) => _holidays.remove(holiday.id, review),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(myHolidaysProvider);
    final screen = state.value;
    final refusal = _refusal;
    String? said(String at) =>
        refusal != null && refusal.at == at ? refusal.message : null;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(myHolidaysProvider.future);
      },
      band: StudentPageBand(
        when: screen?.title ?? 'Holidays',
        about: screen?.intro,
        back: Routes.studentAccount,
      ),
      children: screen == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load your holidays.",
                onRetry: () => ref.invalidate(myHolidaysProvider),
              ),
            ]
          : [
              if (screen.holidays.isEmpty)
                HcEmptyStateCard(
                  title: screen.noneLine ?? '',
                  text: screen.noneHint ?? screen.nobodyLine ?? '',
                  actionLabel: screen.nobodyLine == null
                      ? null
                      : 'Find a coach',
                  onAction: () => context.push(Routes.studentFind),
                )
              else
                for (final holiday in screen.holidays)
                  _HolidayCard(
                    key: ValueKey('holiday-${holiday.id}'),
                    holiday: holiday,
                    words: screen.words,
                    sending: _sending,
                    refusal: said(holiday.id),
                    onChange: () =>
                        context.push(Routes.studentHolidayChange(holiday.id)),
                    onRemove: () => _remove(holiday),
                  ),
              if (screen.add case final form?) _addForm(screen, form, said),
            ],
    );
  }

  Widget _addForm(
    MyHolidays screen,
    MyHolidayForm form,
    String? Function(String at) said,
  ) {
    final c = context.colors;
    final ticked =
        _ticked ??
        {
          for (final p in form.people)
            if (p.ticked) p.id,
        };
    final earliest = screen.earliestDay;
    final month = _month ?? DateTime.utc(earliest.year, earliest.month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space12,
      children: [
        const SizedBox(height: HiCoachShape.space8),
        Semantics(
          header: true,
          child: Text(
            form.title,
            style: HiCoachText.title2.copyWith(color: c.ink),
          ),
        ),
        HolidayDays(words: screen.words, from: _days.from, to: _days.to),
        DateRangeGrid(
          month: month,
          today: earliest,
          from: _days.from,
          to: _days.to,
          unavailable: (day) => day.isBefore(earliest) ? 'past' : null,
          onPick: (day) => setState(() => _days = _pick(_days, day)),
          onMonth: (delta) => setState(
            () => _month = DateTime.utc(month.year, month.month + delta),
          ),
        ),
        // With nobody to tick, a "who" refusal is said here too.
        if (said(_dates) ?? (form.askWho ? null : said(_who))
            case final message?)
          StudentRefusal(message),
        if (form.askWho) ...[
          Text(
            form.whoLabel,
            style: HiCoachText.labelStrong.copyWith(color: c.ink),
          ),
          HcList(
            children: [
              for (final person in form.people)
                // Its own Material: a ListTile can't draw its ink through
                // the list's coloured box.
                Material(
                  type: MaterialType.transparency,
                  child: CheckboxListTile(
                    key: ValueKey('who-${person.id}'),
                    value: ticked.contains(person.id),
                    onChanged: _sending
                        ? null
                        : (on) => setState(
                            () => _ticked = on == true
                                ? {...ticked, person.id}
                                : ({...ticked}..remove(person.id)),
                          ),
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: c.emerald700,
                    title: Text(
                      person.name,
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                  ),
                ),
            ],
          ),
          if (said(_who) case final message?) StudentRefusal(message),
        ],
        FilledButton(
          onPressed: _sending ? null : () => _add(form, ticked),
          child: Text(form.button),
        ),
      ],
    );
  }
}

/// One holiday: its dates, who is away and who set it, then Change dates and
/// Remove holiday when the server offers them.
class _HolidayCard extends StatelessWidget {
  const _HolidayCard({
    super.key,
    required this.holiday,
    required this.words,
    required this.sending,
    required this.refusal,
    required this.onChange,
    required this.onRemove,
  });

  final MyHoliday holiday;
  final MyHolidayWords words;
  final bool sending;
  final String? refusal;
  final VoidCallback onChange;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = !sending;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space4,
        children: [
          Semantics(
            header: true,
            child: Text(
              holiday.dates,
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
          ),
          Text(
            holiday.who,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          if (holiday.setByLine case final line?)
            Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
          if (refusal case final refusal?) ...[
            const SizedBox(height: HiCoachShape.space8),
            StudentRefusal(refusal),
          ],
          if (holiday.mayChange) ...[
            const SizedBox(height: HiCoachShape.space8),
            Wrap(
              spacing: HiCoachShape.space12,
              runSpacing: HiCoachShape.space8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // A screen reader hears which holiday each button is for.
                OutlinedButton(
                  onPressed: on ? onChange : null,
                  child: Text(
                    words.change,
                    semanticsLabel:
                        '${words.change}, ${holiday.dates}, ${holiday.who}',
                  ),
                ),
                TextButton(
                  onPressed: on ? onRemove : null,
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  child: Text(
                    words.remove,
                    semanticsLabel:
                        '${words.remove}, ${holiday.dates}, ${holiday.who}',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The first and last day picked, under the server's labels; "Tap a day"
/// for the one still to pick.
class HolidayDays extends StatelessWidget {
  const HolidayDays({
    super.key,
    required this.words,
    required this.from,
    required this.to,
  });

  final MyHolidayWords words;
  final DateTime? from;
  final DateTime? to;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget day(String label, DateTime? value) => Expanded(
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: HiCoachText.label.copyWith(color: c.grey)),
            Text(
              value == null ? 'Tap a day' : SgFormat.day(value),
              style: HiCoachText.bodyStrong.copyWith(
                color: value == null ? c.grey : c.ink,
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space16,
        children: [day(words.firstDay, from), day(words.lastDay, to)],
      ),
    );
  }
}

/// New dates for one holiday: the month with its days picked; tap a new
/// first day, then a last. One that has started keeps its first day. "See
/// what it changes" asks the server, and the sheet asks before anything
/// changes; once changed, Back to Holidays with the notice.
class StudentHolidayChangeScreen extends ConsumerStatefulWidget {
  const StudentHolidayChangeScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<StudentHolidayChangeScreen> createState() =>
      _StudentHolidayChangeScreenState();
}

class _StudentHolidayChangeScreenState
    extends ConsumerState<StudentHolidayChangeScreen> {
  /// Null until the holiday is read: then its own dates.
  ({DateTime? from, DateTime? to})? _days;
  DateTime? _month;
  bool _sending = false;
  String? _refusal;

  Future<void> _change(MyHoliday holiday, DateTime? from, DateTime? to) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final holidays = ref.read(myHolidaysProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    var confirmed = false;
    try {
      final notice = await _askAndSend(
        this,
        () => holidays.changePreview(holiday.id, from, to),
        (review) => holidays.change(holiday.id, review),
        onSend: (_) => confirmed = true,
      );
      if (notice == null) return;
      sayNotice(messenger, notice);
      if (!mounted || !stillOpen(this)) return;
      leaveSaved(context, Routes.studentHolidays);
    } on Object catch (e) {
      if (confirmed && saidOnceClosed(this, messenger, e)) return;
      if (!mounted || _signedOut(e)) return;
      setState(() => _refusal = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(myHolidaysProvider);
    final screen = state.value;
    final holiday = screen?.holidays
        .where((h) => h.id == widget.id)
        .firstOrNull;
    return StudentBandPage(
      onRefresh: () => ref.refresh(myHolidaysProvider.future),
      band: StudentPageBand(
        when: screen?.words.change,
        about: holiday?.dates,
        back: Routes.studentHolidays,
      ),
      children: [
        if (screen == null)
          StudentNotLoaded(
            state: state,
            failed: "Couldn't load your holidays.",
            onRetry: () => ref.invalidate(myHolidaysProvider),
          )
        else if (holiday == null)
          // Removed or over meanwhile (another parent, another phone).
          Text(
            "This holiday isn't on your list any more.",
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          )
        else
          ..._form(screen, holiday),
      ],
    );
  }

  List<Widget> _form(MyHolidays screen, MyHoliday holiday) {
    final c = context.colors;
    final days = _days ?? (from: holiday.startsOn, to: holiday.endsOn);
    final earliest = screen.earliestDay;
    final fixed = holiday.firstDayStays ? holiday.startsOn : null;
    final shown = days.from == null || days.from!.isBefore(earliest)
        ? earliest
        : days.from!;
    final month = _month ?? DateTime.utc(shown.year, shown.month);
    return [
      Text(holiday.who, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
      if (fixed != null)
        Text(
          'It has started, so its first day stays. Tap the new last day.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
      HolidayDays(words: screen.words, from: days.from, to: days.to),
      DateRangeGrid(
        month: month,
        today: earliest,
        from: days.from,
        to: days.to,
        unavailable: (day) {
          if (day.isBefore(earliest)) return 'past';
          if (fixed != null && day.isBefore(fixed)) {
            return 'before the first day, which stays';
          }
          return null;
        },
        onPick: (day) =>
            setState(() => _days = _pick(days, day, fixedFrom: fixed)),
        onMonth: (delta) => setState(
          () => _month = DateTime.utc(month.year, month.month + delta),
        ),
      ),
      if (_refusal case final refusal?) StudentRefusal(refusal),
      FilledButton(
        onPressed: _sending ? null : () => _change(holiday, days.from, days.to),
        child: Text(screen.add?.button ?? screen.words.change),
      ),
    ];
  }
}

/// Reads a review, asks with it and sends it: the server's notice, or null when
/// the person went back. When it would do something else by now, nothing is
/// done, and the same is asked again with what it does now.
Future<String?> _askAndSend(
  State state,
  Future<MyHolidayReview> Function() review,
  Future<String> Function(MyHolidayReview review) send, {
  required void Function(MyHolidayReview review) onSend,
  bool Function(MyHolidayReview review)? confirmedBefore,
}) async {
  final context = state.context;
  String? changed;
  while (true) {
    final asked = await review();
    if (!context.mounted || !stillOpen(state)) return null;
    if (confirmedBefore?.call(asked) != true) {
      final sure = await showLessonSheet<bool>(
        context,
        (_) => HolidayReviewSheet(review: asked, changed: changed),
      );
      if (sure != true) return null;
    }
    if (!context.mounted) return null;
    onSend(asked);
    try {
      return await keepUntilDone(
        context,
        myHolidaysProvider,
        () => send(asked),
      );
    } on ApiError catch (e) {
      if (e.code != shownChanged || !stillOpen(state)) rethrow;
      changed = e.message;
    }
  }
}

/// The server's review, asked before a holiday is set, changed or removed:
/// its title and who is away (or the dates before and after), the warning,
/// each lesson and what happens to it, what starts again, who is told, then
/// the server's button and its way back. Pops true for the button.
class HolidayReviewSheet extends ConsumerWidget {
  const HolidayReviewSheet({super.key, required this.review, this.changed});

  final MyHolidayReview review;

  /// Why it is asked again: it would do something else than the last one said.
  final String? changed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    void close(bool yes) => Navigator.of(context).pop(yes);

    return SafeArea(
      // Large text can make it taller than the phone.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetGrabber(),
            if (changed case final changed?) ...[
              StudentRefusal(changed),
              const SizedBox(height: HiCoachShape.space12),
            ],
            Semantics(
              header: true,
              child: Text(
                review.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            for (final line in review.introLines) ...[
              const SizedBox(height: HiCoachShape.space4),
              Text(
                SgFormat.wholeTimes(line),
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ],
            HolidayReviewLines(
              warning: review.warning,
              lines: review.lines,
              notes: [
                if (review.nothingLine case final line?) HolidayNote(line),
                for (final line in review.resumeLines) HolidayNote(line),
                for (final rejoin in review.rejoins)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HolidayNote(rejoin.line),
                      TextButton(
                        onPressed: () => openPage(
                          context,
                          ref.read(sharingProvider),
                          rejoin.webUrl,
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: c.emerald700,
                          padding: EdgeInsets.zero,
                        ),
                        child: Text(rejoin.label),
                      ),
                    ],
                  ),
              ],
              toldLine: review.toldLine,
            ),
            const SizedBox(height: HiCoachShape.space24),
            // Removing is the Danger button, as cancelling a lesson is.
            if (review.removing)
              OutlinedButton(
                onPressed: () => close(true),
                style: dangerButtonStyle(c, ready: true),
                child: Text(review.button),
              )
            else
              FilledButton(
                onPressed: () => close(true),
                child: Text(review.button),
              ),
            const SizedBox(height: HiCoachShape.space8),
            TextButton(
              onPressed: () => close(false),
              child: Text(review.keepLabel),
            ),
          ],
        ),
      ),
    );
  }
}
