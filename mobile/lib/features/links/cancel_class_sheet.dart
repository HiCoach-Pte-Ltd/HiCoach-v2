import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/widgets/why_picker.dart';
import '../lesson/cancel_sheet.dart' show HappensLines;
import '../lesson/series_scope_sheet.dart'
    show LessonSheetBody, showLessonSheet;
import 'group_class_models.dart';

/// What the coach chose in the cancel sheet: which classes, why (null when
/// nobody is in them, so no reason is asked for), and the why picked for that
/// reason, if any.
class ClassCancelAnswer {
  const ClassCancelAnswer({
    required this.scope,
    this.reason,
    this.detail,
    this.shown,
  });

  final String scope;
  final String? reason;
  final String? detail;

  /// What the reason came with, to send back.
  final String? shown;
}

/// Cancelling a class, in up to two steps. First "Cancel which classes?" for a
/// week of a weekly class (just this one, or this and all later ones); a
/// one-off class skips it. Then "Why are you cancelling?", as for a lesson:
/// the reasons the API offers for those classes (Weather only for one class,
/// from 2 hours before it starts; "I'm not able to make it" takes an optional
/// why, which the students and HiCoach see) with what happens, penalty point
/// included. Classes nobody is in have no reasons: a one-off class asks
/// "Cancel this class?" and a weekly choice answers straight away. The
/// choices, reasons and lines come from the API. Answers what was chosen, or
/// null when the coach keeps the class (or taps outside, or drags the sheet
/// down). [again], with [changed], is what was chosen when nothing was
/// cancelled because what it does had changed: the sheet opens on it and says so.
Future<ClassCancelAnswer?> showCancelClassSheet(
  BuildContext context,
  GroupClassDetails details, {
  ClassCancelAnswer? again,
  String? changed,
}) => showLessonSheet<ClassCancelAnswer>(
  context,
  (_) => _CancelClassSheet(details: details, again: again, changed: changed),
);

class _CancelClassSheet extends StatefulWidget {
  const _CancelClassSheet({required this.details, this.again, this.changed});

  final GroupClassDetails details;
  final ClassCancelAnswer? again;
  final String? changed;

  @override
  State<_CancelClassSheet> createState() => _CancelClassSheetState();
}

class _CancelClassSheetState extends State<_CancelClassSheet> {
  List<CancelChoice> get _choices => widget.details.cancelChoices;

  bool get _weekly => _choices.length > 1;

  /// The classes chosen, once the sheet is asking why. A one-off class with
  /// students in it starts there.
  late CancelChoice? _choice = _startingChoice();

  late CancelReason? _reason = _startingReason(_choice);

  /// The why picked for [_reason], or null.
  late String? _detail = widget.again?.detail;

  CancelChoice? _startingChoice() {
    for (final choice in _choices) {
      if (choice.scope == widget.again?.scope && choice.reasons.isNotEmpty) {
        return choice;
      }
    }
    if (_weekly || _choices.isEmpty) return null;
    final only = _choices.first;
    return only.reasons.isEmpty ? null : only;
  }

  /// The reason chosen before, or the coach's own when it is offered, as the
  /// lesson sheet starts.
  CancelReason? _startingReason(CancelChoice? choice) {
    if (choice == null || choice.reasons.isEmpty) return null;
    final wanted = widget.again?.reason ?? 'other';
    return choice.reasons.firstWhere(
      (r) => r.reason == wanted,
      orElse: () => choice.reasons.last,
    );
  }

  /// Classes nobody is in are cancelled as soon as they are chosen; others
  /// ask why first.
  void _pick(CancelChoice choice) {
    if (choice.reasons.isEmpty) {
      Navigator.of(context).pop(ClassCancelAnswer(scope: choice.scope));
      return;
    }
    setState(() {
      _choice = choice;
      _reason = _startingReason(choice);
    });
  }

  void _confirm() {
    final answer = ClassCancelAnswer(
      scope: _choice!.scope,
      reason: _reason!.reason,
      detail: _detail,
      shown: _reason!.shown,
    );
    Navigator.of(context).pop(answer);
  }

  @override
  Widget build(BuildContext context) {
    final choice = _choice;
    return choice == null
        ? LessonSheetBody(page: _whichClasses(context))
        : _why(context, choice);
  }

  /// "Cancel which classes?", or "Cancel this class?" for a one-off class
  /// nobody is in.
  List<Widget> _whichClasses(BuildContext context) {
    final c = context.colors;
    final repeats = widget.details.repeatsLine;
    final line = widget.details.cancelLine;
    return [
      Semantics(
        header: true,
        child: Text(
          _weekly ? 'Cancel which classes?' : 'Cancel this class?',
          style: HiCoachText.title2.copyWith(color: c.ink),
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space4,
        children: [
          if (_weekly && repeats != null)
            HcWholeWords(
              '${widget.details.title}, ${_lowerFirst(repeats)}',
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
          if (line != null)
            Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: [
          for (final (i, choice) in _choices.indexed)
            // As for a weekly lesson (Series-edit-sheet.dc.html), the smaller
            // change is the primary button. A choice that cancels at once has
            // the look of what can't be undone instead.
            if (choice.reasons.isNotEmpty && i == 0)
              FilledButton(
                onPressed: () => _pick(choice),
                child: Text(choice.label, textAlign: TextAlign.center),
              )
            else
              OutlinedButton(
                onPressed: () => _pick(choice),
                style: choice.reasons.isEmpty ? dangerButtonStyle(c) : null,
                child: Text(choice.label, textAlign: TextAlign.center),
              ),
          const _KeepButton(),
        ],
      ),
    ];
  }

  /// "Beginners' clinic", with the classes chosen for a weekly class.
  String _subtitle(CancelChoice choice) {
    final title = widget.details.title;
    return _weekly ? '$title · ${choice.label}' : title;
  }

  String _confirmLabel(CancelChoice choice) {
    return choice.scope == 'all_later' ? 'Cancel classes' : 'Cancel class';
  }

  /// "Why are you cancelling?" for the classes chosen.
  Widget _why(BuildContext context, CancelChoice choice) {
    final c = context.colors;
    final reason = _reason;
    final whys = reason?.details ?? const <String, String>{};
    final happens = [?widget.details.cancelLine, ?reason?.penaltyLine];
    return LessonSheetBody(
      page: [
        Semantics(
          header: true,
          child: HcWholeWords(
            'Why are you cancelling?',
            style: HiCoachText.title2.copyWith(color: c.ink),
          ),
        ),
        HcWholeWords(
          _subtitle(choice),
          style: HiCoachText.bodyText.copyWith(color: c.grey),
        ),
        HcRadioList(
          label: 'Reason',
          children: [
            for (final offered in choice.reasons)
              HcRadioRow(
                label: offered.label,
                selected: reason?.reason == offered.reason,
                onTap: () => setState(() {
                  if (reason?.reason != offered.reason) _detail = null;
                  _reason = offered;
                }),
              ),
          ],
        ),
        if (whys.isNotEmpty)
          HcWhyPicker(
            whys: whys,
            chosen: _detail,
            caption: 'Your students and HiCoach see this.',
            onChanged: (why) => setState(() => _detail = why),
          ),
        if (widget.changed case final changed?) HcRefusal(changed),
        if (happens.isNotEmpty) _WhatHappens(lines: happens),
      ],
      foot: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space4,
          children: [
            // The outcome is shown above the button before it is tapped.
            OutlinedButton(
              onPressed: reason == null ? null : _confirm,
              style:
                  OutlinedButton.styleFrom(
                    backgroundColor: c.paper,
                    foregroundColor: c.danger,
                    disabledForegroundColor: c.grey,
                    disabledBackgroundColor: c.paper2,
                  ).copyWith(
                    side: hcButtonSide(
                      c,
                      rest: BorderSide(
                        color: reason == null ? c.line : c.danger,
                        width: 1.5,
                      ),
                    ),
                  ),
              child: Text(_confirmLabel(choice)),
            ),
            const _KeepButton(),
          ],
        ),
      ],
    );
  }
}

class _KeepButton extends StatelessWidget {
  const _KeepButton();

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => Navigator.of(context).pop(),
    child: const Text('Keep the class'),
  );
}

/// The "What happens" box: who is told, and the penalty point if there is one.
class _WhatHappens extends StatelessWidget {
  const _WhatHappens({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [const HcSectionLabel('What happens'), HappensLines(lines)],
      ),
    );
  }
}

/// "Every Wednesday" inside a sentence: "every Wednesday".
String _lowerFirst(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
