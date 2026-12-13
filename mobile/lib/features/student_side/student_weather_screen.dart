import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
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

  /// The server's sentence once weather can't be reported on the lesson any
  /// more (also a second send after one whose answer was lost).
  String? _closed;

  /// The refusal under the times, scrolled into view when it shows.
  final _refusalKey = GlobalKey();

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
      await ref
          .read(studentLessonProvider(widget.id).notifier)
          .change(
            'weather',
            body: screen.beforeStart ? {} : {'stopped_at': picked},
          );
      if (mounted) _leave();
    } on Object catch (e) {
      if (!mounted || (e is ApiError && e.status == 401)) return;
      if (e is ApiError && e.status == 404) {
        return leaveGoneLesson(context, e.message);
      }
      final code = e is ApiError ? e.code : '';
      setState(() {
        _sending = false;
        if (code == 'not_reportable') {
          _closed = refusalMessage(e);
        } else {
          _refusal = refusalMessage(e);
        }
      });
      if (code == 'not_reportable') {
        return refreshReportedLesson(ref, widget.id);
      }
      // A time not offered: the times are read again.
      if (code == 'invalid_time') {
        ref.invalidate(weatherScreenProvider(widget.id));
      }
      _showRefusal();
    }
  }

  /// Brings the refusal into view, at once with reduced motion.
  void _showRefusal() {
    final still = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _refusalKey.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.3,
        duration: still ? Duration.zero : const Duration(milliseconds: 250),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    listenToReport(ref, context, weatherScreenProvider(widget.id), widget.id);
    return StudentReportPage<WeatherScreen>(
      // A re-read after "invalid_time" keeps the times shown.
      state: ref.watch(weatherScreenProvider(widget.id)),
      closed: _closed,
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

  List<Widget> _below(WeatherScreen screen) {
    final live = _live(screen);
    return [
      if (!screen.beforeStart)
        HcRadioList(
          label: screen.title,
          children: [
            for (final choice in screen.choices)
              HcRadioRow(
                label: choice.label,
                selected: choice.value == live,
                onTap: _sending
                    ? null
                    : () => setState(() {
                        _picked = choice.value;
                        _refusal = null;
                      }),
              ),
          ],
        ),
      if (_refusal case final refusal?)
        KeyedSubtree(key: _refusalKey, child: StudentRefusal(refusal)),
    ];
  }
}
