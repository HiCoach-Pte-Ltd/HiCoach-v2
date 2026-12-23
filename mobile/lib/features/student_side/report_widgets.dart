import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/sheet_answers.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import 'review_models.dart';
import 'review_widgets.dart';
import 'student_providers.dart';

// Reporting a review or a coach's profile to HiCoach (docs/api/README.md,
// "Reporting a review or a coach's profile"). Every word but a lost
// connection is the API's.

/// A reason, then the button that sends it. It pops with the server's line
/// ([onSend]'s answer); a refusal stays in the sheet, with what was typed
/// kept. Closed by hand before the answer, both are said over the page.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key, required this.words, required this.onSend});

  final ReportWords words;
  final Future<String> Function(String reason) onSend;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  final _reason = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final line = await widget.onSend(_reason.text);
      if (saidOnceClosed(this, messenger, line) || !mounted) return;
      closeLessonSheet(context, line);
    } on Object catch (e) {
      final message = e is ApiError
          ? e.message
          : "Couldn't send. Check your connection and try again.";
      if (saidOnceClosed(this, messenger, message) || !mounted) return;
      setState(() => _error = message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = widget.words;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24 + MediaQuery.viewInsetsOf(context).bottom,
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
                words.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            HcTextField(
              key: const ValueKey('report-reason'),
              label: words.hint,
              controller: _reason,
              enabled: !_sending,
              maxLength: words.reasonMax,
              maxLines: 4,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  key: const ValueKey('report-error'),
                  style: HiCoachText.label.copyWith(color: c.danger),
                ),
              ),
            FilledButton(
              key: const ValueKey('report-send'),
              onPressed: _sending ? null : _send,
              child: Text(words.send),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Report" under a review, or "Report this coach" at the foot of the booking
/// screen: it opens the sheet, and once sent the line saying it was reported
/// stands in its place. [path] is what is reported, posted to.
class ReportLink extends ConsumerWidget {
  const ReportLink({
    super.key,
    required this.path,
    required this.words,
    this.reportedLine,
    this.spoken,
  });

  final String path;
  final ReportWords words;

  /// "You reported this review. HiCoach will look at it.": the person's own
  /// report was already open when the screen was read.
  final String? reportedLine;

  /// The button's name for a screen reader where its words alone don't say
  /// which one.
  final String? spoken;

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    final reports = ref.read(sentReportsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final line = await showLessonSheet<String>(
      context,
      (_) => ReportSheet(
        words: words,
        onSend: (reason) => reports.send(path, reason),
      ),
    );
    if (line == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(line)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final reported = ref.watch(sentReportsProvider)[path] ?? reportedLine;
    if (reported != null) {
      return Text(reported, style: HiCoachText.label.copyWith(color: c.grey));
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: c.grey,
          padding: EdgeInsets.zero,
          minimumSize: const Size(48, 48),
          alignment: Alignment.centerLeft,
        ),
        onPressed: () => _report(context, ref),
        child: Text(words.label, semanticsLabel: spoken),
      ),
    );
  }
}

/// A review others wrote, with "Report" under it unless the API says it can't
/// be reported ([ShownReview.canReport]: the person's own).
class ReportableReview extends StatelessWidget {
  const ReportableReview(
    this.review, {
    super.key,
    required this.slug,
    required this.words,
  });

  final ShownReview review;
  final String slug;

  /// Null from a server older than 23 Dec 2026: there is no Report.
  final ReportWords? words;

  @override
  Widget build(BuildContext context) => ReviewCard(
    review,
    footer: switch (words) {
      final words? when review.canReport || review.reportedLine != null =>
        ReportLink(
          path: '/api/v1/student/coaches/$slug/reviews/${review.id}/report',
          words: words,
          reportedLine: review.reportedLine,
          spoken: '${words.label} the review by ${review.author}',
        ),
      _ => null,
    },
  );
}
