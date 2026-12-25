import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/models/line_names.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'same_time_stack.dart' show DontAskAgain, SameTimeAnswer;

/// Asked before a coach declines a request: Decline stands right beside
/// Accept and can't be undone (spec, D117). [name]: whose request it is;
/// [told]: who hears the answer. [stack]: other students asked for the same
/// time, so "Don't ask me again" is offered as it is for Accept. Answers null
/// for "Go back" (or a tap outside, or a drag down).
Future<SameTimeAnswer?> showDeclineConfirm(
  BuildContext context, {
  required String name,
  required String told,
  bool move = false,
  bool stack = false,
}) => showLessonSheet<SameTimeAnswer>(
  context,
  (_) => _DeclineConfirm(
    question: move ? 'Decline the new time?' : "Decline $name's request?",
    line: move
        ? "You can't undo this. ${firstNameOf(told)} is told, and the lesson "
              'stays as booked.'
        : "You can't undo this. ${firstNameOf(told)} is told, and shown your "
              'other open times.',
    stack: stack,
  ),
);

class _DeclineConfirm extends StatefulWidget {
  const _DeclineConfirm({
    required this.question,
    required this.line,
    required this.stack,
  });

  final String question, line;
  final bool stack;

  @override
  State<_DeclineConfirm> createState() => _DeclineConfirmState();
}

class _DeclineConfirmState extends State<_DeclineConfirm> {
  bool _dontAsk = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
                widget.question,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              widget.line,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
            if (widget.stack)
              DontAskAgain(
                on: _dontAsk,
                onChanged: (on) => setState(() => _dontAsk = on),
              ),
            OutlinedButton(
              key: const ValueKey('decline-confirm'),
              onPressed: () =>
                  Navigator.of(context)
                      .pop<SameTimeAnswer>((dontAskAgain: _dontAsk)),
              style: dangerButtonStyle(c),
              child: const Text('Decline'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Go back'),
            ),
          ],
        ),
      ),
    );
  }
}
