import 'package:flutter/semantics.dart' show SemanticsService;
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
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/lesson_action_bar.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../../core/widgets/singapore_time_line.dart';
import '../../core/widgets/whole_text.dart';
import '../lesson/disagreement.dart' show DisagreementBox, disagreementIcon;
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../links/link_form_widgets.dart' show LinkDropdown;
import '../links/share_link_sheet.dart' show showShareLinkSheet;
import 'student_lesson_screen.dart'
    show StudentFact, StudentNote, StudentPageBand;
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// A group class the family is in, or one whose link they have (spec, "The
/// app's class page"), in every state the API gives, in hicoach.app's words
/// and order: how it stands, a payment the bank wants approved, each place in
/// line with its button, the class's details, "Bring a friend", joining it or
/// its waiting list (who, in a sheet), Message (the app's chat with the coach)
/// and each place that can be cancelled, which asks first.
class StudentClassScreen extends ConsumerStatefulWidget {
  const StudentClassScreen({super.key, required this.id, this.week});

  /// The class's id, or its link's code.
  final String id;

  /// With a weekly class's code, another week of it (`?week=2026-12-30`).
  final String? week;

  ClassKey get classKey => (id: id, week: week);

  @override
  ConsumerState<StudentClassScreen> createState() => _StudentClassScreenState();
}

class _StudentClassScreenState extends ConsumerState<StudentClassScreen> {
  /// A sheet is open, or leaving the line is on its way, so a second tap does
  /// nothing.
  bool _busy = false;

  /// The row of buttons at the page's end, always on it.
  final _actions = GlobalKey();

  /// Why the last answer was refused, and the hicoach.app page that fixes it
  /// (a card, money owed, the bank's approval) when there is one.
  _Refusal? _refusal;

  AsyncNotifierProvider<GroupClassController, GroupClassPage> get _provider =>
      groupClassProvider(widget.classKey);

  /// The card or the bank's approval in the app, then the class read again;
  /// anything else on hicoach.app.
  Future<void> _open(String url) async {
    setState(() => _refusal = null);
    await openFix(
      GoRouter.of(context),
      ref.read(sharingProvider),
      url,
      messenger: ScaffoldMessenger.of(context),
    );
    if (mounted) ref.invalidate(_provider);
  }

  /// Opens a sheet, and shows the refusal it gives back.
  Future<void> _sheet(WidgetBuilder builder) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final refusal = await showLessonSheet<_Refusal>(context, builder);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refusal = refusal;
    });
  }

  Future<void> _leave(ClassLearner learner) =>
      _sheet((_) => _LeaveSheet(classKey: widget.classKey, learner: learner));

  /// Joined, or in line: the title says so ("Your place is booked"), so it is
  /// scrolled to and read out. The button pressed is far below it.
  Future<void> _join(String title, ClassJoinStep step) async {
    var before = ref.read(_provider).value;
    await _sheet(
      (_) => _JoinSheet(
        classKey: widget.classKey,
        title: title,
        step: step,
        onFix: (url) => _fixThenJoin(url, step),
        onReadAgain: (page) => before = page,
      ),
    );
    if (!mounted || _refusal != null) return;
    final now = ref.read(_provider).value;
    if (now == null || identical(now, before)) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      now.title,
      TextDirection.ltr,
    );
    // Asked of something on the page: only on a phone does a list also answer
    // to PrimaryScrollController, so on a computer nothing scrolled.
    final at = _actions.currentContext;
    if (at == null || !at.mounted) return;
    final scroll = Scrollable.maybeOf(at)?.position;
    if (scroll == null) return;
    if (MediaQuery.disableAnimationsOf(context)) return scroll.jumpTo(0);
    await scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  void _disagree(GroupClassPage page, ClassDisagreeAction action) {
    setState(() => _refusal = null);
    context.push(Routes.studentClassDisagreement(page.id, action.placeId));
  }

  /// The card [step] waits for, in the app, then the same sheet again: the
  /// card alone takes no place, and the page looks as it did before.
  Future<void> _fixThenJoin(String url, ClassJoinStep step) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await openFix(
      GoRouter.of(context),
      ref.read(sharingProvider),
      url,
    );
    if (!mounted) return;
    ref.invalidate(_provider);
    if (!saved) return;
    GroupClassPage? page;
    try {
      page = await ref.read(_provider.future);
    } on Object {
      // The page says it couldn't be read.
    }
    if (!mounted) return;
    final again = page == null
        ? null
        : [
            (page.joinLabel, page.join),
            (page.waitLabel, page.wait),
          ].where((s) => s.$2?.apiPath == step.apiPath).firstOrNull;
    if (again case (final label?, final step?)) return _join(label, step);
    sayNotice(messenger, cardSaved);
  }

  /// hicoach.app takes a place in line back, changes its way of waiting, and
  /// takes a no-show report back, without asking, so the app does too.
  Future<void> _change(
    Future<ClassAnswer> Function(GroupClassController) send,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final page = router.state.uri.path;
    final groupClass = ref.read(_provider.notifier);
    try {
      final answer = await keepUntilDone(
        context,
        _provider,
        () => send(groupClass),
      );
      _answered(answer, messenger, router, page);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      final webUrl = e is ApiError ? e.details['web_url'] as String? : null;
      final code = e is ApiError ? e.code : null;
      setState(
        () =>
            _refusal = (message: refusalMessage(e), webUrl: webUrl, code: code),
      );
      // The class may have changed meanwhile (left on another phone).
      if (e is ApiError && e.status >= 400) ref.invalidate(_provider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(_provider);
    final page = state.value;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(when: page?.when, about: page?.title),
      children: page == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load this class.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              if (_refusal case final refusal?) ...[
                StudentRefusal(refusal.message),
                if (refusal.webUrl case final url?)
                  FilledButton(
                    onPressed: () => _open(url),
                    child: Text(fixButtonFor(url, code: refusal.code)),
                  ),
              ],
              ?singaporeTimeLine(ref),
              for (final line in page.lines)
                Text(
                  SgFormat.wholeTimes(line),
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              for (final report in page.takeBackNoShow)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _change(
                          (c) =>
                              c.answerNoShow(report.apiPath, report.learnerId),
                        ),
                  child: Text(report.label, textAlign: TextAlign.center),
                ),
              // As on a lesson: the family's own button sits under what was
              // written about the place.
              for (final one in page.disagreements)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space8,
                  children: [
                    DisagreementBox(
                      // The API names where each file opens.
                      filesPath: '',
                      disagreement: one.said,
                      asked: one.report != null,
                    ),
                    if (one.report case final report?)
                      FilledButton(
                        onPressed: () => _disagree(page, report),
                        child: Text(report.label, textAlign: TextAlign.center),
                      )
                    else if (one.addFiles case final add?)
                      OutlinedButton(
                        onPressed: () => _disagree(page, add),
                        child: Text(add.label, textAlign: TextAlign.center),
                      ),
                  ],
                ),
              for (final wait in page.waits)
                _WaitBox(
                  wait: wait,
                  onLeave: _busy
                      ? null
                      : () => _change((c) => c.stopWaiting(wait.learnerId)),
                  onOtherWay: switch (wait.otherWay) {
                    final other? when !_busy => () => _change(
                      (c) => c.changeWay(
                        other.apiPath,
                        wait.learnerId,
                        other.way,
                        other.shown,
                      ),
                    ),
                    _ => null,
                  },
                ),
              for (final approval in page.approvals)
                _ApprovalBox(
                  line: approval.line,
                  button: approval.button,
                  onTap: () => _open(approval.webUrl),
                ),
              if (page.description case final description?)
                Text(
                  description,
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
              if (page.rows.isNotEmpty)
                HcList(
                  children: [
                    for (final row in page.rows)
                      // The band's heading says it already.
                      if (row.value != page.when) StudentFact(row),
                  ],
                ),
              if (page.notes.isNotEmpty)
                HcList(
                  children: [
                    for (final note in page.notes)
                      StudentNote.lines(label: note.label, lines: note.lines),
                  ],
                ),
              if (page.invite case final invite?)
                _InviteBox(
                  title: invite.title,
                  line: invite.line,
                  button: invite.button,
                  onTap: () => showShareLinkSheet(context, invite.share),
                ),
              for (final (label, step) in [
                (page.joinLabel, page.join),
                (page.waitLabel, page.wait),
              ])
                if ((label, step) case (final label?, final step?))
                  // One main button: the refusal's or the approval's, while
                  // there is one.
                  if (_refusal?.webUrl == null && page.approvals.isEmpty)
                    FilledButton(
                      onPressed: _busy ? null : () => _join(label, step),
                      child: Text(label, textAlign: TextAlign.center),
                    )
                  else
                    OutlinedButton(
                      onPressed: _busy ? null : () => _join(label, step),
                      child: Text(label, textAlign: TextAlign.center),
                    ),
              if (page.bookingPageLabel case final label?)
                FilledButton(
                  onPressed: () =>
                      context.push(Routes.studentBook(page.coachSlug)),
                  child: Text(label, textAlign: TextAlign.center),
                ),
              HcLessonActionBar(
                key: _actions,
                label: 'About this class',
                actions: [
                  if (page.messageLabel case final label?)
                    HcLessonAction(
                      icon: Symbols.chat_bubble_rounded,
                      label: label,
                      onTap: () =>
                          context.push(Routes.studentChat(page.coachSlug)),
                    ),
                  if (page.coachPageLabel case final label?)
                    HcLessonAction(
                      icon: Symbols.person_rounded,
                      label: label,
                      onTap: () =>
                          context.push(Routes.studentBook(page.coachSlug)),
                    ),
                  if (page.reportWeather case final report?)
                    HcLessonAction(
                      icon: Symbols.cloud_rounded,
                      label: report.label,
                      onTap: () => context.push(
                        Routes.studentClassWeather(page.id, report.learnerId),
                      ),
                    ),
                  for (final report in page.reportNoShow)
                    HcLessonAction(
                      icon: Symbols.person_off_rounded,
                      label: report.label,
                      onTap: () => context.push(
                        Routes.studentClassNoShow(page.id, report.learnerId),
                      ),
                    ),
                  for (final report in page.reportDisagreement)
                    HcLessonAction(
                      icon: disagreementIcon,
                      label: report.label,
                      onTap: () => _disagree(page, report),
                    ),
                  for (final learner in page.learners)
                    HcLessonAction(
                      icon: Symbols.cancel_rounded,
                      label: learner.button,
                      danger: true,
                      onTap: () => _leave(learner),
                    ),
                ],
              ),
            ],
    );
  }
}

typedef _Refusal = ({String message, String? webUrl, String? code});

/// Says the API's notice, if any, and goes back from the class's [page] to
/// where the person came from when the class is no longer theirs to open. With
/// no notice (they joined), the page says it; to someone who left the page, how
/// the class now stands is said over the one they are on.
void _answered(
  ClassAnswer answer,
  ScaffoldMessengerState messenger,
  GoRouter router,
  String page,
) {
  final now = answer.now;
  if (answer.notice case final notice?) {
    sayNotice(messenger, notice);
  } else if (now != null && router.state.uri.path != page) {
    final more = now.approvals.firstOrNull?.line ?? now.lines.firstOrNull;
    sayNotice(messenger, [now.title, ?more].join('\n'));
  }
  if (now == null) goBackFrom(router, page);
}

/// The bank wants to approve a place's payment, which its button opens in
/// the app (piece A5): amber, as anything that needs the person's answer.
class _ApprovalBox extends StatelessWidget {
  const _ApprovalBox({
    required this.line,
    required this.button,
    required this.onTap,
  });

  final String line;
  final String button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
              SgFormat.wholeTimes(line),
              style: HiCoachText.label.copyWith(color: c.amberDeep),
            ),
            FilledButton(
              onPressed: onTap,
              child: HcWholeWords(button, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Bring a friend": the places left, and the button to the sheet a link is
/// sent from.
class _InviteBox extends StatelessWidget {
  const _InviteBox({
    required this.title,
    required this.line,
    required this.button,
    required this.onTap,
  });

  final String title;
  final String line;
  final String button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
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
              title,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
          ),
          HcWholeWords(
            line,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          OutlinedButton(
            onPressed: onTap,
            child: HcWholeWords(button, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

/// One of the family's learners in line: where they stand, the button that
/// changes them to the other way of waiting while the API offers it, and the
/// button that takes them off the list.
class _WaitBox extends StatelessWidget {
  const _WaitBox({
    required this.wait,
    required this.onLeave,
    required this.onOtherWay,
  });

  final ClassWait wait;

  /// Null while a change is on its way.
  final VoidCallback? onLeave;
  final VoidCallback? onOtherWay;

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
            Text(
              SgFormat.wholeTimes(wait.line),
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            if (wait.otherWay case final other?)
              OutlinedButton(
                onPressed: onOtherWay,
                child: Text(other.button, textAlign: TextAlign.center),
              ),
            OutlinedButton(
              onPressed: onLeave,
              child: Text(wait.button, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Cancel Chloe's place in this class?", asked as hicoach.app's pop-up asks:
/// what it costs, then a button for each choice. Cancelled, it says the API's
/// notice and shows the page as it now reads, or goes back once the class is
/// no longer the family's. A refusal the class has moved on from (started
/// meanwhile) closes the sheet and is given back to the page, which reads the
/// class again; one worth trying again (no connection) stays here.
class _LeaveSheet extends ConsumerStatefulWidget {
  const _LeaveSheet({required this.classKey, required this.learner});

  final ClassKey classKey;
  final ClassLearner learner;

  @override
  ConsumerState<_LeaveSheet> createState() => _LeaveSheetState();
}

class _LeaveSheetState extends ConsumerState<_LeaveSheet> {
  /// On its way: the buttons are off until it lands, so a double tap sends
  /// once.
  bool _sending = false;
  String? _refusal;

  Future<void> _send(String scope, String? shownCost) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final provider = groupClassProvider(widget.classKey);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    final page = router.state.uri.path;
    final groupClass = ref.read(provider.notifier);
    try {
      final answer = await keepUntilDone(
        context,
        provider,
        () => groupClass.leave(widget.learner.id, scope, shownCost),
      );
      if (mounted) closeLessonSheet<_Refusal>(context);
      _answered(answer, messenger, router, page);
    } on Object catch (e) {
      if (e is ApiError && e.status == 401) return;
      if (saidOnceClosed(this, messenger, refusalMessage(e))) {
        return container.invalidate(provider);
      }
      if (!mounted) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message, fromSheet: true);
      }
      if (e is ApiError && e.status == 409) {
        ref.invalidate(provider);
        closeLessonSheet<_Refusal>(context, (
          message: e.message,
          webUrl: null,
          code: e.code,
        ));
        return;
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final learner = widget.learner;
    final ready = !_sending;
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
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                learner.question,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (learner.note case final note?)
              Text(
                SgFormat.wholeTimes(note),
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
            // A charge is said in the words; the colour only repeats it.
            if (learner.cost case final cost?)
              Text(
                SgFormat.wholeTimes(cost),
                style: HiCoachText.bodyStrong.copyWith(color: c.danger),
              ),
            // Read before choosing, as the decline sheet's line is.
            Text(
              SgFormat.wholeTimes(learner.line),
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (_refusal case final refusal?) StudentRefusal(refusal),
            for (final choice in learner.choices)
              OutlinedButton(
                onPressed: ready
                    ? () => _send(choice.scope, choice.shownCost)
                    : null,
                style: dangerButtonStyle(c, ready: ready),
                child: Text(choice.label, textAlign: TextAlign.center),
              ),
            TextButton(
              onPressed: ready ? () => Navigator.of(context).pop() : null,
              child: Text(learner.keep),
            ),
          ],
        ),
      ),
    );
  }
}

/// Joining the class or its waiting list, as hicoach.app's form asks: who (the
/// login, each of its children, a new child with a birth year), for the
/// waiting list which of its two ways (neither picked to start with), the
/// lines under it and the API's button. Sent once; joined, it says the API's
/// notice, if any, and the page shows the class as it now reads. A card to
/// add, money owed or the bank's approval closes the sheet and is given back
/// to the page with hicoach.app's page for it; another refusal the class has
/// moved on from (full meanwhile) closes it too, and the page reads the class
/// again. What the person can fix (nobody ticked, a birth year) or try again
/// (no connection) stays here. So does the sheet when the coach changed the
/// class since it was read: it says so and shows the class as it is now, with
/// who was ticked, and one more press joins. While something stops joining for
/// now, the sheet says so with its button to hicoach.app instead.
class _JoinSheet extends ConsumerStatefulWidget {
  const _JoinSheet({
    required this.classKey,
    required this.title,
    required this.step,
    required this.onFix,
    required this.onReadAgain,
  });

  final ClassKey classKey;

  /// The page's button: "Add to the class", "Join the waiting list".
  final String title;
  final ClassJoinStep step;

  /// Opens the page that lifts what stops joining, once the sheet has closed.
  final void Function(String url) onFix;

  /// The class was read again and nobody has joined it.
  final void Function(GroupClassPage page) onReadAgain;

  @override
  ConsumerState<_JoinSheet> createState() => _JoinSheetState();
}

/// Under a name that has a place already.
const _hasPlace = 'Has a place';

class _JoinSheetState extends ConsumerState<_JoinSheet> {
  late ClassJoinStep _step = widget.step;

  /// The class as it is now, when it had changed since the page was read.
  GroupClassPage? _changed;
  late bool _myself = widget.step.who.myselfTicked;

  /// The person has ticked or unticked "Me". Until then adding a child unticks
  /// it, so that a parent there for a child doesn't pay for a second place.
  bool _myselfChosen = false;
  final _children = <String>{};

  /// The way to wait that is picked, sent as `way`; the API says so when
  /// none is.
  String? _way;

  /// New children, by name and birth year; an empty name is left out.
  final _newChildren = <({TextEditingController name, int? year})>[];

  /// On its way: everything is off until it lands, so a double tap sends
  /// once.
  bool _sending = false;
  String? _refusal;

  @override
  void initState() {
    super.initState();
    final who = widget.step.who;
    // Nobody to tick, because everyone listed has a place or there is no
    // one: the child's name is asked for at once.
    if (!who.myselfTicked && who.children.every((c) => c.isIn)) _addChild();
  }

  @override
  void dispose() {
    for (final child in _newChildren) {
      child.name.dispose();
    }
    super.dispose();
  }

  void _addChild() =>
      _newChildren.add((name: TextEditingController(), year: null));

  Map<String, dynamic> get _body {
    final typed = [
      for (final child in _newChildren)
        if (child.name.text.trim() case final name when name.isNotEmpty)
          (name: name, year: child.year),
    ];
    return {
      if (_step.ways != null) 'way': _way,
      'myself': _myself,
      'child_names': [..._children, for (final c in typed) c.name],
      'child_birth_years': [
        for (final _ in _children) null,
        for (final c in typed) c.year,
      ],
      if (_step.oneWeek.isNotEmpty) 'one_week': _step.oneWeek,
      'one_week_class': ?_step.oneWeekClass,
      'shown': ?_step.shown,
      'shown_card': ?_step.shownCard,
    };
  }

  /// Whether the sheet goes on with the class as it is now, saying [message]:
  /// not when it can't be read, or this way of joining isn't there any more.
  Future<bool> _readAgain(ProviderContainer container, String message) async {
    final provider = groupClassProvider(widget.classKey);
    container.invalidate(provider);
    final GroupClassPage page;
    try {
      page = await container.read(provider.future);
    } on Object {
      return false;
    }
    final step = [
      page.join,
      page.wait,
    ].where((s) => s?.apiPath == _step.apiPath).firstOrNull;
    if (!mounted || step == null || step.blocked != null) return false;
    widget.onReadAgain(page);
    setState(() {
      _sending = false;
      _refusal = message;
      _changed = page;
      _step = step;
    });
    return true;
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final provider = groupClassProvider(widget.classKey);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    final page = router.state.uri.path;
    final groupClass = ref.read(provider.notifier);
    try {
      final answer = await keepUntilDone(
        context,
        provider,
        () => groupClass.join(_step.apiPath, _body),
      );
      if (mounted) closeLessonSheet<_Refusal>(context);
      _answered(answer, messenger, router, page);
    } on Object catch (e) {
      if (e is ApiError && e.status == 401) return;
      if (saidOnceClosed(this, messenger, refusalMessage(e))) {
        return container.invalidate(provider);
      }
      if (!mounted) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message, fromSheet: true);
      }
      if (e is ApiError && e.code == shownChanged) {
        if (await _readAgain(container, e.message)) return;
        if (saidOnceClosed(this, messenger, e.message) || !mounted) return;
      }
      final webUrl = e is ApiError ? e.details['web_url'] as String? : null;
      // With a page to fix it, the class is read again on the way back.
      if (e is ApiError && e.status >= 400 && webUrl == null) {
        ref.invalidate(provider);
      }
      if (e is ApiError && e.status == 409) {
        closeLessonSheet<_Refusal>(context, (
          message: e.message,
          webUrl: webUrl,
          code: e.code,
        ));
        return;
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final step = _step;
    final blocked = step.blocked;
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
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                blocked == null ? step.who.label : widget.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            if (blocked == null) ..._who(c),
            if (step.ways case final ways? when blocked == null)
              _Ways(
                ways: ways,
                picked: _way,
                onPicked: _sending ? null : (way) => setState(() => _way = way),
              ),
            for (final line in step.lines)
              HcWholeWords(
                line,
                style: HiCoachText.label.copyWith(color: c.ink2),
              ),
            if (blocked != null) ...[
              Text(
                SgFormat.wholeTimes(blocked.line),
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onFix(blocked.webUrl);
                },
                child: Text(blocked.button, textAlign: TextAlign.center),
              ),
            ] else ...[
              if (_refusal case final refusal?) StudentRefusal(refusal),
              if (_changed case final now?) ...[
                HcList(
                  children: [for (final row in now.rows) StudentFact(row)],
                ),
                HcList(
                  children: [
                    for (final note in now.notes)
                      StudentNote.lines(label: note.label, lines: note.lines),
                  ],
                ),
              ],
              FilledButton(
                onPressed: _sending ? null : _send,
                child: _sending
                    ? StudentSending(label: step.button)
                    : Text(step.button, textAlign: TextAlign.center),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The login, its children to tick, each new child's name and year, and
  /// "Add a child" while the form takes another.
  List<Widget> _who(HiCoachColors c) {
    final who = _step.who;
    final newChild = who.newChild;
    final hint = HiCoachText.label.copyWith(color: c.ink2);
    // [placed]: has a place already, so ticked, fixed and not sent.
    Widget tick(
      String label,
      bool value,
      ValueChanged<bool> onChanged, {
      bool placed = false,
    }) =>
        // Its own Material: a ListTile can't draw its ink through the list's
        // coloured box. Merged, so the name and the tick are read as one.
        MergeSemantics(
          child: Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              value: placed || value,
              onChanged: _sending || placed
                  ? null
                  : (on) => onChanged(on == true),
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: c.emerald700,
              // Not changeable, but still a status mark: Grey (brand's
              // disabled text) keeps it 3:1 on the sheet; the default is less.
              fillColor: placed ? WidgetStatePropertyAll(c.grey) : null,
              title: HcWholeWords(
                label,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              subtitle: placed ? Text(_hasPlace, style: hint) : null,
            ),
          ),
        );
    return [
      HcList(
        children: [
          tick(
            who.myself,
            _myself,
            (on) => setState(() {
              _myself = on;
              _myselfChosen = true;
            }),
            placed: who.myselfIn,
          ),
          for (final child in who.children)
            tick(
              child.name,
              _children.contains(child.name),
              (on) => setState(
                () => on
                    ? _children.add(child.name)
                    : _children.remove(child.name),
              ),
              placed: child.isIn,
            ),
        ],
      ),
      for (final (i, child) in _newChildren.indexed) ...[
        HcTextField(
          label: newChild.nameLabel,
          controller: child.name,
          enabled: !_sending,
          maxLength: newChild.maxLength,
          textCapitalization: TextCapitalization.words,
        ),
        LinkDropdown<int?>(
          label: newChild.birthYearLabel,
          value: child.year,
          items: {
            null: 'Choose a year',
            for (final y in newChild.years) y: '$y',
          },
          onChanged: (y) =>
              setState(() => _newChildren[i] = (name: child.name, year: y)),
        ),
        Text(newChild.birthYearHint, style: hint),
      ],
      if (_children.length + _newChildren.length < who.mostChildren)
        OutlinedButton.icon(
          onPressed: _sending
              ? null
              : () => setState(() {
                  _addChild();
                  if (!_myselfChosen) _myself = false;
                }),
          icon: const Icon(Symbols.add_rounded, size: 18),
          label: Text(newChild.button),
        ),
    ];
  }
}

/// "When a place opens": the waiting list's two ways, each with what it
/// means under its name, one to pick.
class _Ways extends StatelessWidget {
  const _Ways({
    required this.ways,
    required this.picked,
    required this.onPicked,
  });

  final ({
    String label,
    List<({String way, String label, String line})> options,
  })
  ways;
  final String? picked;

  /// Null while the answer is on its way.
  final ValueChanged<String>? onPicked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Semantics(
          header: true,
          child: Text(
            ways.label,
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
        ),
        RadioGroup<String>(
          groupValue: picked,
          onChanged: (way) {
            if (way != null) onPicked?.call(way);
          },
          child: HcList(
            children: [
              for (final option in ways.options)
                // Its own Material, and merged, as the ticks above.
                MergeSemantics(
                  child: Material(
                    type: MaterialType.transparency,
                    child: RadioListTile<String>(
                      value: option.way,
                      enabled: onPicked != null,
                      activeColor: c.emerald700,
                      title: HcWholeWords(
                        option.label,
                        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                      ),
                      subtitle: HcWholeWords(
                        option.line,
                        style: HiCoachText.label.copyWith(color: c.ink2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
