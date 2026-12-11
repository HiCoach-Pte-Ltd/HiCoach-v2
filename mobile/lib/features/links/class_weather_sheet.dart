import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../../core/widgets/radio_row.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../lesson/weather_options.dart' show StopTime;
import '../lesson/weather_sheet.dart' show WeatherTimesFailed, WhatHappens;
import 'group_class_models.dart';

/// `GET /api/v1/coach/group_classes/:id/weather_options`: how time played is
/// rounded, and the times play could have stopped, each with what it makes the
/// students pay. Dropped when the sheet closes.
final classWeatherOptionsProvider = FutureProvider.autoDispose
    .family<({String stepLine, List<StopTime> stopTimes}), String>(
      retry: (_, _) => null,
      (ref, id) async {
        final json = await ref
            .watch(apiClientProvider)
            .get('/api/v1/coach/group_classes/$id/weather_options');
        try {
          return (
            stepLine: jsonString(json, 'step_line'),
            stopTimes: jsonList(json, 'stop_times', StopTime.fromJson),
          );
        } on FormatException {
          throw const ApiError(
            'unexpected_response',
            'The server sent something the app does not understand.',
            200,
          );
        }
      },
    );

/// "When did weather stop play?" for a class that is on. Answers the time the
/// coach reports, or null when they go back; the class's screen sends it.
Future<StopTime?> showClassWeatherSheet(
  BuildContext context,
  GroupClassDetails details,
) => showLessonSheet<StopTime>(
  context,
  (_) => _ClassWeatherSheet(details: details),
);

class _ClassWeatherSheet extends ConsumerStatefulWidget {
  const _ClassWeatherSheet({required this.details});

  final GroupClassDetails details;

  @override
  ConsumerState<_ClassWeatherSheet> createState() => _ClassWeatherSheetState();
}

class _ClassWeatherSheetState extends ConsumerState<_ClassWeatherSheet> {
  StopTime? _chosen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = classWeatherOptionsProvider(widget.details.id);
    final options = ref.watch(provider);
    final data = options.value;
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
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: HiCoachShape.space16,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'When did weather stop play?',
                        style: HiCoachText.title2.copyWith(color: c.ink),
                      ),
                    ),
                    Text(
                      '${widget.details.title} · ${widget.details.joinedLine}',
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                    if (data != null) ...[
                      Text(
                        data.stepLine,
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                      HcRadioList(
                        label: 'Time weather stopped play',
                        children: [
                          for (final t in data.stopTimes)
                            HcRadioRow(
                              label: t.label,
                              selected: t.stoppedAt == chosen?.stoppedAt,
                              onTap: () => setState(() => _chosen = t),
                            ),
                        ],
                      ),
                      if (chosen != null) WhatHappens(lines: chosen.lines),
                    ] else if (options.hasError)
                      WeatherTimesFailed(
                        error: options.error,
                        onRetry: () => ref.invalidate(provider),
                      )
                    else
                      Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.emerald500,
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
                if (data != null)
                  FilledButton(
                    onPressed: chosen == null
                        ? null
                        : () => Navigator.of(context).pop(chosen),
                    child: Text(chosen?.button ?? 'Weather stopped play'),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Go back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
