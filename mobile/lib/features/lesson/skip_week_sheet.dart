import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/left_early.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'reschedule_options.dart';
import 'series_scope_sheet.dart';

/// The answer of `POST /api/v1/coach/series/:id/skipped_weeks`.
class SkippedWeek {
  const SkippedWeek({
    required this.date,
    required this.dates,
    required this.line,
  });

  /// The first week's usual date.
  final DateTime date;

  /// Every skipped week's usual date, earliest first.
  final List<DateTime> dates;

  /// "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can pick
  /// another time for that week." The API's words.
  final String line;

  factory SkippedWeek.fromJson(Map<String, dynamic> json) {
    final date = jsonDate(json, 'date');
    final dates = json['dates'];
    return SkippedWeek(
      date: date,
      dates: dates is List
          ? [for (final d in dates) parseJsonDate('$d', 'dates')]
          : [date],
      line: jsonString(json, 'line'),
    );
  }
}

/// "Skip a week" for a series: the weeks the API offers in `skip_choices`
/// (this lesson's own week first), any number of which can be ticked
/// (Joshua, 9 Dec 2026), then one button to skip them all. The API's line
/// tells the coach it is done and the lesson is read again; a refusal shows
/// the API's message. Answers true once weeks are skipped.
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
  /// The ticked weeks, in the order the API offers them.
  final _chosen = <SkipChoice>{};

  /// The call is on its way: the button is off until it lands.
  bool _sending = false;

  Future<void> _skip() async {
    if (_chosen.isEmpty || _sending) return;
    final dates = [
      for (final d in widget.weeks)
        if (_chosen.contains(d)) isoDate(d.date),
    ];
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/series/${widget.seriesId}/skipped_weeks',
            body: {'dates': dates},
          );
      final done = SkippedWeek.fromJson(json);
      // A created lesson of that week is cancelled: the schedule and Home
      // change with it.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider);
      container.invalidate(lessonDetailsProvider(widget.lessonId));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done.line)));
      if (mounted) closeLessonSheet(context, true);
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
    final count = _chosen.length;
    final button = switch (count) {
      0 => 'Pick the weeks',
      1 => 'Skip ${_chosen.single.label}',
      _ => 'Skip $count weeks',
    };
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
                'Skip weeks',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              'Tick every week to skip.',
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: HcRadioList(
                  label: 'Weeks to skip',
                  children: [
                    for (final d in widget.weeks)
                      HcRadioRow(
                        label: d.label,
                        multiple: true,
                        selected: _chosen.contains(d),
                        onTap: _sending
                            ? null
                            : () => setState(
                                () => _chosen.contains(d)
                                    ? _chosen.remove(d)
                                    : _chosen.add(d),
                              ),
                      ),
                  ],
                ),
              ),
            ),
            for (final d in widget.weeks)
              if (d.penaltyLine case final line? when _chosen.contains(d))
                Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
            FilledButton(
              onPressed: count == 0 || _sending ? null : _skip,
              child: Text(button),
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
