import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/radio_row.dart';
import 'student_models.dart';
import 'student_move_screen.dart' show MoveFooter;
import 'student_page.dart';
import 'student_providers.dart';

/// The way back when the screen couldn't be read, so the server sent no
/// `back_label`. The same words the server uses.
const _backToLesson = 'Back to the lesson';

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

  void _leave() => context.canPop()
      ? context.pop()
      : context.go(Routes.studentLesson(widget.id));

  /// The picked time, if the screen still offers it after a re-read.
  String? _live(WeatherScreen screen) =>
      screen.choices.any((c) => c.value == _picked) ? _picked : null;

  /// Weather can't be reported now: the lesson, Home and Lessons are read
  /// again, so going back shows how the lesson stands.
  void _refreshLesson() => ref
    ..invalidate(studentLessonProvider(widget.id))
    ..invalidate(studentHomeProvider)
    ..invalidate(comingUpProvider);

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
      if (code == 'not_reportable') return _refreshLesson();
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
    final c = context.colors;
    ref.listen(weatherScreenProvider(widget.id), (_, next) {
      switch (next.error) {
        case ApiError(status: 404, :final message):
          leaveGoneLesson(context, message);
        case ApiError(code: 'not_reportable'):
          _refreshLesson();
      }
    });
    final state = ref.watch(weatherScreenProvider(widget.id));
    final error = state.error;
    final closed =
        _closed ??
        (error is ApiError && error.code == 'not_reportable'
            ? error.message
            : null);
    // A re-read after "invalid_time" keeps the times shown.
    final screen = state.hasError ? null : state.value;
    final live = screen == null ? null : _live(screen);
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        children: [
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: lightStatusBar,
            child: Container(
              height: MediaQuery.paddingOf(context).top,
              color: c.ink,
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              // The band scrolls away with the rest, so large text keeps
              // room for the times.
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  // Once it can't be reported the question is gone: the same
                  // screen whether that was said on opening or on sending.
                  _Band(screen: closed == null ? screen : null, onBack: _leave),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HiCoachShape.space20,
                      HiCoachShape.space16,
                      HiCoachShape.space20,
                      HiCoachShape.space32,
                    ),
                    child: closed != null
                        ? Semantics(
                            liveRegion: true,
                            child: Text(
                              closed,
                              style: HiCoachText.bodyStrong.copyWith(
                                color: c.ink,
                              ),
                            ),
                          )
                        : screen == null
                        ? StudentNotLoaded(
                            state: state,
                            failed: refusalMessage(error ?? ''),
                            onRetry: () => ref.invalidate(
                              weatherScreenProvider(widget.id),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: HiCoachShape.space20,
                            children: _body(context, screen, live),
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (closed != null)
            MoveFooter(
              keepLabel: screen?.backLabel ?? _backToLesson,
              button: null,
              onKeep: _leave,
              onSend: null,
            )
          else if (screen != null)
            MoveFooter(
              keepLabel: screen.backLabel,
              button: screen.button,
              onKeep: _sending ? null : _leave,
              onSend: _sending || (!screen.beforeStart && live == null)
                  ? null
                  : () => _send(screen),
            ),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context, WeatherScreen screen, String? live) {
    final c = context.colors;
    return [
      for (final line in screen.introLines)
        Text(line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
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

/// The dark top: Back, the question and the lesson's time, then the coach,
/// what the lesson is and whose it is. Before the screen has loaded only Back.
class _Band extends StatelessWidget {
  const _Band({required this.screen, required this.onBack});

  final WeatherScreen? screen;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final screen = this.screen;
    return HcInkBand(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space20,
        HiCoachShape.space12,
        HiCoachShape.space20,
        HiCoachShape.space20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          Transform.translate(
            offset: const Offset(-HiCoachShape.space12, 0),
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: Icon(Symbols.chevron_left_rounded, color: c.paper),
            ),
          ),
          if (screen != null) ...[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    screen.title,
                    style: HiCoachText.title2.copyWith(color: c.paper),
                  ),
                ),
                Text(
                  screen.when,
                  style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: HiCoachShape.space4),
              child: Row(
                spacing: HiCoachShape.space12,
                children: [
                  HcAvatar(
                    name: screen.coachName,
                    photoUrl: screen.coachPhotoUrl,
                    onDark: true,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          screen.coachName,
                          style: HiCoachText.bodyStrong.copyWith(
                            color: c.paper,
                          ),
                        ),
                        for (final line in [screen.about, screen.who])
                          Text(
                            line,
                            style: HiCoachText.label.copyWith(
                              color: c.greyOnDark,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
