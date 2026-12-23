import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/lesson_card.dart' show LessonStatus;
import '../../core/sharing/sharing.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/lesson_action_bar.dart';
import '../../core/widgets/lesson_card.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/not_loaded.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/status_chip.dart';
import '../home/home_controller.dart';
import '../places/open_in_maps.dart';
import '../rain/rain.dart';
import '../schedule/requests_view.dart' show RequestCardList;
import '../schedule/schedule_controller.dart';
import '../schedule/schedule_models.dart'
    show CoachRequest, CoachRequestKind, RequestAnswer;
import 'lesson_controller.dart';
import 'lesson_details.dart';
import '../links/link_models.dart';
import 'cancel_sheet.dart';
import 'disagreement.dart';
import 'edit_details_sheet.dart';
import '../links/share_link_sheet.dart';
import 'reschedule_options.dart' show isoDate, sgWire;
import '../student_holiday/student_holiday_controller.dart';
import 'series_scope_sheet.dart';
import 'skip_week_sheet.dart';
import 'student_no_show.dart';
import 'student_report.dart';
import 'until_picker_sheet.dart';
import 'weather_sheet.dart';
import 'waive_section.dart';

/// What a lesson action says while its journey is built later. Keyed by the
/// action's code; the routes `Routes.lessonLater` use it.
String lessonLaterMessage(String action) {
  final what = switch (action) {
    'message' => 'Messaging',
    _ => 'This',
  };
  return '$what is coming in a later update.';
}

/// One lesson of the coach (design/canvas/project/Lesson-details,
/// Reschedule-sent, Reschedule-accepted and Late-cancel-waive). Shows what the
/// API returns; the sentences about money and credit come ready-made.
class LessonScreen extends ConsumerStatefulWidget {
  const LessonScreen({super.key, required this.id, this.openShare = false});

  final String id;

  /// Opens "Share the link" once the lesson loads: New lesson's last step.
  final bool openShare;

  @override
  ConsumerState<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends ConsumerState<LessonScreen> {
  bool _shareOpened = false;

  String get id => widget.id;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lesson = ref.watch(lessonDetailsProvider(id));
    final details = lesson.value;
    final link = details?.link;
    if (widget.openShare && !_shareOpened && link != null) {
      _shareOpened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          showShareLinkSheet(
            context,
            link.share,
            recipient: _recipient(details!),
          );
        }
      });
    }
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            const _Header(),
            Expanded(
              child: details != null
                  ? _Body(details: details)
                  : lesson.hasError && !_isSignOut(lesson.error)
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(HiCoachShape.margin),
                        child: HcNotLoaded(
                          error: lesson.error,
                          failed: "Couldn't load this lesson.",
                          onRetry: () =>
                              ref.invalidate(lessonDetailsProvider(id)),
                          wayOnLabel: 'Go to your schedule',
                          wayOn: Routes.schedule,
                        ),
                      ),
                    )
                  : Center(
                      child: CircularProgressIndicator(color: c.emerald700),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _isSignOut(Object? error) => error is ApiError && error.status == 401;

class _Header extends StatelessWidget {
  const _Header();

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
              tooltip: 'Back',
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go(Routes.schedule),
              icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
            ),
          ),
          Expanded(
            child: Text(
              'Lesson',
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

/// "Lisa" from "Lisa Moh". A lesson link's "New student" is a placeholder,
/// not a name: it reads "the student" (issue #258), so a line that starts
/// with it goes through [_sentence].
String _firstName(String name) => name == 'New student'
    ? 'the student'
    : name.trim().split(RegExp(r'\s+')).first;

/// [text] with a capital first letter: "the student books the court" reads
/// "The student books the court".
String _sentence(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Who a link's message is for, by first name: the payer, or null for a new
/// student (no payer yet).
String? _recipient(LessonDetails details) {
  final payer = details.card.payerName;
  if (payer != null) return _firstName(payer);
  final learner = details.card.learnerName;
  return learner == 'New student' ? null : _firstName(learner);
}

/// "Sat 12 Dec, 9:00 to 10:00 am"; past midnight it says the day it ends.
String _range(DateTime start, DateTime end) {
  final s = SgFormat.toSingapore(start);
  final e = SgFormat.toSingapore(end);
  final sameDay = s.year == e.year && s.month == e.month && s.day == e.day;
  return sameDay
      ? '${SgFormat.day(s)}, ${SgFormat.times(s, e)}'
      : '${SgFormat.day(s)}, ${SgFormat.time(s)} to '
            '${SgFormat.day(e)}, ${SgFormat.time(e)}';
}

String _dayAndTime(DateTime instant) {
  final s = SgFormat.toSingapore(instant);
  return '${SgFormat.day(s)}, ${SgFormat.time(s)}';
}

class _Body extends ConsumerWidget {
  const _Body({required this.details});

  final LessonDetails details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = details.card;
    final mapsUrl = details.place.mapsUrl;
    final reschedule = details.reschedule;
    final now = ref.watch(clockProvider)();
    final cancellation = details.cancellation;
    final waivable = details.actions.contains(LessonAction.waive);
    // The waiver of a charged cancellation or a weather report, until
    // something is given back.
    final waiver = cancellation?.waiver ?? details.weather?.waiver;
    final openWaiver = waivable && waiver?.currentMinutes == null
        ? waiver
        : null;
    // The person the lesson is for (who pays, else the learner), by first name.
    final student = _firstName(card.payerName ?? card.learnerName);
    final waiting = reschedule?.status == RescheduleStatus.waiting;
    final sent = waiting && reschedule!.requestedBy == RescheduleBy.coach;
    // Who asked for the new time the coach answers: either parent.
    final asker = reschedule?.requestedByName ?? student;
    // Fresh news only: once the lesson has started the banner is old, and one
    // cancelled since hasn't moved anywhere.
    final accepted =
        card.status != LessonStatus.cancelled &&
        reschedule?.status == RescheduleStatus.accepted &&
        reschedule!.requestedBy == RescheduleBy.coach &&
        card.startsAt.isAfter(now);

    final banner = sent
        ? (Symbols.send_rounded, 'Request sent to $student')
        : accepted
        ? (
            Symbols.check_circle_rounded,
            "${reschedule.answeredByName ?? student} accepted. "
                "${_firstName(card.learnerName)}'s lesson has "
                'moved.',
          )
        : null;

    final actions = HcLessonActionBar(
      // The destructive action goes last, whatever order the API lists them.
      actions: [
        for (final a in details.actions)
          // A waiver (charged cancellation or weather) is on the screen
          // itself, and "Change" sits on its waived line. A taught lesson's
          // is a button here until something is given.
          // Holiday needs to know the student, which an older backend
          // doesn't send.
          if (a != LessonAction.cancel &&
              !(a == LessonAction.studentHoliday && details.learner == null) &&
              !(a == LessonAction.waive &&
                  (waiver != null || details.refund?.waivedMinutes != null)))
            _action(context, a, student, started: !card.startsAt.isAfter(now)),
        // Answering the student has its own button, under what they wrote.
        if (details.disagree case final form? when details.disagreement == null)
          HcLessonAction(
            icon: disagreementIcon,
            label: form.label,
            onTap: () => showDisagreeSheet(
              context,
              DisagreedAbout.lesson(card.id),
              form,
            ),
          ),
        if (details.actions.contains(LessonAction.cancel))
          _action(context, LessonAction.cancel, student),
      ],
    );

    return HcPageList(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space8,
        HiCoachShape.space20,
        HiCoachShape.space24,
      ),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space16,
          children: [
            if (banner != null) _Banner(icon: banner.$1, text: banner.$2),
            _Title(details: details),
            if (details.link != null)
              _LinkWaiting(
                link: details.link!,
                onShare: () => showShareLinkSheet(
                  context,
                  details.link!.share,
                  recipient: _recipient(details),
                ),
              ),
            if (details.studentReport case final report?)
              StudentReportSection(lessonId: card.id, report: report),
            if (details.disagreement case final disagreement?)
              DisagreementSection(
                about: DisagreedAbout.lesson(card.id),
                disagreement: disagreement,
                form: details.disagree,
              ),
            if (!waiting) actions,
            if (card.status == LessonStatus.waitingForCoach)
              _AnswerBooking(lessonId: card.id),
            if (waiting)
              _Proposal(
                reschedule: reschedule!,
                student: sent ? student : asker,
                booked: _range(card.startsAt, card.endsAt),
              ),
            // A request the student sent is answered here too, as on the
            // Requests tab.
            if (waiting && !sent)
              _AnswerReschedule(
                lessonId: card.id,
                reschedule: reschedule!,
                student: asker,
              ),
            _Facts(
              details: details,
              now: now,
              student: student,
              waiting: waiting,
              onChangeWaiver: waivable
                  ? () => _changeWaiver(context, student)
                  : null,
              onOpenMap: mapsUrl == null
                  ? null
                  : () => openInMaps(ref, mapsUrl),
              onAddToCalendar: switch (details.calendarFileUrl) {
                final url? =>
                  () => ref.read(sharingProvider).open(Uri.parse(url)),
                null => null,
              },
              onAskAboutRain: () => askAboutRain(context, card),
            ),
            if (card.rain != null) const RainCredit(),
            if (openWaiver != null)
              WaiveSection(
                lessonId: details.card.id,
                name: student,
                waiver: openWaiver,
              ),
            if (reschedule != null &&
                card.status != LessonStatus.cancelled &&
                reschedule.status == RescheduleStatus.accepted &&
                reschedule.lines.isNotEmpty)
              _WhatChanged(lines: reschedule.lines),
            if (waiting) actions,
            _Notes(
              notes: details.notes,
              student: student,
              onRequest:
                  card.status == LessonStatus.waitingForCoach &&
                  _bookingRequests(
                    ref.watch(requestsProvider),
                    card.id,
                  ).isNotEmpty,
            ),
            if (details.edit != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showEditDetails(context, details),
                  icon: const Icon(Symbols.edit_rounded, size: 18),
                  label: const Text('Edit details'),
                ),
              ),
          ],
        ),
      ],
    );
  }

  HcLessonAction _action(
    BuildContext context,
    LessonAction a,
    String student, {
    bool started = true,
  }) {
    final (icon, label) = switch (a) {
      LessonAction.reschedule => (Symbols.edit_calendar_rounded, 'Reschedule'),
      LessonAction.message => (Symbols.chat_bubble_rounded, 'Message'),
      LessonAction.reportWeather => (
        Symbols.cloud_rounded,
        // Decided 12 Dec 2026: before the start nothing has stopped yet.
        started ? 'Weather stop' : 'Weather cancellation',
      ),
      LessonAction.cancel => (Symbols.cancel_rounded, 'Cancel'),
      LessonAction.waive => (Symbols.undo_rounded, 'Give credit back'),
      LessonAction.skipWeek => (Symbols.event_busy_rounded, 'Skip a week'),
      LessonAction.studentNoShow => (
        Symbols.person_off_rounded,
        "Student didn't show up",
      ),
      LessonAction.undoStudentNoShow => (
        Symbols.person_check_rounded,
        'Undo no-show',
      ),
      LessonAction.studentHoliday => (Symbols.beach_access_rounded, 'Holiday'),
    };
    return HcLessonAction(
      icon: icon,
      label: label,
      danger: a == LessonAction.cancel,
      // `push`, so Back returns to the lesson.
      onTap: switch (a) {
        LessonAction.reschedule => () => _reschedule(context),
        LessonAction.skipWeek => () => showSkipWeekSheet(
          context,
          details: details,
        ),
        LessonAction.cancel => () => _cancel(context),
        LessonAction.reportWeather => () => showWeatherSheet(context, details),
        LessonAction.message => () => context.push(
          Routes.chatFromLesson(details.card.id),
        ),
        LessonAction.waive => () => _changeWaiver(context, student),
        LessonAction.studentNoShow ||
        LessonAction.undoStudentNoShow => () => changeStudentNoShow(
          context,
          lessonId: details.card.id,
          student: student,
          undo: a == LessonAction.undoStudentNoShow,
        ),
        LessonAction.studentHoliday => () => _studentHoliday(context),
      },
    );
  }

  /// A holiday for the lesson's student, for lessons with this coach: the
  /// dates come first.
  void _studentHoliday(BuildContext context) {
    final learner = details.learner;
    if (learner == null) return;
    ProviderScope.containerOf(context)
        .read(studentHolidayProvider.notifier)
        .start(learnerId: learner.id, learnerName: learner.name);
    context.push(Routes.studentHolidayDates);
  }

  /// What can be given back on this lesson: a charged cancellation's, a
  /// weather report's, or a taught lesson's.
  WaiverInfo? get _waiver =>
      details.cancellation?.waiver ??
      details.weather?.waiver ??
      details.refund?.waiver;

  /// A lesson of a series asks which lessons first (this one or all later);
  /// a one-off goes straight to the reasons.
  Future<void> _cancel(BuildContext context) async {
    var scope = SeriesScope.thisLesson;
    if (details.series != null) {
      final chosen = await showSeriesScopeSheet(
        context,
        kind: SeriesSheetKind.cancel,
        details: details,
      );
      if (chosen == null || !context.mounted) return;
      scope = chosen;
    }
    await showCancelSheet(context, details, scope);
  }

  /// The amount picker, starting at what was given.
  Future<void> _changeWaiver(BuildContext context, String name) async {
    final waiver = _waiver;
    if (waiver == null) return;
    await showWaiveSheet(
      context,
      lessonId: details.card.id,
      name: name,
      waiver: waiver,
    );
  }

  /// A lesson of a series asks which lessons first; a one-off goes straight to
  /// the picker.
  Future<void> _reschedule(BuildContext context) async {
    final id = details.card.id;
    if (details.series == null) {
      context.push(Routes.reschedule(id));
      return;
    }
    final scope = await showSeriesScopeSheet(
      context,
      kind: SeriesSheetKind.reschedule,
      details: details,
    );
    if (scope == null || !context.mounted) return;
    switch (scope) {
      case SeriesScope.thisLesson:
        context.push(Routes.reschedule(id));
      // A period asks which lesson it ends on first, then the picker.
      case SeriesScope.until:
        final until = await showUntilPicker(context, details);
        if (until == null || !context.mounted) return;
        context.push(
          Routes.reschedule(
            id,
            scope: SeriesScope.until,
            until: isoDate(until),
          ),
        );
      case SeriesScope.allLater:
        context.push(Routes.reschedule(id, scope: SeriesScope.allLater));
    }
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space12,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: c.paper2,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        child: Row(
          spacing: HiCoachShape.space8,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 18, color: c.emerald700)),
            Expanded(
              child: Text(
                text,
                style: HiCoachText.label.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({required this.details});

  final LessonDetails details;

  @override
  Widget build(BuildContext context) {
    final card = details.card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Semantics(
          header: true,
          child: Text(
            details.title,
            style: HiCoachText.title1.copyWith(color: context.colors.ink),
          ),
        ),
        Wrap(
          spacing: HiCoachShape.space12,
          runSpacing: HiCoachShape.space8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            HcStatusChip.forLesson(card),
            if (card.series != null)
              HcSeriesMark(weekday: card.series!.weekday),
          ],
        ),
      ],
    );
  }
}

/// The new time the coach asked for (or the student asked for), as a dashed
/// card with the backend's lines under it: the booked time struck through,
/// then the time that would replace it. Amber when the student asked, because
/// the coach has to answer; Emerald 50 when the coach asked and it waits for
/// the student (docs/requirements.md, "A reschedule request the coach has to
/// answer").
class _Proposal extends StatelessWidget {
  const _Proposal({
    required this.reschedule,
    required this.student,
    required this.booked,
  });

  final RescheduleInfo reschedule;
  final String student;

  /// The time the lesson is booked for now, "Sun 13 Dec, 10:00 am to
  /// 11:00 am".
  final String booked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lines = reschedule.lines;
    final byCoach = reschedule.requestedBy == RescheduleBy.coach;
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    final times = reschedule.times;
    final waitingFor = byCoach ? student : 'your answer';
    final shown = times == null
        ? [_range(reschedule.newStartsAt, reschedule.newEndsAt)]
        : [for (final t in times) _range(t.startsAt, t.endsAt)];
    return Semantics(
      container: true,
      label: times == null
          ? 'New time ${shown.first}, waiting for $waitingFor'
          : 'Times offered: ${shown.join('; ')}, waiting for $waitingFor',
      child: DecoratedBox(
        key: const ValueKey('reschedule-proposal'),
        decoration: BoxDecoration(
          color: byCoach ? c.emerald50 : c.amberSoft,
          borderRadius: radius,
        ),
        child: CustomPaint(
          foregroundPainter: HcDashedBorderPainter(
            color: byCoach ? c.emerald700 : c.amber,
            radius: radius,
          ),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(HiCoachShape.space16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                HcSectionLabel(switch ((byCoach, times == null)) {
                  (true, true) => 'New time you asked for',
                  (false, true) => 'New time $student asked for',
                  (true, false) => 'Times you offered',
                  (false, false) => 'Times $student offered',
                }),
                // The booked time, struck through, in line with the new
                // times' words (past their 20px icon and its gap).
                Padding(
                  padding: const EdgeInsets.only(
                    left: 20 + HiCoachShape.space8,
                  ),
                  child: Text(
                    booked,
                    key: const ValueKey('reschedule-booked'),
                    semanticsLabel: 'Instead of $booked',
                    style: HiCoachText.label.copyWith(
                      color: c.grey,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: c.grey,
                    ),
                  ),
                ),
                for (final line in shown)
                  Row(
                    spacing: HiCoachShape.space8,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Symbols.edit_calendar_rounded,
                          size: 20,
                          color: byCoach ? c.emerald700 : c.amberDeep,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          line,
                          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                        ),
                      ),
                    ],
                  ),
                for (var i = 0; i < lines.length; i++)
                  Text(
                    lines[i],
                    style:
                        (i == lines.length - 1 && lines.length > 2
                                ? HiCoachText.label.copyWith(color: c.grey)
                                : HiCoachText.label.copyWith(color: c.ink))
                            .copyWith(
                              fontWeight: i == 0 ? FontWeight.w600 : null,
                            ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The booking request for this lesson, as Requests has it, or none.
List<CoachRequest> _bookingRequests(
  AsyncValue<List<CoachRequest>> requests,
  String lessonId,
) => [
  for (final r in requests.value ?? const <CoachRequest>[])
    if (r.kind == CoachRequestKind.booking && r.lesson.id == lessonId) r,
];

/// Accept or Decline for a booking still waiting, as on the Requests tab. A
/// request that isn't on that list (a weekly one, or just answered) shows
/// nothing.
class _AnswerBooking extends ConsumerWidget {
  const _AnswerBooking({required this.lessonId});

  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(requestsProvider);
    final found = _bookingRequests(requests, lessonId);
    if (found.isNotEmpty) {
      return RequestCardList(requests: found, onLesson: true);
    }
    if (!requests.hasError || _isSignOut(requests.error)) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        Text(
          "Couldn't load the buttons to answer this request.",
          style: HiCoachText.label.copyWith(color: context.colors.ink),
        ),
        OutlinedButton(
          onPressed: () => ref.invalidate(requestsProvider),
          child: const Text('Try again'),
        ),
      ],
    );
  }
}

/// Accept or Decline for a reschedule request the student sent, on the lesson
/// itself (POST /api/v1/coach/reschedule_requests/:id/accept or decline, as
/// the Requests tab answers). A request offering several times waits for the
/// coach to pick one. The lesson, Schedule, Home and Requests then reload.
class _AnswerReschedule extends ConsumerStatefulWidget {
  const _AnswerReschedule({
    required this.lessonId,
    required this.reschedule,
    required this.student,
  });

  final String lessonId;
  final RescheduleInfo reschedule;

  /// Who asked, by first name: the person told of the answer.
  final String student;

  @override
  ConsumerState<_AnswerReschedule> createState() => _AnswerRescheduleState();
}

class _AnswerRescheduleState extends ConsumerState<_AnswerReschedule> {
  /// An answer is on its way: both buttons are off until it lands.
  bool _sending = false;

  /// The time picked, when the request offers several.
  DateTime? _picked;

  Future<void> _answer({required bool accept}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    // Kept apart from this page's `ref`: the coach may leave while the answer
    // is on its way.
    final container = ProviderScope.containerOf(context);
    final r = widget.reschedule;
    String message;
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/reschedule_requests/${r.id}/'
            '${accept ? 'accept' : 'decline'}',
            body: accept && _picked != null
                ? {'starts_at': sgWire(_picked!)}
                : null,
          );
      final answer = RequestAnswer.fromJson(json);
      container
          .read(requestsWaitingProvider.notifier)
          .set(answer.requestsWaiting);
      final others = answer.declinedNames;
      message = accept
          ? [
              'Lesson moved.',
              if (others.isNotEmpty)
                '${joinNames(others)} ${others.length == 1 ? 'was' : 'were'} '
                    'told the time is taken.',
            ].join(' ')
          : 'Declined. ${widget.student} is told the lesson stays as booked.';
    } on ApiError catch (e) {
      if (e.status == 401) return;
      message = e.message;
    } on FormatException {
      message = 'The server sent something the app does not understand.';
    }
    // Answered or refused, the lesson as it now stands comes from the API.
    container
      ..invalidate(lessonDetailsProvider(widget.lessonId))
      ..invalidate(requestsProvider)
      ..invalidate(scheduleProvider)
      ..invalidate(homeControllerProvider);
    if (mounted) setState(() => _sending = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final times = widget.reschedule.times;
    final waitsForPick = times != null && _picked == null;
    final large = HcLayout.largeTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        if (times != null) ...[
          Text(
            'Pick the time that suits you.',
            style: HiCoachText.label.copyWith(color: c.ink),
          ),
          HcRadioList(
            label: 'Times ${widget.student} offered',
            children: [
              for (final t in times)
                HcRadioRow(
                  label: t.label,
                  selected: _picked == t.startsAt,
                  onTap: _sending
                      ? null
                      : () => setState(() => _picked = t.startsAt),
                ),
            ],
          ),
        ],
        // With large text the two go one under another, the answer that
        // moves the lesson on top: side by side, "Decline" split.
        Flex(
          direction: large ? Axis.vertical : Axis.horizontal,
          verticalDirection: large
              ? VerticalDirection.up
              : VerticalDirection.down,
          crossAxisAlignment: large
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          spacing: HiCoachShape.space8,
          children: [
            Expanded(
              flex: large ? 0 : 10,
              child: OutlinedButton(
                onPressed: _sending ? null : () => _answer(accept: false),
                child: const Text('Decline'),
              ),
            ),
            Expanded(
              flex: large ? 0 : 16,
              child: FilledButton(
                onPressed: _sending || waitsForPick
                    ? null
                    : () => _answer(accept: true),
                child: Text(_sending ? 'Sending…' : 'Accept new time'),
              ),
            ),
          ],
        ),
        Text(
          'If you decline, ${widget.student} is told and the lesson stays as '
          'booked.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
      ],
    );
  }
}

/// When, Student, Place, what happened, and Price and payment.
class _Facts extends StatelessWidget {
  const _Facts({
    required this.details,
    required this.now,
    required this.student,
    required this.waiting,
    required this.onChangeWaiver,
    required this.onOpenMap,
    required this.onAskAboutRain,
    this.onAddToCalendar,
  });

  final LessonDetails details;
  final DateTime now;
  final String student;
  final bool waiting;

  /// Opens the amount picker; null when the API offers no waive action.
  final VoidCallback? onChangeWaiver;

  /// Opens Google Maps at the place; null for a place that was only typed.
  final VoidCallback? onOpenMap;

  /// Opens the lesson's calendar file; null when the API offers none.
  final VoidCallback? onAddToCalendar;

  /// Opens the chat with the student with the question about the court as a
  /// draft; the row shows only when it has rained near the place.
  final VoidCallback onAskAboutRain;

  /// The line under it. When the coach cancelled, the API's line says whose
  /// cancellation it counts as, since that decides the charge.
  String? _cancelledSub(CancellationInfo c) {
    if (c.reasonLine case final line?) return line;
    final why = [?c.detailLabel, ?c.note].join('. ');
    if (why.isNotEmpty) return 'Your reason: $why';
    if (c.noShow) return 'You get no penalty point';
    if (c.insideWindow && c.cancelledBy == 'student') {
      return 'Inside your ${c.windowHours}-hour cancellation window';
    }
    return null;
  }

  /// "James cancelled at 8:30 am today".
  String _cancelledLine(CancellationInfo c) {
    if (c.noShow) {
      return _sentence("$student reported that you didn't show up");
    }
    final at = SgFormat.toSingapore(c.cancelledAt);
    final today = SgFormat.toSingapore(now);
    final day = DateTime.utc(at.year, at.month, at.day);
    final days = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(day).inDays;
    final when = switch (days) {
      0 => 'today',
      1 => 'yesterday',
      _ => 'on ${SgFormat.day(at)}',
    };
    final who = switch (c.cancelledBy) {
      'student' => _sentence('${c.cancelledByName ?? student} cancelled'),
      'coach' => 'You cancelled',
      _ => 'Cancelled',
    };
    return '$who at ${SgFormat.time(at)} $when';
  }

  @override
  Widget build(BuildContext context) {
    final card = details.card;
    final cancellation = details.cancellation;
    final weather = details.weather;
    final moved = details.originalStartsAt != null
        ? 'Moved from ${_dayAndTime(details.originalStartsAt!)}'
        : null;
    final whenLines = [?details.makeUpLine, ?moved];
    final booker = switch (details.courtBooker) {
      CourtBooker.student => _sentence('$student books the court'),
      CourtBooker.coach => 'You book the court',
      null => null,
    };
    final place = card.locationName;
    final rain = card.rain;
    final rainCheck = rain?.check;
    // "Court 3 · You book the court".
    final placeLines = [?details.place.detail, ?booker];
    final payment = details.paymentLine;
    final refund = details.refund;
    final waived =
        cancellation?.waivedLine ?? weather?.waivedLine ?? refund?.waivedLine;
    return HcList(
      children: [
        HcListRow(
          icon: Symbols.calendar_today_rounded,
          caption: waiting ? 'Booked time' : 'When',
          title: _range(card.startsAt, card.endsAt),
          sub: whenLines.isEmpty ? null : whenLines.join('\n'),
        ),
        HcListRow(
          lead: HcAvatar(name: card.learnerName, photoUrl: null),
          caption: 'Student',
          title: card.whoLabel,
          sub: card.learnerAge,
        ),
        if (place != null)
          HcListRow(
            icon: Symbols.location_on_rounded,
            caption: 'Place',
            title: place,
            sub: placeLines.isEmpty ? null : placeLines.join(' · '),
          ),
        if (place != null && onOpenMap != null)
          HcListRow(
            icon: Symbols.map_rounded,
            title: 'Open in Google Maps',
            onTap: onOpenMap,
          ),
        if (onAddToCalendar != null)
          HcListRow(
            key: const ValueKey('add-to-calendar'),
            icon: Symbols.calendar_add_on_rounded,
            title: 'Add to calendar',
            sub: 'Saves this lesson to your phone or computer\'s calendar',
            onTap: onAddToCalendar,
          ),
        if (rain?.line case final line?)
          HcListRow(
            icon: Symbols.rainy_rounded,
            caption: 'Forecast',
            title: line,
          ),
        if (rainCheck != null)
          HcListRow(
            icon: Symbols.umbrella_rounded,
            caption: 'Rain check',
            title: rainCheck.line,
          ),
        if (rainCheck?.ask case final ask?)
          HcListRow(
            icon: Symbols.chat_bubble_rounded,
            title: ask.label,
            onTap: onAskAboutRain,
          ),
        if (cancellation != null)
          HcListRow(
            icon: Symbols.cancel_rounded,
            caption: 'Cancelled',
            title: _cancelledLine(cancellation),
            sub: _cancelledSub(cancellation),
          ),
        if (weather != null)
          HcListRow(
            icon: Symbols.cloud_rounded,
            caption: 'Weather',
            title: weather.line,
          ),
        if (details.studentNoShow case final noShow?)
          HcListRow(
            key: const ValueKey('student-no-show'),
            icon: Symbols.person_off_rounded,
            caption: 'No-show',
            title: noShow.line,
            sub: noShow.note,
          ),
        if (payment != null)
          HcListRow(
            icon: Symbols.account_balance_wallet_rounded,
            caption: 'Price and payment',
            title: payment,
            sub: details.payment?.sub,
          ),
        if (card.cardMissing)
          HcListRow(
            key: const ValueKey('card-missing'),
            icon: Symbols.credit_card_off_rounded,
            caption: 'Card missing',
            title:
                details.cardMissingLine ??
                'Remind ${card.payerName ?? card.learnerName} to add a card. '
                    'Without one the lesson is cancelled.',
            sub: 'Their card didn\'t move over from the old HiCoach app.',
          ),
        if (details.surcharge case final surcharge?)
          HcListRow(
            icon: Symbols.directions_car_rounded,
            caption: 'Distance charge',
            title: surcharge.line,
            sub: surcharge.note,
          ),
        if (waived != null)
          HcListRow(
            icon: Symbols.undo_rounded,
            caption: 'Credit given back',
            title: waived,
            // No label for it comes from the API: "Change" while it is allowed.
            trailing:
                onChangeWaiver != null &&
                    (cancellation?.waiver ?? weather?.waiver ?? refund?.waiver)
                            ?.currentMinutes !=
                        null
                ? TextButton(
                    onPressed: onChangeWaiver,
                    child: const Text('Change'),
                  )
                : null,
          ),
      ],
    );
  }
}

class _WhatChanged extends StatelessWidget {
  const _WhatChanged({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        const HcSectionLabel('What changed'),
        HcList(
          children: [
            for (final line in lines)
              HcListRow(icon: Symbols.repeat_rounded, title: line),
          ],
        ),
      ],
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({
    required this.notes,
    required this.student,
    required this.onRequest,
  });

  final LessonNotes notes;
  final String student;

  /// The request above, which is waiting for an answer, already has the
  /// student's note on it.
  final bool onRequest;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (notes.private != null)
        _NoteRow(
          icon: Symbols.lock_rounded,
          who: notes.privateFrom == null
              ? 'Your private note'
              : 'Your previous note',
          who2: notes.privateFrom == null
              ? 'Only you see this'
              : '${notes.privateFrom} · Only you see this',
          text: notes.private!,
        ),
      if (notes.forStudent != null)
        _NoteRow(
          icon: Symbols.chat_bubble_rounded,
          who: notes.forStudentFrom == null
              ? 'Note for $student'
              : 'Previous note for $student',
          who2: notes.forStudentFrom == null
              ? _sentence('$student sees this')
              : '${notes.forStudentFrom} · $student sees this',
          text: notes.forStudent!,
        ),
      if (notes.fromStudent != null && !onRequest)
        _NoteRow(
          icon: Symbols.chat_bubble_rounded,
          who: _sentence("$student's note"),
          who2: 'From $student',
          text: notes.fromStudent!,
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: HiCoachShape.space8,
      children: [
        const HcSectionLabel('Notes'),
        HcList(children: rows),
      ],
    );
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.icon,
    required this.who,
    required this.who2,
    required this.text,
  });

  final IconData icon;
  final String who;
  final String who2;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.emerald50,
                borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
              ),
              child: ExcludeSemantics(
                child: Icon(icon, size: 22, color: c.emerald700),
              ),
            ),
            const SizedBox(width: HiCoachShape.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      Text(
                        who,
                        style: HiCoachText.caption.copyWith(
                          color: c.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        who2,
                        style: HiCoachText.caption.copyWith(color: c.grey),
                      ),
                    ],
                  ),
                  Text(text, style: HiCoachText.label.copyWith(color: c.ink)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A lesson link waiting for the student (design/canvas/project/Link-waiting):
/// who it waits for, what that means, and "Share the link again".
class _LinkWaiting extends StatelessWidget {
  const _LinkWaiting({required this.link, required this.onShare});

  final LessonLinkInfo link;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.emerald50,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          Row(
            spacing: HiCoachShape.space8,
            children: [
              Icon(
                Symbols.schedule_send_rounded,
                size: 20,
                color: c.emerald800,
              ),
              Expanded(
                child: Text(
                  link.waitingLine,
                  style: HiCoachText.bodyStrong.copyWith(color: c.emerald800),
                ),
              ),
            ],
          ),
          Text(
            link.lines.join(' '),
            style: HiCoachText.label.copyWith(color: c.emerald800),
          ),
          const SizedBox(height: HiCoachShape.space4),
          OutlinedButton.icon(
            onPressed: onShare,
            icon: const Icon(Symbols.ios_share_rounded, size: 18),
            label: const Text('Share the link again'),
          ),
        ],
      ),
    );
  }
}
