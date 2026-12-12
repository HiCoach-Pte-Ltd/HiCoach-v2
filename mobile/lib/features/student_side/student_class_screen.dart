import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/lesson_action_bar.dart';
import '../../core/widgets/milestone_row.dart' show HcList;
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'student_lesson_screen.dart'
    show StudentFact, StudentNote, StudentPageBand;
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// A group class the family is in (spec, "The app's class page"), in every
/// state the API gives, in hicoach.app's words and order: how it stands, a
/// payment the bank wants approved, each place in line with its button, the
/// class's details, joining (on hicoach.app for now), Message (the app's chat
/// with the coach) and each place that can be cancelled, which asks first.
class StudentClassScreen extends ConsumerStatefulWidget {
  const StudentClassScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<StudentClassScreen> createState() => _StudentClassScreenState();
}

class _StudentClassScreenState extends ConsumerState<StudentClassScreen> {
  /// The cancel sheet is open, or leaving the line is on its way, so a second
  /// tap does nothing.
  bool _busy = false;
  String? _refusal;

  AsyncNotifierProvider<GroupClassController, GroupClassPage> get _provider =>
      groupClassProvider(widget.id);

  void _open(String url) {
    setState(() => _refusal = null);
    final uri = Uri.tryParse(url);
    if (uri != null) ref.read(sharingProvider).open(uri);
  }

  Future<void> _leave(ClassLearner learner) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final refusal = await showLessonSheet<String>(
      context,
      (_) => _LeaveSheet(id: widget.id, learner: learner),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refusal = refusal;
    });
  }

  /// hicoach.app takes a place in line back without asking, so the app does
  /// too.
  Future<void> _stopWaiting(String learnerId) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      final answer = await ref.read(_provider.notifier).stopWaiting(learnerId);
      _answered(answer, messenger, router);
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      setState(() => _refusal = refusalMessage(e));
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
              if (_refusal case final refusal?) StudentRefusal(refusal),
              for (final line in page.lines)
                Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
              for (final wait in page.waits)
                _WaitBox(
                  line: wait.line,
                  button: wait.button,
                  onTap: _busy ? null : () => _stopWaiting(wait.learnerId),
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
                  children: [for (final row in page.rows) StudentFact(row)],
                ),
              if (page.notes.isNotEmpty)
                HcList(
                  children: [
                    for (final note in page.notes)
                      StudentNote.lines(label: note.label, lines: note.lines),
                  ],
                ),
              for (final label in [?page.joinLabel, ?page.waitLabel])
                FilledButton(
                  onPressed: () => _open(page.webUrl),
                  child: Text(label, textAlign: TextAlign.center),
                ),
              HcLessonActionBar(
                actions: [
                  HcLessonAction(
                    icon: Symbols.chat_bubble_rounded,
                    label: page.messageLabel,
                    onTap: () =>
                        context.push(Routes.studentChat(page.coachSlug)),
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

/// Says the API's notice, and goes back to where the person came from when
/// the class is no longer theirs to open.
void _answered(
  ({String notice, bool gone}) answer,
  ScaffoldMessengerState messenger,
  GoRouter router,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(answer.notice)));
  if (!answer.gone) return;
  router.canPop() ? router.pop() : router.go(Routes.studentLessons);
}

/// The bank wants to approve a place's payment, which is done on hicoach.app
/// until the app has the card (piece A5): amber, as anything that needs the
/// person's answer.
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
            Text(line, style: HiCoachText.label.copyWith(color: c.amberDeep)),
            FilledButton(
              onPressed: onTap,
              child: Text(button, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the family's learners in line: where they stand, and the button
/// that takes them off it.
class _WaitBox extends StatelessWidget {
  const _WaitBox({
    required this.line,
    required this.button,
    required this.onTap,
  });

  final String line;
  final String button;

  /// Null while a change is on its way.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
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
            Text(line, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
            OutlinedButton(
              onPressed: onTap,
              child: Text(button, textAlign: TextAlign.center),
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
  const _LeaveSheet({required this.id, required this.learner});

  final String id;
  final ClassLearner learner;

  @override
  ConsumerState<_LeaveSheet> createState() => _LeaveSheetState();
}

class _LeaveSheetState extends ConsumerState<_LeaveSheet> {
  /// On its way: the buttons are off until it lands, so a double tap sends
  /// once.
  bool _sending = false;
  String? _refusal;

  Future<void> _send(String scope) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final provider = groupClassProvider(widget.id);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      final answer = await ref
          .read(provider.notifier)
          .leave(widget.learner.id, scope);
      navigator.pop();
      _answered(answer, messenger, router);
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message, fromSheet: true);
      }
      if (e is ApiError && e.status == 409) {
        ref.invalidate(provider);
        navigator.pop(e.message);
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
              Text(note, style: HiCoachText.bodyText.copyWith(color: c.ink)),
            // A charge is said in the words; the colour only repeats it.
            if (learner.cost case final cost?)
              Text(
                cost,
                style: HiCoachText.bodyStrong.copyWith(color: c.danger),
              ),
            // Read before choosing, as the decline sheet's line is.
            Text(
              learner.line,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (_refusal case final refusal?) StudentRefusal(refusal),
            for (final choice in learner.choices)
              OutlinedButton(
                onPressed: ready ? () => _send(choice.scope) : null,
                style: dangerButtonStyle(c, ready: ready),
                child: Text(choice.label, textAlign: TextAlign.center),
              ),
            TextButton(
              onPressed: ready ? () => Navigator.of(context).pop() : null,
              style: TextButton.styleFrom(foregroundColor: c.ink),
              child: Text(learner.keep),
            ),
          ],
        ),
      ),
    );
  }
}
