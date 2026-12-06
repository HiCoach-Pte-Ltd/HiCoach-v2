import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/radio_row.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'reschedule_options.dart';
import 'series_scope_sheet.dart';

/// The answer of `POST /api/v1/coach/series/:id/skipped_weeks`.
class SkippedWeek {
  const SkippedWeek({required this.date, required this.line});

  /// The week's usual date, as sent.
  final DateTime date;

  /// "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can pick
  /// another time for that week." The API's words.
  final String line;

  factory SkippedWeek.fromJson(Map<String, dynamic> json) =>
      SkippedWeek(date: jsonDate(json, 'date'), line: jsonString(json, 'line'));
}

/// "Skip a week" for a series: the weeks the API offers in `skip_choices`
/// (this lesson's own week first), then one button to skip the one chosen.
/// The API's line tells the coach it is done and the lesson is read again; a
/// refusal shows the API's message. Answers true once a week is skipped.
Future<bool?> showSkipWeekSheet(
  BuildContext context, {
  required LessonDetails details,
}) => showLessonSheet<bool>(
  context,
  (_) => _SkipWeekSheet(
    seriesId: details.series!.id,
    lessonId: details.card.id,
    weeks: details.series!.skipChoices,
  ),
);

class _SkipWeekSheet extends StatefulWidget {
  const _SkipWeekSheet({
    required this.seriesId,
    required this.lessonId,
    required this.weeks,
  });

  final String seriesId;
  final String lessonId;
  final List<SkipChoice> weeks;

  @override
  State<_SkipWeekSheet> createState() => _SkipWeekSheetState();
}

class _SkipWeekSheetState extends State<_SkipWeekSheet> {
  SkipChoice? _chosen;

  /// The call is on its way: the button is off until it lands.
  bool _sending = false;

  Future<void> _skip() async {
    final choice = _chosen;
    if (choice == null || _sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/series/${widget.seriesId}/skipped_weeks',
            body: {'date': isoDate(choice.date)},
          );
      final done = SkippedWeek.fromJson(json);
      // A created lesson of that week is cancelled: the schedule and Home
      // change with it.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider);
      container.invalidate(lessonDetailsProvider(widget.lessonId));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done.line)));
      navigator.pop(true);
    } on ApiError catch (e) {
      if (e.status == 401) return;
      _failed(messenger, e.message);
    } on FormatException {
      _failed(
        messenger,
        'The server sent something the app does not understand.',
      );
    }
  }

  void _failed(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final chosen = _chosen;
    return SafeArea(
      child: Padding(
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
                'Skip a week',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: HcRadioList(
                  label: 'Weeks to skip',
                  children: [
                    for (final d in widget.weeks)
                      HcRadioRow(
                        label: d.label,
                        selected: chosen == d,
                        onTap: _sending
                            ? null
                            : () => setState(() => _chosen = d),
                      ),
                  ],
                ),
              ),
            ),
            FilledButton(
              onPressed: chosen == null || _sending ? null : _skip,
              child: Text(
                chosen == null ? 'Pick a week' : 'Skip ${chosen.label}',
              ),
            ),
            TextButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              child: Text(
                'Go back',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
