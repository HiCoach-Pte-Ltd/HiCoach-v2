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
import '../home/home_controller.dart';
import '../schedule/schedule_controller.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';

/// Agrees to the student's weather report on a lesson, or says no to it.
/// Returns what to tell the coach, from the lesson as it now stands.
Future<String> answerStudentWeather(
  ApiClient api,
  String lessonId, {
  required bool agree,
}) async {
  final json = await api.post(
    '/api/v1/coach/lessons/$lessonId/weather_report/'
    '${agree ? 'agree' : 'decline'}',
  );
  final lesson = LessonDetails.fromJson(json);
  final name = lesson.card.payerName ?? lesson.card.learnerName;
  if (!agree) return '$name is told you said no. The lesson stays as it is.';
  return lesson.cancellation != null
      ? 'Lesson cancelled for the weather. $name is told.'
      : 'Weather recorded. $name is told.';
}

/// A student's weather report waiting for the coach, on the lesson itself:
/// what agreeing does, until when the coach can answer, and the two answers
/// (the Requests tab and the alarm have the same). The lesson, Schedule, Home
/// and Requests then reload.
class StudentWeatherSection extends ConsumerStatefulWidget {
  const StudentWeatherSection({
    super.key,
    required this.lessonId,
    required this.weather,
  });

  final String lessonId;
  final StudentWeatherInfo weather;

  @override
  ConsumerState<StudentWeatherSection> createState() =>
      _StudentWeatherSectionState();
}

class _StudentWeatherSectionState extends ConsumerState<StudentWeatherSection> {
  /// An answer is on its way: both buttons are off until it lands.
  bool _sending = false;

  Future<void> _answer({required bool agree}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      message = await answerStudentWeather(
        ref.read(apiClientProvider),
        widget.lessonId,
        agree: agree,
      );
    } on ApiError catch (e) {
      if (e.status == 401) return;
      message = e.message;
    } on FormatException {
      message = 'The server sent something the app does not understand.';
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (!mounted) return;
    // Answered or refused, the lesson as it now stands comes from the API.
    ref
      ..invalidate(lessonDetailsProvider(widget.lessonId))
      ..invalidate(requestsProvider)
      ..invalidate(scheduleProvider)
      ..invalidate(homeControllerProvider);
    setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      key: const ValueKey('student-weather'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HiCoachShape.space8,
      children: [
        Container(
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
              const HcSectionLabel('Weather report'),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: HiCoachShape.space8,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Symbols.cloud_rounded,
                      size: 20,
                      color: c.amberDeep,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      widget.weather.line,
                      style: HiCoachText.label.copyWith(color: c.ink),
                    ),
                  ),
                ],
              ),
              Text(
                widget.weather.answerByLine,
                style: HiCoachText.label.copyWith(
                  color: c.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Row(
          spacing: HiCoachShape.space8,
          children: [
            Expanded(
              flex: 10,
              child: OutlinedButton(
                onPressed: _sending ? null : () => _answer(agree: false),
                child: const Text('Say no'),
              ),
            ),
            Expanded(
              flex: 16,
              child: FilledButton(
                onPressed: _sending ? null : () => _answer(agree: true),
                child: Text(_sending ? 'Sending…' : 'Agree'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
