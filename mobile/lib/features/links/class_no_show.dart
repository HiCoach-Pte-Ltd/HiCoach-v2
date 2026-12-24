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

/// A student's report in a group class: that the coach didn't show up, or
/// of the weather. Either answer is for everybody in the class. Both sentences
/// are the API's.
class ClassNoShow {
  const ClassNoShow({
    required this.kind,
    required this.id,
    required this.learnerName,
    required this.line,
    required this.answerByLine,
    this.disagreement,
    this.disagree,
  });

  /// [StudentReportKind.noShow] or [StudentReportKind.weather].
  final StudentReportKind kind;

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

  factory ClassNoShow.fromJson(
    Map<String, dynamic> json, {
    StudentReportKind kind = StudentReportKind.noShow,
  }) => ClassNoShow(
    kind: kind,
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
  ApiClient api,
  StudentReportKind kind, {
  required String classId,
  required String placeId,
  required bool agree,
}) => api.post(
  '/api/v1/coach/group_classes/$classId/'
  '${kind == StudentReportKind.weather ? 'student_weather' : 'no_show_reports'}'
  '/$placeId/'
  '${agree ? 'agree' : 'decline'}',
);

/// What the coach is told once the answer is in. A yes is for the whole class,
/// and everyone with a place is told.
String classNoShowSaid(StudentReportKind kind, {required bool agree}) =>
    switch ((kind, agree)) {
      (StudentReportKind.weather, true) =>
        'Weather recorded. The students are told.',
      (StudentReportKind.weather, false) => 'Saved. They are told.',
      (_, true) =>
        'Saved. Nobody pays for this class, and everyone in it is told.',
      (_, false) => 'Saved. They are told you were there.',
    };

/// Until when, and a lesson's two answers. Either can cost the coach the
/// class's pay, so neither stands out.
class ClassNoShowAnswer extends StatelessWidget {
  const ClassNoShowAnswer({
    super.key,
    required this.kind,
    this.answerByLine,
    required this.who,
    required this.sending,
    this.onItsWay,
    required this.onAnswer,
  });

  final StudentReportKind kind;

  /// Null where the box above the buttons says it.
  final String? answerByLine;

  /// The student, said with each answer by a screen reader.
  final String who;

  /// An answer is on its way: the buttons are off until it lands.
  final bool sending;

  /// The answer to this report on its way, whose button says so.
  final bool? onItsWay;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    // With large text the two go one under another, as on a request's card.
    final large = HcLayout.largeTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        if (answerByLine case final line?)
          Text(
            line,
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
                  // As on a request's card: "I was there" stays on one line
                  // on a small phone.
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.all(HiCoachShape.space12),
                  ),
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
