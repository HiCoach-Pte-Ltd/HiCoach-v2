import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/whole_text.dart';
import '../../core/layout/wide_layout.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';

/// How a student's report looks and what its two answers are called, wherever
/// the coach answers it: the lesson, the Requests tab, Home and the alarm.
extension StudentReportWords on StudentReportKind {
  IconData get icon => switch (this) {
    StudentReportKind.weather => Symbols.cloud_rounded,
    StudentReportKind.noShow => Symbols.person_off_rounded,
    StudentReportKind.lostHold => Symbols.credit_card_off_rounded,
  };

  String get title => switch (this) {
    StudentReportKind.weather => 'Weather report',
    StudentReportKind.noShow => 'No-show report',
    StudentReportKind.lostHold => 'Payment not held',
  };

  String get declineLabel => switch (this) {
    StudentReportKind.weather => 'Say no',
    StudentReportKind.noShow => 'I was there',
    StudentReportKind.lostHold => 'Call it off',
  };

  String get agreeLabel => switch (this) {
    StudentReportKind.lostHold => 'Teach it',
    _ => 'Agree',
  };
}

/// Agrees to the student's report on a lesson, or says no to it. Returns what
/// to tell the coach, from the lesson as it now stands.
Future<String> answerStudentReport(
  ApiClient api,
  StudentReportKind kind,
  String lessonId, {
  required bool agree,
}) async {
  final json = await api.post(
    '/api/v1/coach/lessons/$lessonId/${kind.path}/'
    '${agree ? 'agree' : 'decline'}',
  );
  final lesson = LessonDetails.fromJson(json);
  final name = lesson.card.payerName ?? lesson.card.learnerName;
  return switch ((kind, agree)) {
    (StudentReportKind.weather, false) =>
      '$name is told you said no. The lesson stays as it is.',
    (StudentReportKind.weather, true) =>
      lesson.cancellation != null
          ? 'Lesson cancelled for the weather. $name is told.'
          : 'Weather recorded. $name is told.',
    (StudentReportKind.noShow, false) =>
      '$name is told you were there. The lesson stays as it is.',
    (StudentReportKind.noShow, true) =>
      "Lesson cancelled. $name is told, and isn't charged.",
    (StudentReportKind.lostHold, true) =>
      "The lesson stays on. $name's card is tried again when it ends.",
    (StudentReportKind.lostHold, false) =>
      "Lesson called off. $name is told, and isn't charged. You get no "
          'penalty point.',
  };
}

/// A student's report waiting for the coach, on the lesson itself: what
/// agreeing does, until when the coach can answer, and the two answers (the
/// Requests tab and the alarm have the same). The lesson, Schedule, Home and
/// Requests then reload.
class StudentReportSection extends ConsumerStatefulWidget {
  const StudentReportSection({
    super.key,
    required this.lessonId,
    required this.report,
  });

  final String lessonId;
  final StudentReportInfo report;

  @override
  ConsumerState<StudentReportSection> createState() =>
      _StudentReportSectionState();
}

class _StudentReportSectionState extends ConsumerState<StudentReportSection> {
  /// An answer is on its way: both buttons are off until it lands.
  bool _sending = false;

  Future<void> _answer({required bool agree}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    String message;
    try {
      message = await answerStudentReport(
        ref.read(apiClientProvider),
        widget.report.kind,
        widget.lessonId,
        agree: agree,
      );
    } on ApiError catch (e) {
      if (e.status == 401) return;
      message = e.message;
    } on FormatException {
      message = unreadableAnswer;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    // Answered or refused, the lesson as it now stands comes from the API.
    container
      ..invalidate(lessonDetailsProvider(widget.lessonId))
      ..invalidate(requestsProvider)
      ..invalidate(scheduleProvider)
      ..invalidate(homeControllerProvider);
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final agreeText = HcWholeWords(
      _sending ? 'Sending…' : widget.report.kind.agreeLabel,
    );
    final onAgree = _sending ? null : () => _answer(agree: true);
    // Either answer can cost the coach the lesson's pay, so neither stands out.
    final even = widget.report.kind != StudentReportKind.weather;
    final agree = even
        ? OutlinedButton(onPressed: onAgree, child: agreeText)
        : FilledButton(onPressed: onAgree, child: agreeText);
    final decline = OutlinedButton(
      onPressed: _sending ? null : () => _answer(agree: false),
      child: HcWholeWords(widget.report.kind.declineLabel),
    );
    return Column(
      key: const ValueKey('student-report'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        StudentReportBox(
          kind: widget.report.kind,
          line: widget.report.line,
          answerByLine: widget.report.answerByLine,
        ),
        // One under the other with large text, as on Requests.
        if (HcLayout.largeTextOf(context)) ...[
          decline,
          agree,
        ] else
          Row(
            spacing: HiCoachShape.space8,
            children: [
              Expanded(flex: even ? 1 : 10, child: decline),
              Expanded(flex: even ? 1 : 16, child: agree),
            ],
          ),
      ],
    );
  }
}

/// What a student reported and until when to answer, in amber because it waits
/// for the coach: on a lesson and on a group class.
class StudentReportBox extends StatelessWidget {
  const StudentReportBox({
    super.key,
    required this.kind,
    required this.line,
    required this.answerByLine,
  });

  final StudentReportKind kind;
  final String line;
  final String answerByLine;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.amberSoft,
        border: Border.all(color: c.amber),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          HcSectionLabel(kind.title),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              ExcludeSemantics(
                child: Icon(kind.icon, size: 20, color: c.amberDeep),
              ),
              Expanded(
                child: Text(
                  line,
                  style: HiCoachText.label.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
          Text(
            answerByLine,
            style: HiCoachText.label.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
