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
import '../../core/layout/wide_layout.dart';
import '../../core/models/line_names.dart';
import '../../core/push/lock_screen.dart';
import '../../core/widgets/answer_pair.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/label_and_value.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/package_progress.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/disagreement.dart';
import '../lesson/lesson_details.dart' show StudentReportKind;
import '../lesson/student_report.dart';
import '../links/class_no_show.dart';
import '../links/late_cancel.dart';
import '../settings/settings_controller.dart';
import 'decline_sheet.dart';
import 'same_time_stack.dart';
import 'schedule_controller.dart';
import 'schedule_models.dart';

/// Everything waiting for the coach's answer
/// (design/canvas/project/Requests.dc.html).
class RequestsView extends StatelessWidget {
  const RequestsView({super.key, required this.requests});

  final List<CoachRequest> requests;

  @override
  Widget build(BuildContext context) {
    return HcPageList(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space16,
        HiCoachShape.space20,
        HiCoachShape.space16,
      ),
      children: [
        if (requests.isEmpty)
          HcEmptyStateCard(
            title: 'All caught up',
            text: 'Share your booking page so students can ask for times.',
            actionLabel: 'Share your booking page',
            onAction: () => context.go(Routes.inviteFrom(1)),
          )
        else
          RequestCardList(requests: requests),
      ],
    );
  }
}

/// Request cards with Accept and Decline, on Requests and at the top of Home.
/// Accept and Decline answer the request; the sentence in the snackbar is the
/// app's own wording of what the API said. [limit]: only the first so many.
class RequestCardList extends ConsumerStatefulWidget {
  const RequestCardList({
    super.key,
    required this.requests,
    this.limit,
    this.openLessons = true,
    this.onLesson = false,
  });

  final List<CoachRequest> requests;
  final int? limit;

  /// On the page of the lesson asked for: only the answer and what that page
  /// doesn't say, with no card around it.
  final bool onLesson;

  /// Whether tapping a card opens its lesson. Off in the alarm, which covers
  /// the screen the lesson would open on.
  final bool openLessons;

  @override
  ConsumerState<RequestCardList> createState() => _RequestCardListState();
}

class _RequestCardListState extends ConsumerState<RequestCardList> {
  /// An answer is on its way: every Accept and Decline is off until it lands,
  /// so a double tap sends once.
  bool _sending = false;

  /// The answer on its way, once nothing is left to ask the coach: its button
  /// says so.
  ({String request, bool accept})? _onItsWay;

  /// The time picked on each request that offers several, by request id.
  final Map<String, OfferedTime> _picked = {};

  Future<void> _answer(CoachRequest request, {required bool accept}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    // Over the lock screen (the alarm opened the app), the phone is unlocked
    // first; if the coach cancels, nothing is sent or saved.
    if (!await ref.read(overLockScreenProvider.notifier).unlock()) {
      if (mounted) setState(() => _sending = false);
      return;
    }
    if (!mounted) return;
    // Accepting one of several requests for a time declines the others, so
    // the coach is asked first unless they said not to (spec, Joshua, 11 Dec
    // 2026). Declining asks too (D117): in a stack by the same setting, any
    // other request always. A report or a class's question isn't a request.
    var stopAsking = false;
    final stack =
        request.sameTime != null && request.alsoRequestedBy.isNotEmpty;
    final declines =
        !accept &&
        request.groupClass == null &&
        const {
          CoachRequestKind.booking,
          CoachRequestKind.series,
          CoachRequestKind.reschedule,
        }.contains(request.kind);
    if (stack ? (accept || declines) && request.sameTime!.confirm : declines) {
      final answer = accept
          ? await showSameTimeConfirm(context, request)
          : await showDeclineConfirm(
              context,
              name: request.lesson.learnerName,
              told: request.lesson.payerName ?? request.lesson.learnerName,
              move: request.kind == CoachRequestKind.reschedule,
              stack: stack,
            );
      if (answer == null || !mounted) {
        if (mounted) setState(() => _sending = false);
        return;
      }
      stopAsking = answer.dontAskAgain;
    }
    setState(() => _onItsWay = (request: request.id, accept: accept));
    // Nothing waits for the setting, so it can't lose or hold up the answer.
    final container = ProviderScope.containerOf(context, listen: false);
    final stopped = stopAsking ? _stopAsking(container) : null;
    final result = await ref
        .read(requestsProvider.notifier)
        .answer(request, accept: accept, startsAt: _picked[request.id]);
    if (mounted) {
      setState(() {
        _sending = false;
        _onItsWay = null;
        _picked.remove(request.id);
      });
    }
    if (accept && result.ok && request.groupClass == null) {
      await lessonReadAgain(container, request.lesson.id);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(result.message)));
    // The requests that came with the answer may have been read before the
    // setting was saved: read again, the next answer doesn't ask.
    if (stopped != null && await stopped) {
      container.invalidate(requestsProvider);
    }
  }

  /// "Don't ask me again": whether it was saved. If not, the coach is simply
  /// asked again next time.
  Future<bool> _stopAsking(ProviderContainer container) async {
    try {
      await container
          .read(apiClientProvider)
          .patch(
            '/api/v1/coach/settings',
            body: {'confirm_same_time_accept': false},
          );
      container.invalidate(settingsProvider);
      return true;
    } on ApiError {
      return false;
    }
  }

  Widget _card(
    CoachRequest request,
    String Function(String) nameOf, {
    bool inStack = false,
  }) {
    final onItsWay = _onItsWay?.request == request.id
        ? _onItsWay?.accept
        : null;
    if (request.groupClass case final asked?) {
      return _ClassCard(
        key: ValueKey(request.id),
        asked: asked,
        nameOf: nameOf,
        photoUrl: request.learnerPhotoUrl,
        sending: _sending,
        onItsWay: onItsWay,
        opens: widget.openLessons,
        onAnswer: (yes) => _answer(request, accept: yes),
      );
    }
    return _RequestCard(
      key: ValueKey(request.id),
      request: request,
      nameOf: nameOf,
      inStack: inStack,
      onLesson: widget.onLesson,
      sending: _sending,
      onItsWay: onItsWay,
      opens: widget.openLessons && !widget.onLesson,
      picked: _picked[request.id],
      onPick: (t) => setState(() => _picked[request.id] = t),
      onAnswer: (accept) => _answer(request, accept: accept),
    );
  }

  @override
  Widget build(BuildContext context) {
    final limit = widget.limit;
    final all = sameTimeStacks(widget.requests);
    final items = limit == null ? all : all.take(limit).toList();
    // Over the lock screen anyone can read the alarm, so it says first names
    // (spec, Joshua, 22 Dec 2026).
    final short = ref.watch(overLockScreenProvider)
        ? lineNames([
            for (final r in widget.requests) ...[
              r.learnerName,
              if (r.groupClass == null) ?r.lesson.payerName,
              ...r.alsoRequestedBy,
            ],
          ])
        : const <String, String>{};
    String nameOf(String name) => short[name] ?? name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: HiCoachShape.space12),
          if (items[i].length == 1)
            _card(items[i].single, nameOf)
          else
            SameTimeStack(
              key: ValueKey('stack-${items[i].first.sameTime!.id}'),
              requests: items[i],
              nameOf: nameOf,
              cardFor: (r) => _card(r, nameOf, inStack: true),
            ),
        ],
      ],
    );
  }
}

/// The requests as they are shown, in order: one per request, except that
/// requests competing for one time are one stack, where the oldest of them
/// is. A stack counts as one towards a limit.
List<List<CoachRequest>> sameTimeStacks(List<CoachRequest> requests) {
  final items = <List<CoachRequest>>[];
  final stacks = <String, List<CoachRequest>>{};
  for (final request in requests) {
    final id = request.sameTime?.id;
    if (id == null) {
      items.add([request]);
    } else if (stacks[id] case final stack?) {
      stack.add(request);
    } else {
      items.add(stacks[id] = [request]);
    }
  }
  return items;
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    super.key,
    required this.request,
    required this.nameOf,
    required this.sending,
    required this.onItsWay,
    required this.opens,
    required this.picked,
    required this.onPick,
    required this.onAnswer,
    this.inStack = false,
    this.onLesson = false,
  });

  final CoachRequest request;

  /// How a student is named here: in short over the lock screen.
  final String Function(String name) nameOf;
  final bool sending;

  /// This request's answer on its way: true for Accept, false for Decline,
  /// null when none is.
  final bool? onItsWay;

  /// See [RequestCardList.onLesson].
  final bool onLesson;

  /// In a stack of requests for the same time (SameTimeStack): the card is
  /// raised, says how long the student has had lessons with the coach and how
  /// the request compares, and leaves out "also asked for this time", which
  /// the stack says.
  final bool inStack;

  /// Whether a tap opens the lesson.
  final bool opens;

  /// The time picked, when the request offers several; null until one is.
  final OfferedTime? picked;
  final ValueChanged<OfferedTime> onPick;
  final void Function(bool accept) onAnswer;

  String get _ariaKind => switch (request.kind) {
    CoachRequestKind.booking => 'Booking request',
    CoachRequestKind.series =>
      request.classLines.isEmpty
          ? 'Weekly lesson request'
          : 'Weekly class request',
    CoachRequestKind.reschedule => 'Reschedule request',
    CoachRequestKind.report => request.report!.kind.title,
    CoachRequestKind.disagreement ||
    CoachRequestKind.classDisagreement => 'Disagreement',
    CoachRequestKind.lateClassCancel => 'Cancelled late',
    CoachRequestKind.classNoShow ||
    CoachRequestKind.classWeather => request.groupClass!.report!.kind.title,
  };

  /// "Priya Lim also asked for this time. If you accept James, we'll inform
  /// Priya and show your other open times."
  String get _sameTime {
    final others = request.alsoRequestedBy;
    final first = firstNameOf(request.lesson.learnerName);
    final whom = others.length == 1 ? firstNameOf(others.first) : 'them';
    return '${joinNames([for (final o in others) nameOf(o)])} also asked for '
        'this time. If you accept '
        "$first, we'll inform $whom and show your other open times.";
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lesson = request.lesson;
    final name = nameOf(lesson.learnerName);
    final age = lesson.learnerAge;
    final named = age == null ? name : '$name, $age';
    // Who wrote the note and offered the times: a child's parent, not the
    // child.
    final asker =
        request.askedBy ?? firstNameOf(lesson.payerName ?? lesson.learnerName);
    final start = SgFormat.toSingapore(lesson.startsAt);
    final length = SgFormat.length(lesson.duration);
    final place = lesson.placeLine;
    final note = request.studentNote;
    final series = request.series;
    final report = request.report;
    final disagreement = request.disagreement;
    // A student's report or disagreement is about the booked time, whatever
    // else waits on it.
    final reschedule = report == null && disagreement == null
        ? lesson.reschedule
        : null;
    final sameTime = inStack ? request.sameTime : null;
    // A series request has no lesson yet (its card carries the series id), so
    // only a booking or a reschedule request opens a lesson.
    final VoidCallback? open = !opens || request.kind == CoachRequestKind.series
        ? null
        : () => context.push(Routes.lesson(lesson.id));
    return HcPressable(
      radius: BorderRadius.circular(HiCoachShape.radiusLg),
      onTap: open,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        // The times are buttons: each piece is read where it stands, not all
        // of them before the buttons.
        explicitChildNodes: true,
        header: !onLesson,
        button: request.kind != CoachRequestKind.series && !onLesson,
        onTap: open,
        label: report?.kind == StudentReportKind.lostHold
            ? '$_ariaKind, $named'
            : '$_ariaKind from $named',
        child: Container(
          width: double.infinity,
          padding: onLesson
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space16,
                  vertical: 14,
                ),
          decoration: onLesson
              ? null
              : BoxDecoration(
                  color: pressed ? c.emerald50 : c.paper,
                  border: Border.all(color: pressed ? c.emerald600 : c.line),
                  borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
                  boxShadow: inStack ? const [HiCoachShape.shadowCard] : null,
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              if (!onLesson)
                Row(
                  children: [
                    HcAvatar(
                      name: lesson.learnerName,
                      photoUrl: request.learnerPhotoUrl,
                    ),
                    const SizedBox(width: HiCoachShape.space12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          // The card says the name, and is the heading.
                          ExcludeSemantics(
                            child: Text(
                              named,
                              style: HiCoachText.bodyStrong.copyWith(
                                color: c.ink,
                              ),
                            ),
                          ),
                          // Which parent it is, for a child.
                          if (lesson.payerName case final payer?)
                            Text(
                              'Paid by ${nameOf(payer)}',
                              style: HiCoachText.caption.copyWith(
                                color: c.grey,
                              ),
                            ),
                          if (sameTime != null)
                            Text(
                              sameTime.historyLine,
                              style: HiCoachText.caption.copyWith(
                                color: c.grey,
                              ),
                            ),
                          HcStatusChip.forLesson(lesson),
                        ],
                      ),
                    ),
                  ],
                ),
              if (sameTime?.compareLine case final line?)
                _CompareLine(text: line),
              if (series != null)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: HiCoachShape.space8,
                  children: [
                    HcSeriesMark(weekday: series.weekday),
                    Text(
                      '${SgFormat.time(start)} · $length, from '
                      '${SgFormat.day(start)}',
                      style: HiCoachText.label.copyWith(color: c.ink),
                    ),
                  ],
                )
              else if (!onLesson && reschedule == null && request.times == null)
                _Line(
                  icon: Symbols.calendar_today_rounded,
                  text:
                      '${SgFormat.day(start)}, ${SgFormat.time(start)} · '
                      '$length',
                ),
              if (request.makeUpLine case final line?)
                _Line(icon: Symbols.event_repeat_rounded, text: line),
              if (request.outsideHoursLine case final line?)
                _Line(icon: Symbols.more_time_rounded, text: line),
              for (final (i, line) in request.classLines.indexed)
                if (i == 0)
                  _Line(icon: Symbols.groups_rounded, text: line)
                else
                  Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
              if (request.sportLine case final line? when !onLesson)
                _Line(icon: Symbols.sports_rounded, text: line),
              if (place != null && !onLesson)
                _Line(icon: Symbols.location_on_rounded, text: place),
              if (request.placeLine case final line? when !onLesson)
                if (place == null)
                  _Line(icon: Symbols.location_on_rounded, text: line)
                else
                  Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
              if (report != null) ...[
                _Line(icon: report.kind.icon, text: report.line),
                _Line(
                  icon: Symbols.schedule_rounded,
                  text: report.answerByLine,
                ),
              ],
              if (disagreement != null) ...[
                _Line(icon: disagreementIcon, text: disagreement.line),
                _Words(text: disagreement.text),
              ],
              if (lesson.money case final money?)
                _Line(
                  icon: Symbols.account_balance_wallet_rounded,
                  text: money.line,
                ),
              if (lesson.credit case final credit?)
                HcPackageProgress(credit: credit),
              if (reschedule != null && request.times != null) ...[
                _Times(
                  booked: '${SgFormat.day(start)}, ${SgFormat.time(start)}',
                  fresh: null,
                ),
                Text(
                  'Pick one of the times $asker offered · $length',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
                for (final t in request.times!)
                  _TimeOption(
                    time: t,
                    selected: picked?.startsAt == t.startsAt,
                    enabled: !sending,
                    onPick: () => onPick(t),
                  ),
                Text(
                  'The ${SgFormat.time(start)} lesson stands unless you accept.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ] else if (reschedule == null && request.times != null) ...[
                // A booking offering several times: the coach books one.
                Text(
                  'Pick one of the times $asker offered · $length',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
                for (final t in request.times!)
                  _TimeOption(
                    time: t,
                    selected: picked?.startsAt == t.startsAt,
                    enabled: !sending,
                    onPick: () => onPick(t),
                  ),
              ] else if (reschedule != null) ...[
                _Times(
                  booked: '${SgFormat.day(start)}, ${SgFormat.time(start)}',
                  fresh: () {
                    final next = SgFormat.toSingapore(reschedule.newStartsAt);
                    final len = SgFormat.length(
                      reschedule.newEndsAt.difference(reschedule.newStartsAt),
                    );
                    return '${SgFormat.day(next)}, ${SgFormat.time(next)} · '
                        '$len';
                  }(),
                ),
                if (request.changeLine case final line?)
                  _Line(icon: Symbols.repeat_rounded, text: line),
                Text(
                  'The ${SgFormat.time(start)} lesson stands unless you accept.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              ],
              if (note != null && note.isNotEmpty)
                _Words(label: "$asker's note", text: note),
              if (request.alsoRequestedBy.isNotEmpty && !inStack)
                Text(
                  _sameTime,
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
              const SizedBox(height: HiCoachShape.space4),
              if (disagreement != null)
                // The words are written on the lesson, with its details.
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => context.push(Routes.lesson(lesson.id)),
                    child: const Text('Open the lesson'),
                  ),
                )
              else
                HcAnswerPair(
                  decline: _AnswerButton(
                    who: name,
                    label: onItsWay == false
                        ? 'Sending…'
                        : report?.kind.declineLabel ?? 'Decline',
                    accept: false,
                    sending: sending,
                    onPressed: () => onAnswer(false),
                  ),
                  accept: _AnswerButton(
                    who: name,
                    sending: sending,
                    // A request offering several times waits for a pick.
                    onPressed: request.times != null && picked == null
                        ? null
                        : () => onAnswer(true),
                    label: onItsWay == true
                        ? 'Sending…'
                        : report != null
                        ? report.kind.agreeLabel
                        : series == null
                        ? 'Accept'
                        : 'Accept ${SgFormat.everyWeekday(series.weekday).replaceFirst('Every', 'every')}',
                    accept: true,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What is asked about a group class: a student who cancelled late, with what
/// the others pay with each answer, one who reports that the coach didn't
/// show up, or one who disagrees with how that was settled, answered on the
/// class. A tap opens the class.
class _ClassCard extends StatelessWidget {
  const _ClassCard({
    super.key,
    required this.asked,
    required this.nameOf,
    required this.photoUrl,
    required this.sending,
    required this.onItsWay,
    required this.opens,
    required this.onAnswer,
  });

  final ClassRequest asked;
  final String Function(String name) nameOf;
  final String? photoUrl;
  final bool sending;

  /// The answer to this one on its way, whose button says so.
  final bool? onItsWay;
  final bool opens;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cancel = asked.cancel;
    final report = asked.report;
    final disagreement = asked.disagreement;
    final start = SgFormat.toSingapore(asked.startsAt);
    final length = SgFormat.length(asked.endsAt.difference(asked.startsAt));
    final VoidCallback? open = opens
        ? () => context.push(Routes.groupClass(asked.classId))
        : null;
    return HcPressable(
      radius: BorderRadius.circular(HiCoachShape.radiusLg),
      onTap: open,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        explicitChildNodes: true,
        header: true,
        button: opens,
        onTap: open,
        label: cancel != null
            ? 'Cancelled late, ${nameOf(asked.learnerName)}'
            : disagreement != null
            ? 'Disagreement from ${nameOf(asked.learnerName)}'
            : '${report?.kind.title} from '
                  '${nameOf(asked.learnerName)}',
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : c.paper,
            border: Border.all(color: pressed ? c.emerald600 : c.line),
            borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: HiCoachShape.space8,
            children: [
              Row(
                children: [
                  HcAvatar(name: asked.learnerName, photoUrl: photoUrl),
                  const SizedBox(width: HiCoachShape.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        // The card says the name, and is the heading.
                        ExcludeSemantics(
                          child: Text(
                            nameOf(asked.learnerName),
                            style: HiCoachText.bodyStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                        ),
                        if (cancel != null)
                          const ExcludeSemantics(
                            child: HcStatusChip(
                              kind: StatusChipKind.cancelledLate,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              _Line(icon: Symbols.groups_rounded, text: asked.title),
              _Line(
                icon: Symbols.calendar_today_rounded,
                text:
                    '${SgFormat.day(start)}, ${SgFormat.time(start)} · '
                    '$length',
              ),
              _Line(
                icon: Symbols.location_on_rounded,
                text: asked.locationName,
              ),
              if (cancel != null)
                _Line(
                  icon: Symbols.account_balance_wallet_rounded,
                  text: cancel.line,
                ),
              if (report != null)
                _Line(icon: report.kind.icon, text: report.line),
              if (disagreement != null) ...[
                _Line(icon: disagreementIcon, text: disagreement.line),
                _Words(text: disagreement.text),
              ],
              // A tap on a button that is off must not reach the card, which
              // opens the class.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                excludeFromSemantics: true,
                child: disagreement != null
                    // The words are written on the class, with its details.
                    ? FilledButton(
                        onPressed: () =>
                            context.push(Routes.groupClass(asked.classId)),
                        child: const Text('Open the class'),
                      )
                    : cancel != null
                    ? LateCancelQuestion(
                        cancel: cancel,
                        who: nameOf(asked.learnerName),
                        sending: sending,
                        onItsWay: onItsWay,
                        onAnswer: onAnswer,
                      )
                    : ClassNoShowAnswer(
                        kind: report!.kind,
                        answerByLine: report.answerByLine ?? '',
                        who: nameOf(asked.learnerName),
                        sending: sending,
                        onItsWay: onItsWay,
                        onAnswer: onAnswer,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the student wrote, in a quiet box.
class _Words extends StatelessWidget {
  const _Words({this.label, required this.text});

  final String? label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space12,
        vertical: HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: c.paper2,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          if (label != null)
            Text(label!, style: HiCoachText.caption.copyWith(color: c.grey)),
          Text(text, style: HiCoachText.label.copyWith(color: c.ink)),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: c.grey),
        ),
        const SizedBox(width: HiCoachShape.space8),
        Expanded(
          child: HcWholeWords(
            text,
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// One time a reschedule request offers, to pick before accepting. One that
/// can't be picked any more says so ("No longer free") and takes no tap.
class _TimeOption extends StatelessWidget {
  const _TimeOption({
    required this.time,
    required this.selected,
    required this.enabled,
    required this.onPick,
  });

  final OfferedTime time;
  final bool selected;
  final bool enabled;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final free = time.free;
    final radius = BorderRadius.circular(HiCoachShape.radiusMd);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space12,
        vertical: HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: selected ? c.emerald50 : c.paper,
        border: Border.all(color: selected ? c.emerald700 : c.line),
        borderRadius: radius,
      ),
      child: Row(
        spacing: HiCoachShape.space8,
        children: [
          ExcludeSemantics(
            child: Icon(
              selected
                  ? Symbols.radio_button_checked_rounded
                  : Symbols.radio_button_unchecked_rounded,
              size: 20,
              color: !free
                  ? c.grey2
                  : selected
                  ? c.emerald700
                  : c.grey,
            ),
          ),
          Expanded(
            child: Text(
              time.label,
              style: HiCoachText.label.copyWith(
                color: free ? c.ink : c.grey,
                fontWeight: selected ? FontWeight.w600 : null,
                decoration: free ? null : TextDecoration.lineThrough,
              ),
            ),
          ),
          if (time.line != null)
            Text(
              time.line!,
              style: HiCoachText.caption.copyWith(color: c.grey),
            ),
        ],
      ),
    );
    return HcTapSemantics(
      button: free,
      selected: selected,
      enabled: free && enabled,
      label: time.line == null ? time.label : '${time.label}, ${time.line}',
      excludeSemantics: true,
      onTap: free && enabled ? onPick : null,
      // A time that takes no tap still keeps it from the card behind it,
      // which opens the lesson.
      child: GestureDetector(
        key: ValueKey('offered-${time.startsAtWire}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: HcPressable(
          onTap: free && enabled ? onPick : null,
          radius: radius,
          builder: (_, _) => row,
        ),
      ),
    );
  }
}

/// How a request in a stack compares with the others ("S$7.72 more than
/// Priya"), in words the API wrote. Grey, not green or red: it states a fact
/// and doesn't pick a student for the coach.
class _CompareLine extends StatelessWidget {
  const _CompareLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space12,
        vertical: HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: c.paper2,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          ExcludeSemantics(
            child: Icon(
              Symbols.compare_arrows_rounded,
              size: 18,
              color: c.grey,
            ),
          ),
          Expanded(
            child: Text(text, style: HiCoachText.label.copyWith(color: c.ink)),
          ),
        ],
      ),
    );
  }
}

/// "Booked" (struck through) and "New time" (none when the coach picks one of
/// several).
class _Times extends StatelessWidget {
  const _Times({required this.booked, required this.fresh});

  final String booked;
  final String? fresh;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final caption = HiCoachText.caption.copyWith(color: c.grey);
    // With large text each time goes under its label when both don't fit side
    // by side: beside it, the time had no room for a word.
    if (HcLayout.crowdedOf(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space4,
        children: [
          HcLabelAndValue(
            label: Text('Booked', style: caption),
            value: HcWholeWords(
              booked,
              style: HiCoachText.label.copyWith(
                color: c.grey,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ),
          if (fresh case final fresh?)
            HcLabelAndValue(
              label: Text('New time', style: caption),
              value: HcWholeWords(
                fresh,
                style: HiCoachText.label.copyWith(
                  color: c.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      );
    }
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      defaultColumnWidth: const IntrinsicColumnWidth(),
      columnWidths: const {1: FlexColumnWidth()},
      children: [
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: HiCoachShape.space12),
              child: Text('Booked', style: caption),
            ),
            Text(
              booked,
              style: HiCoachText.label.copyWith(
                color: c.grey,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
        ),
        if (fresh case final fresh?)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: HiCoachShape.space12),
                child: Text('New time', style: caption),
              ),
              Text(
                fresh,
                style: HiCoachText.label.copyWith(
                  color: c.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Accept or Decline. Off while an answer is on its way; a tap on it never
/// reaches the card behind it (which opens the lesson).
class _AnswerButton extends StatelessWidget {
  const _AnswerButton({
    required this.label,
    required this.who,
    required this.accept,
    required this.sending,
    required this.onPressed,
  });

  final String label;

  /// Whose request it answers, for screen readers: a page has several.
  final String who;
  final bool accept;
  final bool sending;

  /// Null keeps the button off (a time still to pick).
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Off until a time is picked: greyed, so it reads as not ready yet. While
    // sending it keeps its colour (the answer is on its way).
    final unpicked = !sending && onPressed == null;
    final live = accept && !unpicked;
    final button = OutlinedButton(
      onPressed: sending ? null : onPressed,
      style:
          OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space12,
              vertical: HiCoachShape.space12,
            ),
            disabledForegroundColor: live ? c.emerald800 : c.grey,
          ).copyWith(
            side: hcButtonSide(
              c,
              rest: BorderSide(color: live ? c.emerald700 : c.line),
            ),
          ),
      child: HcWholeWords(
        label,
        textAlign: TextAlign.center,
        semanticsLabel: '$label, $who',
      ),
    );
    // A button that is off has no tap of its own, so the tap would fall
    // through to the card and open the lesson: absorb it.
    return sending || onPressed == null
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: button,
          )
        : button;
  }
}
