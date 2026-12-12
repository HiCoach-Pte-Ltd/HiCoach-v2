import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/empty_state_card.dart';
import '../calendar/calendar_controller.dart' show openGoogleProvider;
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'account_models.dart';
import 'student_lesson_screen.dart' show StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

// "Google Calendar" in the app (spec, "The student's Google Calendar in the
// app's API"; piece A9, 5): hicoach.app's page in the server's words, as one
// of its three parts.

/// "Google Calendar", from the Account tab: the title and intro, what
/// happened on Google's page when Google has just sent the person back
/// ([result], `?calendar=`), then the account with Disconnect, the connect
/// button, or the lines for while connecting is switched off. One change at a
/// time: the buttons are off while one is on its way.
class StudentCalendarScreen extends ConsumerStatefulWidget {
  const StudentCalendarScreen({super.key, this.result});

  final String? result;

  @override
  ConsumerState<StudentCalendarScreen> createState() =>
      _StudentCalendarScreenState();
}

class _StudentCalendarScreenState extends ConsumerState<StudentCalendarScreen> {
  bool _busy = false;

  /// The server's refusal, said under the button that was pressed.
  String? _refusal;

  /// Back in the phone app from Google's page, what was read before is out
  /// of date. The address can't tell: the router ignores one that is the same
  /// as last time, as when connecting again after disconnecting.
  late final AppLifecycleListener _lifecycle;

  AsyncNotifierProvider<StudentCalendarController, StudentCalendar>
  get _provider => studentCalendarProvider(widget.result);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(_provider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    try {
      await action();
    } on Object catch (e) {
      // A 401 is a sign-out the session is already acting on.
      if (!mounted || (e is ApiError && e.status == 401)) return;
      setState(() => _refusal = refusalMessage(e));
      // Switched off meanwhile: read again, so the screen shows the "off"
      // part with its way to the lessons.
      if (e is ApiError && e.code == 'calendar_off') ref.invalidate(_provider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens Google's page: the phone's own browser, or this tab in the
  /// browser build.
  void _connect() => _run(() async {
    final url = await ref.read(_provider.notifier).connectUrl();
    final opened = await ref.read(openGoogleProvider)(url);
    if (!opened && mounted) {
      setState(() => _refusal = "Google's page couldn't be opened.");
    }
  });

  void _disconnect(StudentCalendar screen, CalendarConnected part) =>
      _run(() async {
        final messenger = ScaffoldMessenger.of(context);
        final sure =
            await showLessonSheet<bool>(
              context,
              (_) => SureSheet(
                label: part.disconnectLabel,
                title: '${part.disconnectLabel} ${screen.title}?',
                line: part.disconnectLine,
              ),
            ) ??
            false;
        if (!sure || !mounted) return;
        final notice = await ref.read(_provider.notifier).disconnect();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(notice)));
      });

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_provider);
    final screen = state.value;
    return StudentBandPage(
      onRefresh: () {
        setState(() => _refusal = null);
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(
        when: screen?.title,
        about: screen?.intro,
        back: Routes.studentAccount,
      ),
      children: screen == null
          ? [
              StudentNotLoaded(
                state: state,
                failed: "Couldn't load your Google Calendar.",
                onRetry: () => ref.invalidate(_provider),
              ),
            ]
          : [
              if (_resultLine(screen) case final line?)
                _Note(
                  key: const ValueKey('calendar-result'),
                  text: line,
                  good: widget.result == 'connected',
                ),
              if (screen.connected case final part?)
                ..._connected(screen, part)
              else if (screen.connect case final part?)
                ..._connectButton(screen, part)
              else if (screen.off case final part?)
                HcEmptyStateCard(
                  title: part.line,
                  text: part.nextLine,
                  actionLabel: part.nextLabel,
                  onAction: () => context.go(Routes.studentLessons),
                ),
            ],
    );
  }

  /// The server's result line. "Connected" goes once the person disconnects
  /// here, also when the screen is read again with the same address.
  String? _resultLine(StudentCalendar screen) =>
      widget.result == 'connected' && screen.connected == null
      ? null
      : screen.resultLine;

  List<Widget> _connected(StudentCalendar screen, CalendarConnected part) {
    final c = context.colors;
    return [
      _Box(
        children: [
          Semantics(
            header: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HiCoachShape.space8,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Symbols.check_circle_rounded,
                    size: 24,
                    color: c.emerald700,
                  ),
                ),
                Expanded(
                  child: Text(
                    part.line,
                    style: HiCoachText.title2.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
          Text(
            part.keepLine,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          Text(
            part.appleLine,
            style: HiCoachText.label.copyWith(color: c.grey),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('calendar-apple'),
              onPressed: () {
                final uri = Uri.tryParse(part.appleUrl);
                if (uri != null) ref.read(sharingProvider).open(uri);
              },
              style: TextButton.styleFrom(foregroundColor: c.emerald700),
              child: Text(part.appleLabel),
            ),
          ),
        ],
      ),
      _Box(
        children: [
          Text(
            part.disconnectLine,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          OutlinedButton(
            key: const ValueKey('calendar-disconnect'),
            onPressed: _busy ? null : () => _disconnect(screen, part),
            child: Text(part.disconnectLabel),
          ),
          if (_refusal case final refusal?) StudentRefusal(refusal),
        ],
      ),
    ];
  }

  List<Widget> _connectButton(
    StudentCalendar screen,
    ({String? lostLine, String button}) part,
  ) {
    final c = context.colors;
    return [
      if (part.lostLine case final lost?)
        _Note(key: const ValueKey('calendar-lost'), text: lost, good: false),
      _Box(
        children: [
          Semantics(
            header: true,
            child: Text(
              screen.statusLine,
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
          ),
          FilledButton(
            key: const ValueKey('calendar-connect'),
            onPressed: _busy ? null : _connect,
            child: Text(part.button),
          ),
          if (_refusal case final refusal?) StudentRefusal(refusal),
        ],
      ),
    ];
  }
}

/// A Paper box with a line edge, as hicoach.app's page draws each part.
class _Box extends StatelessWidget {
  const _Box({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space16),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space12,
        children: children,
      ),
    );
  }
}

/// A line from the server about the calendar, read out as it appears:
/// Emerald when connecting went well, amber for anything to act on.
class _Note extends StatelessWidget {
  const _Note({super.key, required this.text, required this.good});

  final String text;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = good ? c.emerald800 : c.amberDeep;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: good ? c.emerald50 : c.amberSoft,
          border: Border.all(color: good ? c.emerald600 : c.amber),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: HiCoachShape.space8,
          children: [
            ExcludeSemantics(
              child: Icon(
                good ? Symbols.check_circle_rounded : Symbols.error_rounded,
                size: 20,
                color: ink,
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: HiCoachText.labelStrong.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
