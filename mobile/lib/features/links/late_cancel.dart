import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/models/json_fields.dart';

/// One answer about a student who cancelled a class late: whether they still
/// count towards the class size, in what it makes the others pay ("S$60 each,
/// the rate for 2").
class LateCancelChoice {
  const LateCancelChoice({required this.counts, required this.label});

  final bool counts;
  final String label;

  factory LateCancelChoice.fromJson(Map<String, dynamic> json) =>
      LateCancelChoice(
        counts: jsonBool(json, 'counts'),
        label: jsonString(json, 'label'),
      );
}

/// A student who cancelled a class late and pays for their place. The
/// sentences and prices come from the API, which asks only when the answer
/// changes what the others pay.
class LateCancel {
  const LateCancel({
    required this.id,
    required this.learnerName,
    required this.line,
    required this.question,
    required this.answerByLine,
    required this.choices,
    this.shown,
  });

  /// The place given up: it answers the question, with the class's id.
  final String id;
  final String learnerName;

  /// "Priya cancelled late and pays S$50."
  final String line;

  /// "What do the other 2 students pay?", or null with nothing to choose.
  final String? question;

  /// Until when, and what happens with no answer. Null without a question.
  final String? answerByLine;
  final List<LateCancelChoice> choices;

  /// What the choices say, to send back with the answer: when the others would
  /// pay something else by now, nothing is saved.
  final String? shown;

  factory LateCancel.fromJson(Map<String, dynamic> json) => LateCancel(
    id: jsonString(json, 'id'),
    learnerName: jsonString(json, 'learner_name'),
    line: jsonString(json, 'line'),
    question: jsonOptString(json, 'question'),
    answerByLine: jsonOptString(json, 'answer_by_line'),
    choices: jsonList(json, 'choices', LateCancelChoice.fromJson),
    shown: json['shown'] as String?,
  );
}

/// Sends the coach's choice about [cancel]; answers the class as it now is
/// (`{"group_class": ...}`).
Future<Map<String, dynamic>> sendLateCancelChoice(
  ApiClient api, {
  required String classId,
  required LateCancel cancel,
  required bool counts,
}) => api.post(
  '/api/v1/coach/group_classes/$classId/late_cancels/${cancel.id}',
  body: {'counts': counts, 'shown': ?cancel.shown},
);

/// The question, one button for each answer, and until when. Neither answer
/// is the app's pick, so the buttons look the same.
class LateCancelQuestion extends StatelessWidget {
  const LateCancelQuestion({
    super.key,
    required this.cancel,
    required this.who,
    required this.sending,
    this.onItsWay,
    required this.onAnswer,
  });

  final LateCancel cancel;

  /// Who cancelled, said with each answer by a screen reader.
  final String who;

  /// An answer is on its way: the buttons are off until it lands.
  final bool sending;

  /// The answer to this question on its way, whose button says so.
  final bool? onItsWay;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        if (cancel.question case final question?)
          Text(question, style: HiCoachText.bodyStrong.copyWith(color: c.ink)),
        for (final choice in cancel.choices)
          OutlinedButton(
            onPressed: sending ? null : () => onAnswer(choice.counts),
            child: Text(
              onItsWay == choice.counts ? 'Sending…' : choice.label,
              semanticsLabel:
                  '${onItsWay == choice.counts ? 'Sending…' : choice.label}, '
                  '$who',
              textAlign: TextAlign.center,
            ),
          ),
        if (cancel.answerByLine case final line?)
          Text(line, style: HiCoachText.caption.copyWith(color: c.grey)),
      ],
    );
  }
}
