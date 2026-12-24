import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/line_names.dart';
import '../../core/widgets/radio_row.dart';
import '../../core/widgets/left_early.dart';
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'cancel_sheet.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';
import 'series_scope_sheet.dart';
import 'weather_options.dart';

/// What the sheet hands back when the coach wants to cancel for weather
/// instead (the lesson has not started).
class _CancelInstead {
  const _CancelInstead();
}

/// "When did weather stop play?": the times the API offers, what the chosen
/// one would do in the API's own lines, then "Weather stop at 9:20 am" and
/// "Go back". Before the lesson starts its title is "Weather cancellation", like
/// the button that opens it, and it offers "Cancel for weather", which opens
/// the cancel sheet with Weather chosen. Answers the lesson as it now stands
/// once reported (already shown on the lesson screen, with Schedule and Home
/// read again), or null when nothing was reported.
Future<LessonDetails?> showWeatherSheet(
  BuildContext context,
  LessonDetails details,
) async {
  final result = await showLessonSheet<Object>(
    context,
    (_) => _WeatherSheet(details: details),
  );
  if (result is LessonDetails) return result;
  if (result is _CancelInstead && context.mounted) {
    return showCancelSheet(
      context,
      details,
      SeriesScope.thisLesson,
      reason: 'weather',
    );
  }
  return null;
}

class _WeatherSheet extends ConsumerStatefulWidget {
  const _WeatherSheet({required this.details});

  final LessonDetails details;

  @override
  ConsumerState<_WeatherSheet> createState() => _WeatherSheetState();
}

class _WeatherSheetState extends ConsumerState<_WeatherSheet> {
  /// The chosen time's `stopped_at` instant; null until the coach chooses.
  DateTime? _chosen;

  /// The call is on its way: every button is off until it lands.
  bool _sending = false;

  String get _id => widget.details.card.id;

  Future<void> _report(StopTime time) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    // The person told is the payer: for a child's lesson, the parent.
    final card = widget.details.card;
    final told = sentenceCase(firstNameOf(card.payerName ?? card.learnerName));
    try {
      final json = await container
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/lessons/$_id/weather_report',
            body: {'stopped_at': time.stoppedAtWire},
          );
      final details = LessonDetails.fromJson(json);
      container.read(lessonDetailsProvider(_id).notifier).replace(details);
      // The lesson's credit line changes on Schedule and Home too.
      container
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Weather reported. $told is told.')),
        );
      if (mounted) closeLessonSheet(context, details);
    } on ApiError catch (e) {
      if (e.status == 401) return;
      _failed(messenger, container, e.message);
    } on FormatException {
      _failed(messenger, container, unreadableAnswer);
    }
  }

  /// Says what went wrong and reads the lesson again: weather may already be
  /// reported or the lesson over. The sheet's question is stale, so it closes.
  void _failed(
    ScaffoldMessengerState messenger,
    ProviderContainer container,
    String message,
  ) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    container.invalidate(lessonDetailsProvider(_id));
    if (mounted) closeLessonSheet<LessonDetails>(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final card = widget.details.card;
    final start = SgFormat.toSingapore(card.startsAt);
    // Cancelled or reported since: the lesson's page is as old.
    ref.listen(weatherOptionsProvider(_id), (_, next) {
      if (refused(next.error)) ref.invalidate(lessonDetailsProvider(_id));
    });
    final options = ref.watch(weatherOptionsProvider(_id));
    final data = options.value;
    StopTime? chosen;
    if (data != null) {
      for (final t in data.stopTimes) {
        if (t.stoppedAt == _chosen) chosen = t;
      }
    }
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
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        data?.beforeStart == null
                            ? 'When did weather stop play?'
                            : 'Weather cancellation',
                        style: HiCoachText.title2.copyWith(color: c.ink),
                      ),
                    ),
                    Text(
                      '${card.learnerName} · ${SgFormat.day(start)}, '
                      '${SgFormat.time(start)}',
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                    if (data != null)
                      ..._loaded(context, data, chosen)
                    else if (options.hasError)
                      WeatherTimesFailed(
                        error: options.error,
                        onRetry: () =>
                            ref.invalidate(weatherOptionsProvider(_id)),
                      )
                    else
                      Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.emerald700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: HiCoachShape.space4,
              children: [
                if (data?.beforeStart case final before?) ...[
                  // No button more than 2 hours before the start: the line
                  // above says when weather can cancel the lesson.
                  if (before.button case final button?)
                    FilledButton(
                      onPressed: _sending
                          ? null
                          : () =>
                                Navigator.of(context)
                                    .pop(const _CancelInstead()),
                      child: Text(button),
                    ),
                ] else if (data != null)
                  FilledButton(
                    onPressed: chosen == null || _sending
                        ? null
                        : () => _report(chosen!),
                    child: Text(chosen?.button ?? 'Weather stop'),
                  ),
                TextButton(
                  onPressed: _sending
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Go back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _loaded(
    BuildContext context,
    WeatherOptions data,
    StopTime? chosen,
  ) {
    final c = context.colors;
    final before = data.beforeStart;
    if (before != null) {
      return [
        Text(before.line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
      ];
    }
    return [
      Text(data.stepLine, style: HiCoachText.label.copyWith(color: c.grey)),
      HcRadioList(
        label: 'Time weather stopped play',
        children: [
          for (final t in data.stopTimes)
            HcRadioRow(
              label: t.label,
              selected: t.stoppedAt == _chosen,
              onTap: _sending
                  ? null
                  : () => setState(() => _chosen = t.stoppedAt),
            ),
        ],
      ),
      if (chosen != null) WhatHappens(lines: chosen.lines),
    ];
  }
}

/// The times didn't load: why, and "Try again" when that can help.
class WeatherTimesFailed extends StatelessWidget {
  const WeatherTimesFailed({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          error is ApiError
              ? (error! as ApiError).message
              : "Couldn't load the times.",
          style: HiCoachText.label.copyWith(color: c.ink),
        ),
        if (!refused(error))
          TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

/// The "What happens" box: the API's lines for the time chosen.
class WhatHappens extends StatelessWidget {
  const WhatHappens({super.key, required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HiCoachShape.space16,
        vertical: HiCoachShape.space12,
      ),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          for (final line in lines)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Symbols.chevron_right_rounded,
                      size: 18,
                      color: c.grey,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: HiCoachText.label.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
