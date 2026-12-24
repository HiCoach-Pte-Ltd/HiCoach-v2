import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/models/json_fields.dart';
import '../lesson/lesson_details.dart'
    show DisagreeForm, DisagreementInfo, StudentReportKind;
import '../lesson/student_report.dart' show StudentReportWords;

/// A student's report that the coach didn't show up for a group class, about
/// that student's place only. Both sentences are the API's.
class ClassNoShow {
  const ClassNoShow({
    required this.id,
    required this.learnerName,
    required this.line,
    required this.answerByLine,
    this.disagreement,
    this.disagree,
  });

  /// The place: it answers the report, with the class's id.
  final String id;
  final String learnerName;

  /// What was reported and what agreeing does, or how it was settled.
  final String line;

  /// Until when, and what no answer means. Null once it is settled.
  final String? answerByLine;

  /// What each side wrote about how it was settled, as on a lesson; null while
  /// nobody has.
  final DisagreementInfo? disagreement;

  /// The form, while the coach can disagree or answer the student who did.
  final DisagreeForm? disagree;

  factory ClassNoShow.fromJson(Map<String, dynamic> json) => ClassNoShow(
    id: jsonString(json, 'id'),
    learnerName: jsonString(json, 'learner_name'),
    line: jsonString(json, 'line'),
    answerByLine: jsonOptString(json, 'answer_by_line'),
    // Requests lists reports that still wait, without these two.
    disagreement: switch (json['disagreement']) {
      null => null,
      _ => DisagreementInfo.fromJson(jsonMap(json, 'disagreement')),
    },
    disagree: switch (json['disagree']) {
      null => null,
      _ => DisagreeForm.fromJson(jsonMap(json, 'disagree')),
    },
  );
}

/// Sends the coach's answer; the API answers the class as it now is
/// (`{"group_class": ...}`).
Future<Map<String, dynamic>> sendClassNoShowAnswer(
  ApiClient api, {
  required String classId,
  required String placeId,
  required bool agree,
}) => api.post(
  '/api/v1/coach/group_classes/$classId/no_show_reports/$placeId/'
  '${agree ? 'agree' : 'decline'}',
);

/// What the coach is told once the answer is in.
String classNoShowSaid({required bool agree}) => agree
    ? "Saved. That place isn't charged, and the family is told."
    : 'Saved. The family is told you were there.';

/// Until when, and a lesson's two answers. Either can cost the coach the
/// place's pay, so neither stands out.
class ClassNoShowAnswer extends StatelessWidget {
  const ClassNoShowAnswer({
    super.key,
    required this.answerByLine,
    required this.who,
    required this.sending,
    this.onItsWay,
    required this.onAnswer,
  });

  final String answerByLine;

  /// The student, said with each answer by a screen reader.
  final String who;

  /// An answer is on its way: the buttons are off until it lands.
  final bool sending;

  /// The answer to this report on its way, whose button says so.
  final bool? onItsWay;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    const kind = StudentReportKind.noShow;
    // With large text the two go one under another, as on a request's card.
    final large = HcLayout.largeTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Text(
          answerByLine,
          style: HiCoachText.label.copyWith(
            color: context.colors.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        Flex(
          direction: large ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: large
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          spacing: HiCoachShape.space8,
          children: [
            for (final (agree, label) in [
              (false, kind.declineLabel),
              (true, kind.agreeLabel),
            ])
              Expanded(
                flex: large ? 0 : 1,
                child: OutlinedButton(
                  onPressed: sending ? null : () => onAnswer(agree),
                  child: Text(
                    onItsWay == agree ? 'Sending…' : label,
                    semanticsLabel:
                        '${onItsWay == agree ? 'Sending…' : label}, $who',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
