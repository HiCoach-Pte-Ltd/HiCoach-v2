import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import 'student_page.dart';
import 'student_providers.dart';
import 'student_report_page.dart';

/// Reporting that the coach of lesson [id] didn't show up (spec, "A student's
/// no-show report in the app's API"), from the lesson's "My coach didn't show
/// up": the question, until when the coach can answer and what each answer
/// does, and the API's button. Every word is the API's. Once sent, the
/// lesson's page shows the API's notice, how the report stands and the button
/// that takes it back.
class StudentNoShowScreen extends ConsumerStatefulWidget {
  const StudentNoShowScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<StudentNoShowScreen> createState() =>
      _StudentNoShowScreenState();
}

class _StudentNoShowScreenState extends ConsumerState<StudentNoShowScreen> {
  /// The report is on its way: every button is off until it lands, so a
  /// double tap sends once.
  bool _sending = false;

  /// A failure, said above the button, where it is seen without scrolling.
  String? _refusal;

  /// The server's sentence once a no-show can't be reported on the lesson
  /// (also a second send after one whose answer was lost).
  String? _closed;

  void _leave() => leaveReport(context, widget.id);

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    try {
      await ref
          .read(studentLessonProvider(widget.id).notifier)
          .change('no_show', body: {});
      if (mounted) _leave();
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      final closed = e is ApiError && e.code == 'not_reportable';
      setState(() {
        _sending = false;
        if (closed) {
          _closed = refusalMessage(e);
        } else {
          _refusal = refusalMessage(e);
        }
      });
      if (closed) refreshReportedLesson(ref, widget.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    listenToReport(ref, context, noShowScreenProvider(widget.id), widget.id);
    return StudentReportPage(
      state: ref.watch(noShowScreenProvider(widget.id)),
      closed: _closed,
      sending: _sending,
      refusal: _refusal,
      onBack: _leave,
      onRetry: () => ref.invalidate(noShowScreenProvider(widget.id)),
      onSend: (_) => _sending ? null : _send,
    );
  }
}
