import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/calendar/phone_calendar.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/section_label.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;
import '../settings/rates_screen.dart' show SettingsPage;
import 'calendar_controller.dart';
import 'calendar_models.dart';

/// Settings' calendar screen (spec, "Google Calendar sync", 9 Dec 2026, and
/// "Slice 9's choices"): Google Calendar, connecting it, the calendars whose
/// busy times block lesson times, and disconnecting; on an iPhone also Apple
/// Calendar, turning it on, the phone's calendars that block lesson times
/// (ticked on the phone), and turning it off. [result] is what happened on
/// Google's page, when Google has just sent the coach back here.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.result});

  final String? result;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  bool _busy = false;
  String? _problem;

  /// iOS's question is showing and hasn't been answered yet.
  bool _asking = false;

  /// "Apple Calendar turned off." once it is.
  String? _done;

  /// Something other than a refusal went wrong (the phone's storage, or the
  /// screen read again after a change): the failed line with Try again.
  bool _failed = false;

  /// Back in the phone app from Google's page or the Settings app, what was
  /// read before the coach left is out of date. The address can't tell: the
  /// router ignores one that is the same as last time, as when connecting
  /// again after disconnecting.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref
        ..invalidate(calendarProvider)
        ..invalidate(appleAccessProvider)
        ..invalidate(appleTicksProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// One action at a time: [_busy] is set before anything is awaited, so a
  /// second tap while the first is on its way does nothing. A refusal shows
  /// the server's words; anything else the failed line.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
      _done = null;
      _failed = false;
    });
    try {
      await action();
    } on ApiError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    ref
      ..invalidate(calendarProvider)
      ..invalidate(appleAccessProvider)
      ..invalidate(appleTicksProvider);
  }

  /// Asks first in a sheet with [words]; true once the coach agrees.
  Future<bool> _askFirst(
    CalendarSheetWords words, {
    bool danger = false,
  }) async =>
      await showLessonSheet<bool>(
        context,
        (_) => _AskSheet(words: words, danger: danger),
      ) ==
      true;

  Future<void> _connect(CalendarPage page) => _run(() async {
    final apple = page.apple;
    if (apple != null && apple.on && !await _askFirst(apple.replaceApple)) {
      return;
    }
    if (!mounted) return;
    final url = await ref.read(calendarProvider.notifier).connectUrl();
    final opened = await ref.read(openGoogleProvider)(url);
    if (!opened && mounted) {
      setState(() => _problem = 'Google’s page couldn’t be opened.');
    }
  });

  Future<void> _toggle(CalendarPage page, GoogleCalendarInfo calendar) {
    final ids = page.blockingIds;
    final next = calendar.blocks
        ? ids.where((id) => id != calendar.id).toList()
        : [...ids, calendar.id];
    return _run(() => ref.read(calendarProvider.notifier).setBlocking(next));
  }

  Future<void> _disconnect() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Disconnect Google Calendar?'),
        content: const Text(
          'Times you’re busy in it stop blocking lesson times. You can '
          'connect again any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            key: const ValueKey('calendar-disconnect-sure'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(() => ref.read(calendarProvider.notifier).disconnect());
  }

  /// "Use Apple Calendar" (or "Use this iPhone", [replace]): asks first when
  /// Google Calendar is connected, then iOS's question when iOS hasn't asked
  /// yet, and turns it on with full access only.
  Future<void> _useApple(CalendarPage page, {bool replace = false}) => _run(
    () async {
      final apple = page.apple!;
      var replacing = replace;
      if (page.connected && !replacing) {
        if (!await _askFirst(apple.replaceGoogle)) return;
        replacing = true;
      }
      final phone = ref.read(phoneCalendarProvider);
      var access = await phone.access();
      if (access == CalendarAccess.notAsked) {
        if (mounted) setState(() => _asking = true);
        try {
          access = await phone.ask();
        } finally {
          if (mounted) setState(() => _asking = false);
        }
      }
      ref.invalidate(appleAccessProvider);
      // Refused or "Add events only": the part says so, with Open Settings.
      if (access != CalendarAccess.full || !mounted) return;
      try {
        await ref.read(calendarProvider.notifier).useApple(replace: replacing);
      } finally {
        ref.invalidate(appleTicksProvider);
      }
    },
  );

  Future<void> _turnOffApple(AppleCalendarPart apple) => _run(() async {
    if (!await _askFirst(apple.turnOff, danger: true) || !mounted) return;
    try {
      await ref.read(calendarProvider.notifier).turnOffApple();
    } finally {
      ref.invalidate(appleTicksProvider);
    }
    if (mounted) setState(() => _done = apple.doneLine);
  });

  Future<void> _tick(Set<String> ticked, String id) => _run(() async {
    final next = ticked.contains(id)
        ? ({...ticked}..remove(id))
        : {...ticked, id};
    try {
      await ref.read(calendarProvider.notifier).chooseApple(next);
    } finally {
      ref.invalidate(appleTicksProvider);
    }
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(calendarProvider);
    final page = state.value;
    // Apple Calendar is offered on an iPhone only (spec, "Slice 9's choices",
    // which phones): the browser and Android show Google Calendar alone.
    final iphone = ref.watch(phoneCalendarProvider).available;
    final apple = iphone ? page?.apple : null;
    // "Connected" goes once the coach disconnects.
    final result = widget.result == 'connected' && page?.connected == false
        ? null
        : calendarResultLine(widget.result);
    final problem = _problem;
    final done = _done;
    return SettingsPage(
      // On an iPhone the server's row name; until it has answered, the
      // same word.
      title: iphone ? apple?.rowLabel ?? 'Calendar' : 'Google Calendar',
      line: iphone ? null : _googleLine,
      children: [
        if (result != null) ...[
          _Notice(
            key: const ValueKey('calendar-result'),
            text: result,
            good: widget.result == 'connected',
          ),
          const SizedBox(height: HiCoachShape.space16),
        ],
        if (problem != null) ...[
          _Notice(text: problem, good: false),
          const SizedBox(height: HiCoachShape.space16),
        ],
        if (done != null) ...[
          _Notice(key: const ValueKey('apple-done'), text: done, good: true),
          const SizedBox(height: HiCoachShape.space16),
        ],
        if (_failed || state.hasError)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HiCoachShape.space8,
            children: [
              Text(
                'Couldn’t load your calendar.',
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
              OutlinedButton(
                key: const ValueKey('calendar-retry'),
                onPressed: _retry,
                child: const Text('Try again'),
              ),
            ],
          )
        else if (page == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: HiCoachShape.space24),
            child: Center(
              child: CircularProgressIndicator(color: c.emerald500),
            ),
          )
        else ...[
          if (!iphone || page.shown) ...[
            if (iphone) ...[
              const HcSectionLabel('Google Calendar'),
              const SizedBox(height: HiCoachShape.space8),
              Text(
                _googleLine,
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
              const SizedBox(height: HiCoachShape.space16),
            ],
            if (!page.connected)
              ..._notConnected(page)
            else
              ..._connected(page),
          ],
          if (apple != null) ...[
            if (page.shown) const SizedBox(height: HiCoachShape.space32),
            ..._applePart(page, apple),
          ],
        ],
      ],
    );
  }

  static const _googleLine =
      'Times you’re busy in Google Calendar can’t be booked. HiCoach '
      'only sees that you’re busy, never what your events are.';

  List<Widget> _notConnected(CalendarPage page) {
    final c = context.colors;
    if (!page.available) {
      return [
        Text(
          'Google Calendar can’t be connected here yet.',
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
      ];
    }
    return [
      FilledButton(
        key: const ValueKey('calendar-connect'),
        onPressed: _busy ? null : () => _connect(page),
        child: const Text('Connect Google Calendar'),
      ),
      const SizedBox(height: HiCoachShape.space8),
      Text(
        'Google asks you to allow HiCoach. Leave every box ticked.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
    ];
  }

  List<Widget> _connected(CalendarPage page) {
    final c = context.colors;
    return [
      Text(
        'Connected as ${page.googleAccount}',
        key: const ValueKey('calendar-account'),
        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
      ),
      const SizedBox(height: HiCoachShape.space16),
      if (page.accessLost) ...[
        const _Notice(
          key: ValueKey('calendar-access-lost'),
          text:
              'Google stopped HiCoach’s access, so busy times no longer '
              'block lesson times. Connect again to fix it.',
          good: false,
        ),
        const SizedBox(height: HiCoachShape.space12),
        if (page.available)
          FilledButton(
            key: const ValueKey('calendar-connect'),
            onPressed: _busy ? null : () => _connect(page),
            child: const Text('Connect again'),
          ),
        const SizedBox(height: HiCoachShape.space24),
      ] else ...[
        const HcSectionLabel('Calendars that block lesson times'),
        const SizedBox(height: HiCoachShape.space8),
        HcList(
          children: [
            for (final calendar in page.calendars)
              _TickRow(
                key: ValueKey('calendar-${calendar.id}'),
                title: calendar.name,
                sub: calendar.main ? 'Your main calendar' : null,
                ticked: calendar.blocks,
                onTap: _busy ? null : () => _toggle(page, calendar),
              ),
          ],
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(
          'Busy times are checked every 15 minutes.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        if (page.lessonsWritten) ...[
          const SizedBox(height: HiCoachShape.space24),
          const HcSectionLabel('Your lessons'),
          const SizedBox(height: HiCoachShape.space8),
          Text(
            'Your lessons and group classes go into a calendar called '
            'HiCoach in your Google Calendar. Move or cancel them here in '
            'HiCoach: a lesson deleted or moved there is put back.',
            style: HiCoachText.bodyText.copyWith(color: c.ink),
          ),
          const SizedBox(height: HiCoachShape.space8),
          Text(
            'Using Apple’s Calendar app on an iPhone? Switch the HiCoach '
            'calendar on once, on Google’s page.',
            style: HiCoachText.bodyText.copyWith(color: c.grey),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('calendar-apple'),
              onPressed: () => ref.read(sharingProvider).open(appleSync),
              child: const Text('Open Google’s page'),
            ),
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
      ],
      OutlinedButton(
        key: const ValueKey('calendar-disconnect'),
        onPressed: _busy ? null : _disconnect,
        child: const Text('Disconnect'),
      ),
    ];
  }

  /// Apple Calendar, on an iPhone: every word is the server's (`apple`).
  List<Widget> _applePart(CalendarPage page, AppleCalendarPart apple) {
    final c = context.colors;
    final access = ref.watch(appleAccessProvider).value;
    final blocked =
        access == CalendarAccess.refused || access == CalendarAccess.addOnly;
    final other = apple.otherIphone;
    return [
      HcSectionLabel(apple.title),
      const SizedBox(height: HiCoachShape.space8),
      Text(apple.line, style: HiCoachText.bodyText.copyWith(color: c.ink)),
      const SizedBox(height: HiCoachShape.space16),
      if (blocked) ...[
        _Notice(
          key: const ValueKey('apple-permission'),
          text: access == CalendarAccess.refused
              ? apple.refusedLine
              : apple.addOnlyLine,
          good: false,
        ),
        const SizedBox(height: HiCoachShape.space8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const ValueKey('apple-settings'),
            onPressed: () => ref.read(openAppSettingsProvider)(),
            child: Text(apple.settingsLabel),
          ),
        ),
        const SizedBox(height: HiCoachShape.space16),
      ],
      if (apple.onThisIphone) ...[
        if (access == CalendarAccess.full) ..._appleTicks(apple),
        if (apple.busyLine case final line?) ...[
          Text(
            line,
            key: const ValueKey('apple-busy-line'),
            style: HiCoachText.caption.copyWith(color: c.grey),
          ),
          const SizedBox(height: HiCoachShape.space16),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const ValueKey('apple-turn-off'),
            onPressed: _busy ? null : () => _turnOffApple(apple),
            child: Text(apple.turnOff.confirmLabel),
          ),
        ),
      ] else if (other != null) ...[
        Text(
          other.line,
          key: const ValueKey('apple-other-iphone'),
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        if (!blocked) ...[
          const SizedBox(height: HiCoachShape.space12),
          FilledButton(
            key: const ValueKey('apple-use-here'),
            onPressed: _busy || _asking || access == null
                ? null
                : () => _useApple(page, replace: true),
            child: Text(other.button),
          ),
        ],
      ] else if (!blocked)
        _UseButton(
          label: apple.useLabel,
          asking: _asking,
          onPressed: _busy || _asking || access == null
              ? null
              : () => _useApple(page),
        ),
      const SizedBox(height: HiCoachShape.space8),
      Text(
        apple.changesLine,
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
    ];
  }

  /// The phone's calendars, without HiCoach's, the ticked ones blocking
  /// lesson times (spec, "Slice 9's choices", which calendars).
  List<Widget> _appleTicks(AppleCalendarPart apple) {
    final ticks = ref.watch(appleTicksProvider).value;
    final label = apple.blocksLabel;
    if (ticks == null || label == null) return const [];
    final (calendars, ticked) = ticks;
    if (calendars.isEmpty) return const [];
    return [
      HcSectionLabel(label),
      const SizedBox(height: HiCoachShape.space8),
      HcList(
        children: [
          for (final calendar in calendars)
            _TickRow(
              key: ValueKey('apple-calendar-${calendar.id}'),
              title: calendar.title,
              ticked: ticked.contains(calendar.id),
              onTap: _busy ? null : () => _tick(ticked, calendar.id),
            ),
        ],
      ),
      const SizedBox(height: HiCoachShape.space16),
    ];
  }
}

/// Google's page where an iPhone's own Calendar app is told which Google
/// calendars to show.
final appleSync = Uri.parse('https://calendar.google.com/calendar/syncselect');

/// A calendar whose busy times can block lesson times, with its tick.
class _TickRow extends StatelessWidget {
  const _TickRow({
    super.key,
    required this.title,
    this.sub,
    required this.ticked,
    required this.onTap,
  });

  final String title;
  final String? sub;
  final bool ticked;
  final VoidCallback? onTap;

  /// One node for a screen reader: the calendar's name, its tick and the tap.
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      checked: ticked,
      child: HcListRow(
        icon: Symbols.calendar_today_rounded,
        title: title,
        sub: sub,
        onTap: onTap,
        trailing: ExcludeSemantics(
          child: Checkbox(
            value: ticked,
            onChanged: onTap == null ? null : (_) => onTap!(),
          ),
        ),
      ),
    ),
  );
}

/// "Use Apple Calendar"; while iOS's question shows, it waits, with a
/// spinner in place of its icon.
class _UseButton extends StatelessWidget {
  const _UseButton({
    required this.label,
    required this.asking,
    required this.onPressed,
  });

  final String label;
  final bool asking;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton.icon(
      key: const ValueKey('apple-use'),
      onPressed: onPressed,
      icon: asking
          ? SizedBox.square(
              key: const ValueKey('apple-asking'),
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.grey),
            )
          : const Icon(Symbols.event_available_rounded, size: 20),
      label: Text(label),
    );
  }
}

/// A sheet that asks first: the server's title, line and two buttons. The
/// confirming one is red when it takes something away ([danger]).
class _AskSheet extends StatelessWidget {
  const _AskSheet({required this.words, required this.danger});

  final CalendarSheetWords words;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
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
                words.title,
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              words.line,
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
            FilledButton(
              key: const ValueKey('calendar-sheet-confirm'),
              style: danger
                  ? FilledButton.styleFrom(
                      backgroundColor: c.danger,
                      foregroundColor: c.paper,
                    )
                  : null,
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(words.confirmLabel),
            ),
            TextButton(
              key: const ValueKey('calendar-sheet-keep'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                words.keepLabel,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A line about what just happened: Emerald 50 when it went well.
class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, required this.good});

  final String text;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(HiCoachShape.space16),
        decoration: BoxDecoration(
          color: good ? c.emerald50 : c.amberSoft,
          borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
        ),
        child: Text(text, style: HiCoachText.bodyText.copyWith(color: c.ink)),
      ),
    );
  }
}
