import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/radio_row.dart';
import 'student_models.dart';
import 'student_page.dart';
import 'student_providers.dart';
import 'student_report_page.dart';

/// Reporting weather on lesson [id] (spec, "A student's weather report in the
/// app's API"), from the lesson's "Report weather": the question, what happens
/// to the charge and the credit, then, during the lesson, the times play could
/// have stopped, and the API's button. Every word is the API's. Once sent, the
/// lesson's page shows the API's notice and how the report stands.
class StudentWeatherScreen extends ConsumerStatefulWidget {
  const StudentWeatherScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<StudentWeatherScreen> createState() =>
      _StudentWeatherScreenState();
}

class _StudentWeatherScreenState extends ConsumerState<StudentWeatherScreen> {
  /// The picked time's `value`; nothing is picked at first.
  String? _picked;

  /// The report is on its way: every button is off until it lands, so a
  /// double tap sends once.
  bool _sending = false;
  String? _refusal;

  void _leave() => leaveReport(context, widget.id);

  /// The picked time, if the screen still offers it after a re-read.
  String? _live(WeatherScreen screen) =>
      screen.choices.any((c) => c.value == _picked) ? _picked : null;

  Future<void> _send(WeatherScreen screen) async {
    final picked = _live(screen);
    if (_sending || (!screen.beforeStart && picked == null)) return;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    try {
      final open = await changeLesson(
        this,
        studentLessonProvider(widget.id),
        Routes.studentLesson(widget.id),
        (lesson) => lesson.change(
          'weather',
          body: screen.beforeStart ? {} : {'stopped_at': picked},
        ),
      );
      if (open && mounted) {
        leaveSaved(context, Routes.studentLesson(widget.id));
      }
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      final code = e is ApiError ? e.code : '';
      // Not reportable any more, also a second send after one whose answer
      // was lost: the lesson shows how it stands.
      if (code == 'not_reportable') {
        return showReportedLesson(context, ref, widget.id, refusalMessage(e));
      }
      setState(() {
        _sending = false;
        _refusal = refusalMessage(e);
      });
      // A time not offered: the times are read again.
      if (code == 'invalid_time') {
        ref.invalidate(weatherScreenProvider(widget.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    listenToReport(ref, context, weatherScreenProvider(widget.id), widget.id);
    return StudentReportPage<WeatherScreen>(
      // A re-read after "invalid_time" keeps the times shown.
      state: ref.watch(weatherScreenProvider(widget.id)),
      sending: _sending,
      onBack: _leave,
      onRetry: () => ref.invalidate(weatherScreenProvider(widget.id)),
      onSend: (screen) =>
          _sending || (!screen.beforeStart && _live(screen) == null)
          ? null
          : () => _send(screen),
      below: _below,
    );
  }

  List<Widget> _below(WeatherScreen screen) => [
    if (!screen.beforeStart)
      StudentWeatherTimes(
        screen: screen,
        picked: _live(screen),
        onPick: _sending
            ? null
            : (value) => setState(() {
                _picked = value;
                _refusal = null;
              }),
      ),
    if (_refusal case final refusal?) StudentRefusal(refusal),
  ];
}

/// The times play could have stopped, for a lesson and for a group class.
class StudentWeatherTimes extends StatelessWidget {
  const StudentWeatherTimes({
    super.key,
    required this.screen,
    required this.picked,
    required this.onPick,
  });

  final WeatherScreen screen;
  final String? picked;

  /// Null while the report is on its way.
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context) => HcRadioList(
    // The page's heading asks the question.
    children: [
      for (final choice in screen.choices)
        HcRadioRow(
          label: SgFormat.wholeTimes(choice.label),
          selected: choice.value == picked,
          onTap: onPick == null ? null : () => onPick!(choice.value),
        ),
    ],
  );
}
