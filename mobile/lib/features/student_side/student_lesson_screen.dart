import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/lesson_action_bar.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/phone_back.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/singapore_time_line.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/disagreement.dart' show DisagreementBox, disagreementIcon;
import '../places/open_in_maps.dart';
import 'booking_steps.dart';
import 'calendar_offer_card.dart';
import 'card_models.dart' show ApproveLink;
import 'student_cancel_sheet.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// Where a refusal is said: beside the buttons that were pressed.
enum _At { coachRequest, ownRequest, takeBack, takeBackNoShow }

/// One lesson, for whoever pays for it or is a parent of the child it is for
/// (design/student, Lesson and Lesson-request). It offers the changes the API
/// says are open now, in the API's words: the coach's request to move it,
/// the family's own request, Move, Report weather, "My coach didn't show up",
/// Report (a disagreement, with what each side wrote), Cancel, taking a
/// booking back and taking a no-show report back, beside Message, which opens
/// the chat with the coach, and "Daniel's page", their booking page. A weekly request's page is shown the same way.
class StudentLessonScreen extends ConsumerStatefulWidget {
  const StudentLessonScreen({super.key, required this.id})
    : weeklyRequest = false;

  /// A weekly request's page (piece A6): it has no lesson until the coach
  /// accepts, so it offers only "Take back request" while the coach hasn't
  /// answered.
  const StudentLessonScreen.weeklyRequest({super.key, required this.id})
    : weeklyRequest = true;

  final String id;
  final bool weeklyRequest;

  @override
  ConsumerState<StudentLessonScreen> createState() =>
      _StudentLessonScreenState();
}

class _StudentLessonScreenState extends ConsumerState<StudentLessonScreen>
    with TakesAfterBooking {
  @override
  String get landsAt => widget.weeklyRequest
      ? Routes.studentWeeklyRequest(widget.id)
      : Routes.studentLesson(widget.id);

  /// A change is on its way: every button that writes is off until it lands,
  /// so a double tap sends once. The button that was pressed ([_send]'s
  /// `button`), which shows it.
  String? _sending;

  ({String message, _At at})? _refusal;

  AsyncNotifierProvider<StudentLessonController, StudentLesson> get _provider =>
      widget.weeklyRequest
      ? studentWeeklyRequestProvider(widget.id)
      : studentLessonProvider(widget.id);

  /// [button] is the one pressed, where [path] alone doesn't say (a request's
  /// times).
  Future<void> _send(
    String path,
    _At at, {
    Map<String, dynamic>? body,
    String? button,
  }) async {
    if (_sending != null) return;
    setState(() {
      _sending = button ?? path;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await changeLesson(
        this,
        _provider,
        landsAt,
        (lesson) => lesson.change(path, body: body),
      );
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        leaveGoneLesson(context, e.message);
        return;
      }
      // The lesson may have changed meanwhile: answered on another phone, or by
      // this very tap, whose answer was lost. Then its buttons are gone and
      // the page says how it stands.
      final now = await ref.read(_provider.notifier).readAgain();
      if (answerLost(e) && now != null && !_offered(now).contains(at)) return;
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _refusal = (message: refusalMessage(e), at: at));
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  /// Where the lesson has buttons a refusal can be said beside.
  static Set<_At> _offered(StudentLesson? lesson) => {
    if (lesson?.coachRequest != null) _At.coachRequest,
    if (lesson?.ownRequest != null) _At.ownRequest,
    if (lesson?.buttons.takeBack != null) _At.takeBack,
    if (lesson?.takeBackNoShow != null) _At.takeBackNoShow,
  };

  Future<void> _cancel() =>
      _change(() => showStudentCancelSheet(context, widget.id));

  Future<void> _move() =>
      _change(() => context.push(Routes.studentMove(widget.id)));

  /// Opens the cancel sheet or the move screen. Left with the lesson as it was,
  /// it is read once more: the change may have been made and its answer, and
  /// the read after it, lost. One still on its way shows its own answer.
  Future<void> _change(Future<void> Function() open) async {
    setState(() => _refusal = null);
    final before = ref.read(_provider).value;
    await open();
    if (!mounted) return;
    // Closed by hand with the change on its way: its answer comes first.
    await ref.read(_provider.notifier).changing;
    if (mounted && identical(ref.read(_provider).value, before)) {
      ref.invalidate(_provider);
    }
  }

  void _reportWeather() {
    setState(() => _refusal = null);
    context.push(Routes.studentWeather(widget.id));
  }

  void _reportNoShow() {
    setState(() => _refusal = null);
    context.push(Routes.studentNoShow(widget.id));
  }

  /// "Approve the payment": the approval screen; the lesson is read again on
  /// the way back.
  Future<void> _approve(ApproveLink approve) async {
    final route = approve.route;
    if (route == null) return;
    setState(() => _refusal = null);
    await context.push(route);
    if (mounted) ref.invalidate(_provider);
  }

  /// Report, "Send your side" and "Add photos or PDFs" open the same screen.
  void _disagree() {
    setState(() => _refusal = null);
    context.push(Routes.studentDisagreement(widget.id));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(_provider);
    final lesson = state.value;
    final refusal = _refusal;
    Widget? refusalAt(_At at) => refusal != null && refusal.at == at
        ? StudentRefusal(refusal.message)
        : null;
    // Said at the top when the buttons it belongs to are gone.
    final shownAt = _offered(lesson);
    final buttons = lesson?.buttons;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(_provider.future);
      },
      band: _Band(lesson),
      children: lesson == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: widget.weeklyRequest
                    ? "Couldn't load this request."
                    : "Couldn't load this lesson.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              // Not once the coach has answered, on a page left open: it says
              // that the coach still has to.
              if (bookingSent case final sent?
                  when lesson.chip == StatusChipKind.waitingForConfirmation)
                BookingSentCard(sent),
              if (calendarOffer case final words?)
                CalendarOfferCard(words, onPressed: openCalendar),
              if (lesson.notice case final notice?) StudentNotice(notice),
              if (refusal != null && !shownAt.contains(refusal.at))
                StudentRefusal(refusal.message),
              ?singaporeTimeLine(ref),
              // The button opens the app's approval screen, under the last
              // alert, as hicoach.app has one under each. It is the Emerald
              // button only while the screen has no other: the calendar
              // card's, Accept on the coach's request, or Report.
              for (final (i, alert) in lesson.alerts.indexed)
                _Alert(
                  alert,
                  button: i == lesson.alerts.length - 1 ? lesson.approve : null,
                  primary:
                      calendarOffer == null &&
                      !(lesson.coachRequest?.choices.any((c) => c.free) ??
                          false) &&
                      !(lesson.disagreement != null &&
                          lesson.reportDisagreement != null),
                  onTap: _approve,
                ),
              for (final line in lesson.lines)
                Text(
                  SgFormat.wholeTimes(line),
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              if (lesson.otherTimes case (:final label, :final address)?)
                FilledButton(
                  onPressed: () => context.push(address),
                  child: Text(label),
                ),
              // Under the line that says the report waits for the coach.
              if (lesson.takeBackNoShow case final label?)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space8,
                  children: [
                    OutlinedButton(
                      onPressed: _sending != null
                          ? null
                          : () =>
                                _send('no_show/take_back', _At.takeBackNoShow),
                      child: _words(
                        label,
                        sending: _sending == 'no_show/take_back',
                      ),
                    ),
                    ?refusalAt(_At.takeBackNoShow),
                  ],
                ),
              // As on the coach's lesson: the family's own button sits
              // under what was written.
              if (lesson.disagreement case final disagreement?)
                Column(
                  key: const ValueKey('disagreement'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space8,
                  children: [
                    DisagreementBox(
                      filesPath: '${disagreementPath(widget.id)}/files',
                      disagreement: disagreement,
                      asked: lesson.reportDisagreement != null,
                    ),
                    if (lesson.reportDisagreement case final label?)
                      FilledButton(onPressed: _disagree, child: Text(label))
                    else if (lesson.addDisagreementFiles case final label?)
                      OutlinedButton(onPressed: _disagree, child: Text(label)),
                  ],
                ),
              if (lesson.coachRequest case final request?)
                _CoachRequestBox(
                  request,
                  sending: _sending,
                  refusal: refusalAt(_At.coachRequest),
                  onAccept: (startsAt, shown) => _send(
                    'requests/${request.id}/accept',
                    _At.coachRequest,
                    body: {'starts_at': startsAt, 'shown': ?shown},
                    button: startsAt,
                  ),
                  onDecline: () => _send(
                    'requests/${request.id}/decline',
                    _At.coachRequest,
                    button: _decline,
                  ),
                ),
              if (lesson.ownRequest case final own?)
                _OwnRequestBox(
                  own,
                  sending: _sending == 'requests/${own.id}/take_back',
                  refusal: refusalAt(_At.ownRequest),
                  onTakeBack: _sending != null
                      ? null
                      : () => _send(
                          'requests/${own.id}/take_back',
                          _At.ownRequest,
                        ),
                ),
              if (buttons != null)
                HcLessonActionBar(
                  actions: [
                    if (buttons.message case final label?)
                      HcLessonAction(
                        icon: Symbols.chat_bubble_rounded,
                        label: label,
                        onTap: () =>
                            context.push(Routes.studentChat(lesson.coachSlug)),
                      ),
                    if (buttons.coachPage case final label?)
                      HcLessonAction(
                        icon: Symbols.person_rounded,
                        label: label,
                        onTap: () =>
                            context.push(Routes.studentBook(lesson.coachSlug)),
                      ),
                    if (buttons.move case final label?)
                      HcLessonAction(
                        icon: Symbols.edit_calendar_rounded,
                        label: label,
                        onTap: _move,
                      ),
                    // The coach app's weather button has the same cloud.
                    if (lesson.reportWeather case final label?)
                      HcLessonAction(
                        icon: Symbols.cloud_rounded,
                        label: label,
                        onTap: _reportWeather,
                      ),
                    // The coach app's no-show report has the same figure.
                    if (lesson.reportNoShow case final label?)
                      HcLessonAction(
                        icon: Symbols.person_off_rounded,
                        label: label,
                        onTap: _reportNoShow,
                      ),
                    // The coach app's Report has the same flag. Once
                    // something is written, the button sits under it.
                    if (lesson.reportDisagreement case final label?
                        when lesson.disagreement == null)
                      HcLessonAction(
                        icon: disagreementIcon,
                        label: label,
                        onTap: _disagree,
                      ),
                    // The star is what the rate screen asks for.
                    if (lesson.review case final review?)
                      HcLessonAction(
                        icon: Symbols.star_rounded,
                        label: review.label,
                        onTap: () =>
                            context.push(Routes.studentReview(review.slug)),
                      ),
                    if (buttons.cancel case final label?)
                      HcLessonAction(
                        icon: Symbols.cancel_rounded,
                        label: label,
                        danger: true,
                        onTap: _cancel,
                      ),
                  ],
                ),
              if (buttons?.takeBack case final label?)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space8,
                  children: [
                    OutlinedButton(
                      onPressed: _sending != null
                          ? null
                          : () => _send(
                              'take_back',
                              _At.takeBack,
                              body: {'shown': ?lesson.takeBackShown},
                            ),
                      child: _words(label, sending: _sending == 'take_back'),
                    ),
                    ?refusalAt(_At.takeBack),
                  ],
                ),
              if (buttons?.noMovesLine case final line?)
                Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
              HcList(
                children: [for (final row in lesson.rows) StudentFact(row)],
              ),
              if (lesson.notes.isNotEmpty)
                HcList(
                  children: [
                    for (final note in lesson.notes)
                      StudentNote(label: note.label, text: note.text),
                  ],
                ),
            ],
    );
  }
}

/// The Decline button's name in what is being sent.
const _decline = 'decline';

/// A button's words, with the spinner while it is the one that was pressed.
Widget _words(String label, {required bool sending}) => sending
    ? StudentSending(label: label)
    : HcWholeWords(label, textAlign: TextAlign.center);

/// What the API said about the change just made (also the rate screen's).
class StudentNotice extends StatelessWidget {
  const StudentNotice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.emerald50,
          border: Border.all(color: c.emerald600),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space8,
          children: [
            ExcludeSemantics(
              child: Icon(
                Symbols.check_circle_rounded,
                size: 20,
                color: c.emerald800,
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: HiCoachText.label.copyWith(color: c.emerald800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The coach asks to move the lesson (design/student, Lesson-request): what
/// is asked, a button for each time still free, the ones gone as words, and
/// Decline. One time sits beside Decline, as drawn.
class _CoachRequestBox extends StatelessWidget {
  const _CoachRequestBox(
    this.request, {
    required this.sending,
    required this.refusal,
    required this.onAccept,
    required this.onDecline,
  });

  final CoachRequest request;

  /// What is on its way: a time's `starts_at`, or [_decline]; or another of the
  /// page's buttons. Null when nothing is.
  final String? sending;
  final Widget? refusal;
  final void Function(String startsAt, String? shown) onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final free = [
      for (final choice in request.choices)
        if (choice.free)
          FilledButton(
            onPressed: sending != null
                ? null
                : () => onAccept(choice.startsAt, choice.shown),
            child: _words(choice.label, sending: sending == choice.startsAt),
          ),
    ];
    final decline = OutlinedButton(
      onPressed: sending != null ? null : onDecline,
      style: OutlinedButton.styleFrom(backgroundColor: c.paper),
      child: _words(request.declineLabel, sending: sending == _decline),
    );
    final paired = free.length == 1 && request.choices.length == 1;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.amberSoft,
          border: Border.all(color: c.amber),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            Semantics(
              header: true,
              child: Text(
                request.title,
                style: HiCoachText.title2.copyWith(color: c.amberDeep),
              ),
            ),
            for (final line in request.lines)
              Text(line, style: HiCoachText.label.copyWith(color: c.amberDeep)),
            for (final choice in request.choices)
              if (!choice.free)
                Text(
                  choice.label,
                  style: HiCoachText.labelStrong.copyWith(color: c.amberDeep),
                ),
            if (paired)
              Row(
                spacing: HiCoachShape.space8,
                children: [
                  Expanded(child: free.single),
                  Expanded(child: decline),
                ],
              )
            else ...[
              ...free,
              decline,
            ],
            ?refusal,
          ],
        ),
      ),
    );
  }
}

/// The family asked to move the lesson and the coach hasn't answered.
class _OwnRequestBox extends StatelessWidget {
  const _OwnRequestBox(
    this.request, {
    required this.sending,
    required this.refusal,
    required this.onTakeBack,
  });

  final OwnRequest request;
  final bool sending;
  final Widget? refusal;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            Semantics(
              header: true,
              child: Text(
                request.title,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
            for (final line in request.lines)
              Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
            OutlinedButton(
              onPressed: onTakeBack,
              child: _words(request.takeBackLabel, sending: sending),
            ),
            ?refusal,
          ],
        ),
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band(this.lesson);

  final StudentLesson? lesson;

  @override
  Widget build(BuildContext context) {
    final lesson = this.lesson;
    return StudentPageBand(
      status: lesson == null
          ? null
          : HcStatusChip(kind: lesson.chip, label: lesson.status),
      when: lesson?.when,
      about: lesson == null ? null : '${lesson.title}\n${lesson.who}',
    );
  }
}

/// The top of a page opened from Home or Lessons: Back, an optional [status]
/// at the right, then [when] as the heading and [about] under it. Before the
/// page has loaded only Back shows.
class StudentPageBand extends StatelessWidget {
  const StudentPageBand({
    super.key,
    this.status,
    this.when,
    this.about,
    this.back = Routes.studentLessons,
    this.told = false,
  });

  final Widget? status;
  final String? when;

  /// A screen reader says [when] by itself as it changes, where it is the
  /// answer to a button lower down: "Your package is bought".
  final bool told;
  final String? about;

  /// Where Back goes when there is nothing to pop to.
  final String back;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcInkBand(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // The arrow's own space lines it up with the edge.
              Transform.translate(
                offset: const Offset(-HiCoachShape.space12, 0),
                child: HcPhoneBack(
                  onBack: () =>
                      context.canPop() ? context.pop() : context.go(back),
                  builder: (back) => IconButton(
                    tooltip: 'Back',
                    onPressed: back,
                    icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
                  ),
                ),
              ),
              if (status case final status?)
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: status),
                ),
            ],
          ),
          if (when case final heading?) ...[
            const SizedBox(height: HiCoachShape.space8),
            Semantics(
              liveRegion: told,
              child: HcPageName(
                child: HcWholeWords(
                  SgFormat.wholeTimes(heading),
                  style: HiCoachText.title1.copyWith(color: c.paper),
                ),
              ),
            ),
          ],
          if (about case final about?) ...[
            const SizedBox(height: HiCoachShape.space4),
            Text(
              SgFormat.wholeTimes(about),
              style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
            ),
          ],
        ],
      ),
    );
  }
}

/// A payment that needs the person now: amber, as anything that needs the
/// person's answer, with the API's [button] when it has one.
class _Alert extends StatelessWidget {
  const _Alert(
    this.text, {
    this.button,
    required this.primary,
    required this.onTap,
  });

  final String text;
  final ApproveLink? button;

  /// Emerald, or on Paper while another button on the screen is.
  final bool primary;
  final void Function(ApproveLink) onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final button = this.button;
    final label = HcWholeWords(
      button?.label ?? '',
      textAlign: TextAlign.center,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: c.amberSoft,
          border: Border.all(color: c.amber),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space12,
          children: [
            Text(
              SgFormat.wholeTimes(text),
              style: HiCoachText.label.copyWith(color: c.amberDeep),
            ),
            if (button != null)
              primary
                  ? FilledButton(onPressed: () => onTap(button), child: label)
                  : OutlinedButton(
                      onPressed: () => onTap(button),
                      style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                      child: label,
                    ),
          ],
        ),
      ),
    );
  }
}

/// A name at the left and what it is at the right, or under it with large
/// text; a place opens its map.
class StudentFact extends ConsumerWidget {
  const StudentFact(this.fact, {super.key});

  final LessonFact fact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final url = fact.mapsUrl;
    final VoidCallback? open = url == null ? null : () => openInMaps(ref, url);
    final large = HcLayout.largeTextOf(context);
    final label = Text(
      fact.label,
      style: HiCoachText.label.copyWith(color: c.grey),
    );
    final words = HiCoachText.label.copyWith(
      color: url == null ? c.ink : c.emerald700,
    );
    final pin = Padding(
      padding: const EdgeInsets.only(right: HiCoachShape.space4),
      child: Icon(Symbols.location_on_rounded, size: 16, color: c.emerald700),
    );
    return HcPressable(
      onTap: open,
      tapInBuilder: true,
      builder: (context, pressed) => HcTapSemantics(
        inBuilder: true,
        container: true,
        button: url != null,
        onTap: open,
        hint: url == null ? null : 'Opens Google Maps',
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: HiCoachShape.space16,
            vertical: HiCoachShape.space12,
          ),
          color: pressed ? c.emerald50 : c.paper,
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    label,
                    Row(
                      children: [
                        if (url != null) pin,
                        Expanded(
                          child: Text(
                            SgFormat.wholeTimes(fact.value),
                            style: words,
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: HiCoachShape.space16,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 128),
                      child: label,
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (url != null)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: pin,
                              ),
                            TextSpan(text: SgFormat.wholeTimes(fact.value)),
                          ],
                        ),
                        textAlign: TextAlign.end,
                        style: words,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// "From Daniel", and what Daniel wrote.
class StudentNote extends StatelessWidget {
  StudentNote({super.key, required this.label, required String text})
    : lines = [text];

  /// A note of several sentences, each its own paragraph ("What each
  /// student pays" on a class's page).
  const StudentNote.lines({
    super.key,
    required this.label,
    required this.lines,
  });

  final String label;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: HiCoachShape.space16,
          vertical: HiCoachShape.space12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(label, style: HiCoachText.label.copyWith(color: c.grey)),
            for (final (i, line) in lines.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : HiCoachShape.space8),
                child: Text(
                  line,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
