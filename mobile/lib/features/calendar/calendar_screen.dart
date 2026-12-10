import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/section_label.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import 'calendar_controller.dart';
import 'calendar_models.dart';

/// Settings' Google Calendar (spec, "Google Calendar sync", 9 Dec 2026):
/// connecting it, the calendars whose busy times block lesson times, and
/// disconnecting. [result] is what happened on Google's page, when Google has
/// just sent the coach back here.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.result});

  final String? result;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (widget.result != null && ref.read(calendarProvider.exists)) {
      _readAgain();
    }
  }

  @override
  void didUpdateWidget(CalendarScreen old) {
    super.didUpdateWidget(old);
    // Also when the result is the same word as last time: connecting again
    // after disconnecting.
    if (widget.result != null) _readAgain();
  }

  /// Back from Google in the phone app, what was read before the coach left
  /// is out of date. (In the browser the page loads afresh.)
  void _readAgain() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) ref.invalidate(calendarProvider);
  });

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await action();
    } on ApiError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() => _run(() async {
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(calendarProvider);
    final page = state.value;
    final result = calendarResultLine(widget.result);
    final problem = _problem;
    return SettingsPage(
      title: 'Google Calendar',
      line:
          'Times you’re busy in Google Calendar can’t be booked. HiCoach '
          'only sees that you’re busy, never what your events are.',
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
        if (page == null)
          state.hasError
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: HiCoachShape.space8,
                  children: [
                    Text(
                      'Couldn’t load your calendar.',
                      style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                    ),
                    OutlinedButton(
                      onPressed: () => ref.invalidate(calendarProvider),
                      child: const Text('Try again'),
                    ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: HiCoachShape.space24,
                  ),
                  child: Center(
                    child: CircularProgressIndicator(color: c.emerald500),
                  ),
                )
        else if (!page.connected)
          ..._notConnected(page)
        else
          ..._connected(page),
      ],
    );
  }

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
        onPressed: _busy ? null : _connect,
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
            onPressed: _busy ? null : _connect,
            child: const Text('Connect again'),
          ),
        const SizedBox(height: HiCoachShape.space24),
      ] else ...[
        const HcSectionLabel('Calendars that block lesson times'),
        const SizedBox(height: HiCoachShape.space8),
        HcList(
          children: [
            for (final calendar in page.calendars)
              Semantics(
                checked: calendar.blocks,
                child: HcListRow(
                  key: ValueKey('calendar-${calendar.id}'),
                  icon: Symbols.calendar_today_rounded,
                  title: calendar.name,
                  sub: calendar.main ? 'Your main calendar' : null,
                  onTap: _busy ? null : () => _toggle(page, calendar),
                  trailing: ExcludeSemantics(
                    child: Checkbox(
                      value: calendar.blocks,
                      onChanged: _busy ? null : (_) => _toggle(page, calendar),
                    ),
                  ),
                ),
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
}

/// Google's page where an iPhone's own Calendar app is told which Google
/// calendars to show.
final appleSync = Uri.parse('https://calendar.google.com/calendar/syncselect');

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
