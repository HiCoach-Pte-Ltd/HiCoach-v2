import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/page_band.dart';
import 'student_page.dart';
import 'student_providers.dart';
import 'student_report_page.dart';

/// Reporting that the coach of class [id] didn't show up, for [learnerId]'s
/// place alone (spec, "Reporting a group class"), from the class's "My coach
/// didn't show up": a lesson's screen, with the class's words from the API.
/// Once sent, the API's notice is said and the class's page shows how the
/// report stands and the button that takes it back.
class StudentClassNoShowScreen extends ConsumerStatefulWidget {
  const StudentClassNoShowScreen({
    super.key,
    required this.id,
    required this.learnerId,
  });

  final String id;
  final String learnerId;

  @override
  ConsumerState<StudentClassNoShowScreen> createState() =>
      _StudentClassNoShowScreenState();
}

class _StudentClassNoShowScreenState
    extends ConsumerState<StudentClassNoShowScreen> {
  /// The report is on its way: every button is off until it lands, so a
  /// double tap sends once.
  bool _sending = false;

  /// A failure, said above the button, where it is seen without scrolling.
  String? _refusal;

  void _leaveSent() => leaveSaved(context, Routes.studentClass(widget.id));

  void _leave() => context.canPop()
      ? context.pop()
      : context.go(Routes.studentClass(widget.id));

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final provider = groupClassProvider((id: widget.id, week: null));
    final groupClass = ref.read(provider.notifier);
    try {
      final answer = await keepUntilDone(
        context,
        provider,
        () => groupClass.answerNoShow(
          classNoShowPath(widget.id),
          widget.learnerId,
        ),
      );
      // The page under this one may have been opened by the class's link.
      container.invalidate(groupClassProvider);
      if (answer.notice case final notice?) sayNotice(messenger, notice);
      if (stillOpen(this)) _leaveSent();
    } on Object catch (e) {
      container.invalidate(groupClassProvider);
      if (saidOnceClosed(this, messenger, e)) return;
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      // Not reportable any more, also a second send after one whose answer
      // was lost: the class shows how it stands.
      if (e is ApiError && e.code == notReportable) {
        sayNotice(messenger, e.message);
        return _leaveSent();
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = classNoShowScreenProvider((
      id: widget.id,
      learnerId: widget.learnerId,
    ));
    ref.listen(provider, (_, next) {
      switch (next.error) {
        case ApiError(status: 404, :final message):
          leaveGoneLesson(context, message);
        case ApiError(code: notReportable):
          ref.invalidate(groupClassProvider);
      }
    });
    return StudentReportPage(
      state: ref.watch(provider),
      sending: _sending,
      refusal: _refusal,
      backLabel: 'Back to the class',
      onBack: _leave,
      onRetry: () => ref.invalidate(provider),
      onSend: (_) => _sending ? null : _send,
    );
  }
}
