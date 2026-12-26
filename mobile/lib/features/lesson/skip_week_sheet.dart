import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/push_opening.dart' show readAfterLostAnswer;
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/refusal.dart';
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
  /// The weeks offered: read again when one had changed.
  late List<SkipChoice> _weeks = widget.weeks;

  /// The usual dates of the ticked weeks.
  final _chosen = <DateTime>{};

  /// Why the last press did nothing: one of the weeks had changed.
  String? _changed;

  List<SkipChoice> get _ticked => [
    for (final d in _weeks)
      if (_chosen.contains(d.date)) d,
  ];

  /// The call is on its way: the button is off until it lands.
  bool _sending = false;

  Future<void> _skip() async {
    if (_chosen.isEmpty || _sending) return;
    final weeks = _ticked;
    setState(() {
      _sending = true;
      _changed = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/series/${widget.seriesId}/skipped_weeks',
            body: {
              'dates': [for (final d in weeks) isoDate(d.date)],
              if (weeks.every((d) => d.shown != null))
                'shown': [for (final d in weeks) d.shown],
            },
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
      if (e.code == shownChanged) {
        return _readAgain(messenger, container, e.message);
      }
      // Skipped, moved or started meanwhile.
      if (refused(e)) {
        container.invalidate(lessonDetailsProvider(widget.lessonId));
      }
      _failed(messenger, e.message);
    } on FormatException {
      readAfterLostAnswer(container);
      _failed(messenger, unreadableAnswer);
    }
  }

  /// The weeks as they are now, the same ones ticked, with why nothing was
  /// skipped. When they can't be read, or none is left, the sheet closes.
  Future<void> _readAgain(
    ScaffoldMessengerState messenger,
    ProviderContainer container,
    String message,
  ) async {
    final lesson = lessonDetailsProvider(widget.lessonId);
    container.invalidate(lesson);
    var weeks = const <SkipChoice>[];
    try {
      // 5 seconds at most: a read that fails is tried again for longer.
      final now = await container
          .read(lesson.future)
          .timeout(const Duration(seconds: 5));
      weeks = now.series?.skipChoices ?? weeks;
    } on Object {
      // Said below: the lesson's page has its own "Try again".
    }
    if (!mounted || weeks.isEmpty) {
      _failed(messenger, message);
      if (mounted) closeLessonSheet<bool>(context);
      return;
    }
    setState(() {
      _sending = false;
      _changed = message;
      _weeks = weeks;
      _chosen.retainAll([for (final d in weeks) d.date]);
    });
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
    final ticked = _ticked;
    final count = ticked.length;
    final button = switch (count) {
      0 => 'Pick the weeks',
      1 => 'Skip ${ticked.single.label}',
      _ => 'Skip $count weeks',
    };
    return LessonSheetBody(
      top: [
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
      ],
      page: [
        HcRadioList(
          label: 'Weeks to skip',
          children: [
            for (final d in _weeks)
              HcRadioRow(
                label: d.label,
                multiple: true,
                selected: _chosen.contains(d.date),
                onTap: _sending
                    ? null
                    : () => setState(
                        () => _chosen.contains(d.date)
                            ? _chosen.remove(d.date)
                            : _chosen.add(d.date),
                      ),
              ),
          ],
        ),
      ],
      foot: [
        if (_changed case final changed?) HcRefusal(changed),
        for (final d in ticked)
          if (d.penaltyLine case final line?)
            Text(line, style: HiCoachText.label.copyWith(color: c.ink)),
        FilledButton(
          onPressed: count == 0 || _sending ? null : _skip,
          child: Text(button),
        ),
        TextButton(
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: const Text('Go back'),
        ),
      ],
    );
  }
}
