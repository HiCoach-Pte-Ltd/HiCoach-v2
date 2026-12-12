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

/// A lesson, or a weekly lesson, the coach sent (design/student, Lesson-offer
/// and Lesson-offer-weekly; spec, "A lesson the coach sends, 11 Dec 2026"),
/// in every state the API gives, each in its own words. While this login may
/// answer it: "Accept this lesson?" with Accept, which opens hicoach.app
/// until accepting moves into the app, and Decline, which asks first.
class StudentLinkScreen extends ConsumerStatefulWidget {
  const StudentLinkScreen({super.key, required this.code});

  final String code;

  @override
  ConsumerState<StudentLinkScreen> createState() => _StudentLinkScreenState();
}

class _StudentLinkScreenState extends ConsumerState<StudentLinkScreen> {
  /// The decline sheet is open, so a second tap doesn't open another.
  bool _asking = false;
  String? _refusal;

  AsyncNotifierProvider<LessonLinkController, LessonLinkPage> get _provider =>
      lessonLinkProvider(widget.code);

  void _open(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null) ref.read(sharingProvider).open(uri);
  }

  // shortcut: the page isn't read again on coming back from hicoach.app
  // (pulling down reads it), until accepting moves into the app.
  void _accept(LessonLinkPage link) {
    setState(() => _refusal = null);
    _open(link.webUrl);
  }

  Future<void> _decline(LessonLinkPage link) async {
    final decline = link.decline;
    if (_asking || decline == null) return;
    setState(() {
      _asking = true;
      _refusal = null;
    });
    final refusal = await showLessonSheet<String>(
      context,
      (_) => _DeclineSheet(code: widget.code, decline: decline),
    );
    if (!mounted) return;
    setState(() {
      _asking = false;
      _refusal = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(_provider);
    final link = state.value;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(when: link?.when, about: link?.title),
      children: link == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load this lesson.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              if (_refusal case final refusal?) StudentRefusal(refusal),
              if (link.question case final question?)
                _AskBox(
                  question: question,
                  lines: link.lines,
                  acceptLabel: link.acceptLabel,
                  declineLabel: link.decline?.button,
                  onAccept: () => _accept(link),
                  onDecline: () => _decline(link),
                )
              else
                for (final line in link.lines)
                  Text(
                    line,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
              if (link.rows.isNotEmpty)
                HcList(
                  children: [for (final row in link.rows) StudentFact(row)],
                ),
              if (link.paymentLine case final line?)
                Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
              if (link.notes.isNotEmpty)
                HcList(
                  children: [
                    for (final note in link.notes)
                      StudentNote(label: note.label, text: note.text),
                  ],
                ),
              HcLessonActionBar(
                actions: [
                  HcLessonAction(
                    icon: Symbols.chat_bubble_rounded,
                    label: link.messageLabel,
                    onTap: () =>
                        context.push(Routes.studentChat(link.coachSlug)),
                  ),
                ],
              ),
            ],
    );
  }
}

/// "Accept this lesson?", what to know before answering, and the two answers
/// side by side, as drawn.
class _AskBox extends StatelessWidget {
  const _AskBox({
    required this.question,
    required this.lines,
    required this.acceptLabel,
    required this.declineLabel,
    required this.onAccept,
    required this.onDecline,
  });

  final String question;
  final List<String> lines;
  final String? acceptLabel;
  final String? declineLabel;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  /// A button's width for [label]: its words at the phone's text size, and
  /// the theme's 20 at each side.
  static double _width(BuildContext context, String label) {
    final words = TextPainter(
      text: TextSpan(text: label, style: HiCoachText.bodyStrong),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = words.width + 2 * HiCoachShape.space20;
    words.dispose();
    return width;
  }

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
            Semantics(
              header: true,
              child: Text(
                question,
                style: HiCoachText.title2.copyWith(color: c.amberDeep),
              ),
            ),
            for (final line in lines)
              Text(line, style: HiCoachText.label.copyWith(color: c.amberDeep)),
            LayoutBuilder(
              builder: (context, box) {
                final buttons = [
                  if (acceptLabel case final label?)
                    FilledButton(
                      onPressed: onAccept,
                      child: Text(label, textAlign: TextAlign.center),
                    ),
                  if (declineLabel case final label?)
                    OutlinedButton(
                      onPressed: onDecline,
                      style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                      child: Text(label, textAlign: TextAlign.center),
                    ),
                ];
                // Side by side, as drawn, while each word fits on its half;
                // with large text, one under the other.
                final half = (box.maxWidth - HiCoachShape.space8) / 2;
                final paired = [acceptLabel, declineLabel].every(
                  (label) => label == null || _width(context, label) <= half,
                );
                return paired
                    ? Row(
                        spacing: HiCoachShape.space8,
                        children: [
                          for (final button in buttons) Expanded(child: button),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: HiCoachShape.space8,
                        children: buttons,
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "Decline this lesson?", asked once. Declined, it says the API's notice and
/// goes back to where the person came from, which is read again. A refusal
/// the link has moved on from (closed meanwhile) closes the sheet and is
/// given back to the page, which reads the link again; one worth trying again
/// (no connection) stays here.
class _DeclineSheet extends ConsumerStatefulWidget {
  const _DeclineSheet({required this.code, required this.decline});

  final String code;
  final ({String question, String line, String button, String keep}) decline;

  @override
  ConsumerState<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends ConsumerState<_DeclineSheet> {
  /// On its way: the buttons are off until it lands, so a double tap sends
  /// once.
  bool _sending = false;
  String? _refusal;

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final provider = lessonLinkProvider(widget.code);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      final notice = await ref.read(provider.notifier).decline();
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notice)));
      router.canPop() ? router.pop() : router.go(Routes.studentLessons);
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
    final decline = widget.decline;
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
                decline.question,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              decline.line,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (_refusal case final refusal?) StudentRefusal(refusal),
            OutlinedButton(
              onPressed: _sending ? null : _send,
              style: dangerButtonStyle(c, ready: !_sending),
              child: Text(decline.button),
            ),
            TextButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(foregroundColor: c.ink),
              child: Text(decline.keep),
            ),
          ],
        ),
      ),
    );
  }
}
