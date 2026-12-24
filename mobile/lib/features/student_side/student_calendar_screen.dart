import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/calendar/apple_calendar_part.dart';
import '../../core/calendar/apple_calendar_widgets.dart';
import '../../core/calendar/phone_calendar.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/whole_text.dart';
import '../calendar/calendar_controller.dart' show openGoogleProvider;
import '../calendar/calendar_models.dart' show calendarConnected;
import '../lesson/series_scope_sheet.dart' show showLessonSheet;
import 'account_models.dart';
import 'student_lesson_screen.dart' show StudentPageBand;
import 'student_page.dart';
import 'student_providers.dart';

// The student's calendar screen in the app (spec, "The student's Google
// Calendar in the app's API", piece A9, 5; "Slice 9's choices", piece 6):
// hicoach.app's Google Calendar page in the server's words, as one of its
// three parts, and on an iPhone the Apple Calendar part.

/// The student's calendar screen, from the Account tab. Google Calendar: the
/// title and intro, what happened on Google's page when Google has just sent
/// the person back ([result], `?calendar=`), then the account with
/// Disconnect, the connect button, or the lines for while connecting is
/// switched off. On an iPhone the screen is titled by the Apple part's row
/// name, Google's part shows unless connecting is switched off on the
/// server, and the Apple Calendar part always: Use Apple Calendar (iOS asks
/// once), Use this iPhone when it is on another one, iOS's refusal with Open
/// Settings, when busy times were last sent, and Turn off. A student has no
/// ticks: their default calendar's busy times are sent. One change at a
/// time: the buttons are off while one is on its way.
class StudentCalendarScreen extends ConsumerStatefulWidget {
  const StudentCalendarScreen({super.key, this.result});

  final String? result;

  @override
  ConsumerState<StudentCalendarScreen> createState() =>
      _StudentCalendarScreenState();
}

const _couldNotLoad = "Couldn't load your calendar.";

class _StudentCalendarScreenState extends ConsumerState<StudentCalendarScreen> {
  bool _busy = false;

  /// The server's refusal, said under the button that was pressed.
  String? _refusal;

  /// The server's refusal of an Apple Calendar change, said in its part.
  String? _appleRefusal;

  /// iOS's question is showing and hasn't been answered yet.
  bool _asking = false;

  /// "Apple Calendar turned off." once it is.
  String? _done;

  /// Lessons may still be in Google Calendar, in the server's words.
  String? _left;

  /// An Apple Calendar change failed other than by a refusal (the phone's
  /// storage, or the screen read again after it): the failed line with Try
  /// again.
  bool _failed = false;

  /// Back in the phone app from Google's page or the Settings app, what was
  /// read before is out of date. The address can't tell: the router ignores
  /// one that is the same as last time, as when connecting again after
  /// disconnecting.
  late final AppLifecycleListener _lifecycle;

  AsyncNotifierProvider<StudentCalendarController, StudentCalendar>
  get _provider => studentCalendarProvider(widget.result);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref
        ..invalidate(_provider)
        ..invalidate(appleAccessProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _clear() {
    _refusal = null;
    _appleRefusal = null;
    _done = null;
    _left = null;
    _failed = false;
  }

  /// [action]'s answer: a refusal shows under the button, or over the page a
  /// person who has left the screen is on.
  Future<void> _run(
    Future<void> Function(StudentCalendarController calendar) action,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _clear();
    });
    final messenger = ScaffoldMessenger.of(context);
    final calendar = ref.read(_provider.notifier);
    try {
      await keepUntilDone(context, _provider, () => action(calendar));
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      // A 401 is a sign-out the session is already acting on.
      if (e is ApiError && e.status == 401) return;
      setState(() => _refusal = refusalMessage(e));
      // Switched off meanwhile: read again, so the screen shows the "off"
      // part with its way to the lessons.
      if (e is ApiError && e.code == 'calendar_off') ref.invalidate(_provider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// An Apple Calendar change, one at a time as [_run]. The screen has been
  /// read again by the time it fails: a refusal shows the server's words in
  /// the Apple part; anything else, or a refusal whose read failed too, the
  /// failed line with Try again.
  Future<void> _runApple(
    Future<void> Function(StudentCalendarController calendar) action,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _clear();
    });
    final messenger = ScaffoldMessenger.of(context);
    final calendar = ref.read(_provider.notifier);
    try {
      await keepUntilDone(context, _provider, () => action(calendar));
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e, other: _couldNotLoad)) return;
      // A 401 is a sign-out the session is already acting on.
      if (e is ApiError && e.status == 401) return;
      // The screen read again after the change failed too: it may be out
      // of date, so it isn't shown.
      final unread = ref.read(_provider).hasError;
      setState(() {
        if (e is ApiError && !unread) {
          _appleRefusal = e.message;
        } else {
          _failed = true;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _retry() {
    setState(_clear);
    ref
      ..invalidate(_provider)
      ..invalidate(appleAccessProvider);
  }

  /// Opens Google's page: the phone's own browser, or this tab in the
  /// browser build. With Apple Calendar on, wherever it is on, it asks first
  /// (`replace_apple`).
  void _connect(StudentCalendar screen) => _run((calendar) async {
    final apple = screen.apple;
    if (apple != null &&
        apple.on &&
        !await askBeforeAppleGoes(context, apple, apple.replaceApple)) {
      return;
    }
    if (!mounted) return;
    final url = await calendar.connectUrl();
    // Google's page doesn't open over the page the person went to.
    if (!stillOpen(this)) return;
    final opened = await ref.read(openGoogleProvider)(url);
    if (!opened && mounted) {
      setState(() => _refusal = "Google's page couldn't be opened.");
    }
  });

  void _disconnect(StudentCalendar screen, CalendarConnected part) =>
      _run((calendar) async {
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
        if (!sure) return;
        final said = await calendar.disconnect();
        if (said.left) return _sayLeft(messenger, said.notice);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(said.notice)));
      });

  /// Lessons may still be in Google Calendar: said on the screen, where it can
  /// be read in peace, or over the page a person who left it is on.
  void _sayLeft(ScaffoldMessengerState messenger, String notice) {
    if (stillOpen(this)) {
      setState(() => _left = notice);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  /// "Use Apple Calendar" (or "Use this iPhone", [replace]), as
  /// [useAppleCalendar] does it.
  void _useApple(
    StudentCalendar screen,
    AppleCalendarPart apple, {
    bool replace = false,
  }) => _runApple((calendar) async {
    final messenger = ScaffoldMessenger.of(context);
    final notice = await useAppleCalendar(
      context,
      apple: apple,
      googleConnected: screen.googleConnected,
      replace: replace,
      asking: (asking) {
        if (mounted) setState(() => _asking = asking);
      },
      turnOn: calendar.useApple,
    );
    if (notice != null) _sayLeft(messenger, notice);
  });

  void _turnOffApple(AppleCalendarPart apple) => _runApple((calendar) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await askBeforeAppleGoes(
      context,
      apple,
      apple.turnOff,
      danger: true,
    )) {
      return;
    }
    await calendar.turnOffApple();
    if (stillOpen(this)) {
      setState(() => _done = apple.doneLine);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(apple.doneLine)));
    }
  });

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_provider);
    final screen = state.value;
    // Apple Calendar is offered on an iPhone only (spec, "Slice 9's
    // choices", which phones): the browser and Android show Google Calendar
    // alone, as before.
    final iphone = ref.watch(phoneCalendarProvider).available;
    final apple = iphone ? screen?.apple : null;
    final done = _done;
    return StudentBandPage(
      onRefresh: () {
        setState(_clear);
        ref.invalidate(appleAccessProvider);
        return ref.refresh(_provider.future);
      },
      band: StudentPageBand(
        when:
            apple?.rowLabel ??
            screen?.title ??
            (iphone ? 'Calendar' : 'Google Calendar'),
        // On an iPhone the intro is Google's part's own.
        about: apple == null ? screen?.intro : null,
        back: Routes.studentAccount,
      ),
      children: screen == null || _failed
          ? [
              StudentNotLoaded(
                state: _failed
                    ? AsyncError<StudentCalendar>(
                        StateError('failed'),
                        StackTrace.empty,
                      )
                    : state,
                // Names no calendar: the app can't tell which one it was.
                failed: _couldNotLoad,
                onRetry: _retry,
              ),
            ]
          : [
              if (_resultLine(screen) case final line?)
                _Note(
                  key: const ValueKey('calendar-result'),
                  text: line,
                  good: widget.result == 'connected',
                ),
              if (done != null)
                _Note(
                  key: const ValueKey('apple-done'),
                  text: done,
                  good: true,
                ),
              if (_left case final left?)
                _Note(
                  key: const ValueKey('lessons-left'),
                  text: left,
                  good: false,
                ),
              if (apple == null)
                ..._google(screen)
              else ...[
                // Google's part while Google Calendar can be used here.
                if (screen.off == null)
                  _Section(
                    label: screen.title,
                    children: [
                      Text(
                        screen.intro,
                        style: HiCoachText.bodyText.copyWith(
                          color: context.colors.ink,
                        ),
                      ),
                      ..._google(screen, apple: apple),
                    ],
                  ),
                _Section(
                  label: apple.title,
                  children: [_applePart(screen, apple)],
                ),
              ],
            ],
    );
  }

  /// The server's result line. "Connected" goes once the person disconnects
  /// here, also when the screen is read again with the same address.
  String? _resultLine(StudentCalendar screen) =>
      calendarConnected(widget.result) && screen.connected == null
      ? null
      : screen.resultLine;

  /// Google Calendar's part; [apple] is the Apple part beside it on an
  /// iPhone.
  List<Widget> _google(StudentCalendar screen, {AppleCalendarPart? apple}) => [
    if (screen.connected case final part?)
      ..._connected(screen, part)
    else if (screen.connect case final part?)
      ..._connectButton(
        screen,
        part,
        // With Apple Calendar on, its own part says so on an iPhone.
        heading: apple != null && screen.state == 'apple'
            ? null
            : screen.statusLine,
      )
    else if (screen.off case final part?)
      HcEmptyStateCard(
        title: part.line,
        text: part.nextLine,
        actionLabel: part.nextLabel,
        onAction: () => context.go(Routes.studentLessons),
      ),
  ];

  List<Widget> _connected(StudentCalendar screen, CalendarConnected part) {
    final c = context.colors;
    return [
      _Box(
        children: [
          _Heading(part.line),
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
          HcWholeWords(
            part.disconnectLine,
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          OutlinedButton(
            key: const ValueKey('calendar-disconnect'),
            onPressed: _busy ? null : () => _disconnect(screen, part),
            child: HcWholeWords(
              part.disconnectLabel,
              textAlign: TextAlign.center,
            ),
          ),
          if (_refusal case final refusal?) StudentRefusal(refusal),
        ],
      ),
    ];
  }

  List<Widget> _connectButton(
    StudentCalendar screen,
    ({String? lostLine, String button}) part, {
    required String? heading,
  }) {
    final c = context.colors;
    return [
      if (part.lostLine case final lost?)
        _Note(key: const ValueKey('calendar-lost'), text: lost, good: false),
      _Box(
        children: [
          if (heading != null)
            Semantics(
              header: true,
              child: HcWholeWords(
                heading,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
          FilledButton(
            key: const ValueKey('calendar-connect'),
            onPressed: _busy ? null : () => _connect(screen),
            child: HcWholeWords(part.button, textAlign: TextAlign.center),
          ),
          if (_refusal case final refusal?) StudentRefusal(refusal),
        ],
      ),
    ];
  }

  /// Apple Calendar, on an iPhone: every word is the server's (`apple`, and
  /// `status_line` "Apple Calendar on" while it is on here).
  Widget _applePart(StudentCalendar screen, AppleCalendarPart apple) {
    final c = context.colors;
    final access = ref.watch(appleAccessProvider).value;
    final blocked =
        access == CalendarAccess.refused || access == CalendarAccess.addOnly;
    final other = apple.otherIphone;
    return _Box(
      children: [
        if (apple.onThisIphone && screen.state == 'apple')
          _Heading(screen.statusLine, key: const ValueKey('apple-on')),
        Text(apple.line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
        if (blocked) ...[
          _Note(
            key: const ValueKey('apple-permission'),
            text: access == CalendarAccess.refused
                ? apple.refusedLine
                : apple.addOnlyLine,
            good: false,
          ),
          OutlinedButton(
            key: const ValueKey('apple-settings'),
            onPressed: () => ref.read(openAppSettingsProvider)(),
            child: Text(apple.settingsLabel),
          ),
        ],
        if (apple.onThisIphone) ...[
          if (apple.busyLine case final line?)
            Text(
              line,
              key: const ValueKey('apple-busy-line'),
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
          OutlinedButton(
            key: const ValueKey('apple-turn-off'),
            onPressed: _busy ? null : () => _turnOffApple(apple),
            child: Text(apple.turnOff.confirmLabel),
          ),
        ] else if (other != null) ...[
          Text(
            other.line,
            key: const ValueKey('apple-other-iphone'),
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          if (!blocked)
            FilledButton(
              key: const ValueKey('apple-use-here'),
              onPressed: _busy || _asking || access == null
                  ? null
                  : () => _useApple(screen, apple, replace: true),
              child: Text(other.button),
            ),
        ] else if (!blocked)
          AppleUseButton(
            label: apple.useLabel,
            asking: _asking,
            onPressed: _busy || _asking || access == null
                ? null
                : () => _useApple(screen, apple),
          ),
        Text(
          apple.changesLine,
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        if (_appleRefusal case final refusal?) StudentRefusal(refusal),
      ],
    );
  }
}

/// A part of the iPhone's screen under its name ("Google Calendar", "Apple
/// Calendar").
class _Section extends StatelessWidget {
  const _Section({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: HiCoachShape.space12,
    children: [HcSectionLabel(label), ...children],
  );
}

/// A box's heading with the Emerald tick: what is connected.
class _Heading extends StatelessWidget {
  const _Heading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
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
            child: HcWholeWords(
              text,
              style: HiCoachText.title2.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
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
/// Emerald when it went well, amber for anything to act on.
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
              child: HcWholeWords(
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
