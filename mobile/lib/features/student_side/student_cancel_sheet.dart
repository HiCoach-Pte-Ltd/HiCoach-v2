import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/hc_text_field.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';

/// Cancelling lesson [id] (spec, "Student side, 8 Dec 2026"): for a weekly
/// lesson, what to cancel first; then what it costs, said before anything
/// else, an optional note for the coach, and the API's button. Every word is
/// the API's. Once cancelled, the lesson's page shows the API's notice.
Future<void> showStudentCancelSheet(BuildContext context, String id) =>
    showLessonSheet<void>(context, (_) => _CancelSheet(id: id));

class _CancelSheet extends ConsumerStatefulWidget {
  const _CancelSheet({required this.id});

  final String id;

  @override
  ConsumerState<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends ConsumerState<_CancelSheet> {
  /// Null until a weekly lesson's scope is picked (or the API says it).
  String? _scope;
  final _note = TextEditingController();

  /// The cancel is on its way: every button is off until it lands.
  bool _sending = false;
  String? _refusal;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _gone(String message) =>
      leaveGoneLesson(context, message, fromSheet: true);

  Future<void> _cancel(CancelSheet sheet) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final note = _note.text.trim();
    // Taken before the call: the sheet may be closed by hand while it is on
    // its way, and the student must still hear that nothing was cancelled.
    final messenger = ScaffoldMessenger.of(context);
    try {
      final open = await changeLesson(
        this,
        studentLessonProvider(widget.id),
        Routes.studentLesson(widget.id),
        (lesson) => lesson.change(
          'cancel',
          body: {
            'scope': ?sheet.scope,
            'shown_cost': ?sheet.shownCost,
            if (note.isNotEmpty) 'note': note,
          },
        ),
      );
      if (open && mounted) closeLessonSheet<void>(context);
    } on Object catch (e) {
      if (e is ApiError && e.status == 401) return;
      // A lost answer may have been a yes, and a second tap is then refused:
      // the lesson's page says how it stands.
      if (answerLost(e) || (e is ApiError && e.status == 409)) {
        final now = await ref
            .read(studentLessonProvider(widget.id).notifier)
            .readAgain();
        if (now != null && now.buttons.cancel == null) {
          // Still booked, so not cancelled: it has started, say.
          if (now.booked) sayNotice(messenger, refusalMessage(e));
          if (mounted) closeLessonSheet<void>(context);
          return;
        }
      }
      if (saidOnceClosed(this, messenger, e) || !mounted) return;
      if (e is ApiError && e.status == 404) return _gone(e.message);
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
      });
      // It costs something else by now: the sheet is read again and says so.
      if (e is ApiError && e.code == 'cancel_cost_changed') {
        ref.invalidate(cancelSheetProvider((id: widget.id, scope: _scope)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = (id: widget.id, scope: _scope);
    ref.listen(cancelSheetProvider(key), (_, next) {
      if (next.error case ApiError(status: 404, :final message)) {
        _gone(message);
      } else if (refused(next.error)) {
        // Cancelled or started since: the lesson's page under the sheet is as
        // old, and is read again.
        ref.read(studentLessonProvider(widget.id).notifier).readAgain();
      }
    });
    final state = ref.watch(cancelSheetProvider(key));
    final sheet = state.value;
    return SafeArea(
      child: Padding(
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
            if (sheet == null || state.isLoading)
              StudentNotLoaded.ofLesson(
                state: state,
                failed: refusalMessage(state.error ?? ''),
                onRetry: () => ref.invalidate(cancelSheetProvider(key)),
                onWayOn: () => closeLessonSheet<void>(context),
              )
            else if (sheet.asksScope)
              // Large text can make it taller than the phone.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: HiCoachShape.space16,
                    children: _scopeStep(context, sheet),
                  ),
                ),
              )
            else
              Flexible(child: _costStep(context, sheet)),
            if (sheet != null && !state.isLoading)
              TextButton(
                onPressed: _sending
                    ? null
                    : () => Navigator.of(context).maybePop(),
                child: Text(sheet.keepLabel),
              ),
          ],
        ),
      ),
    );
  }

  /// "Do you want to cancel just this lesson, or this and all future
  /// lessons?" The first choice is the safer one, so it is the primary.
  List<Widget> _scopeStep(BuildContext context, CancelSheet sheet) => [
    if (sheet.scopeQuestion case final question?) _Title(question),
    for (final (i, choice) in sheet.scopeChoices.indexed)
      if (i == 0)
        FilledButton(
          onPressed: () => setState(() => _scope = choice.scope),
          child: Text(choice.label, textAlign: TextAlign.center),
        )
      else
        OutlinedButton(
          onPressed: () => setState(() => _scope = choice.scope),
          child: Text(choice.label, textAlign: TextAlign.center),
        ),
  ];

  Widget _costStep(BuildContext context, CancelSheet sheet) {
    final c = context.colors;
    final ready = !_sending;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space16,
        children: [
          if (sheet.question case final question?) _Title(question),
          // What it costs comes first, in the API's order.
          for (final (i, line) in sheet.introLines.indexed)
            Text(
              SgFormat.wholeTimes(line),
              style: (i == 0 ? HiCoachText.bodyStrong : HiCoachText.bodyText)
                  .copyWith(color: c.ink),
            ),
          if (sheet.lines.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                color: c.paper2,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: HiCoachShape.space16,
                vertical: HiCoachShape.space12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: HiCoachShape.space12,
                children: [
                  for (final line in sheet.lines)
                    MergeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            SgFormat.wholeTimes(line.when),
                            style: HiCoachText.labelStrong.copyWith(
                              color: c.ink,
                            ),
                          ),
                          // A charge is said in the words; the colour only
                          // repeats it.
                          Text(
                            line.cost,
                            style: HiCoachText.label.copyWith(
                              color: line.charged ? c.danger : c.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (sheet.noteLabel case final label?)
            HcTextField(
              label: label,
              controller: _note,
              enabled: ready,
              maxLength: sheet.noteMax,
              maxLines: 4,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
            ),
          if (_refusal case final refusal?) StudentRefusal(refusal),
          if (sheet.button case final button?)
            OutlinedButton(
              onPressed: ready ? () => _cancel(sheet) : null,
              style: dangerButtonStyle(c, ready: ready),
              child: _sending
                  ? StudentSending(label: button)
                  : Text(button, textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      SgFormat.wholeTimes(text),
      style: HiCoachText.title2.copyWith(color: context.colors.ink),
    ),
  );
}
