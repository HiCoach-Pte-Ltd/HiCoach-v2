import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/push/push_devices.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/section_label.dart';

/// The coach's daily briefing switch (`GET /api/v1/me/notifications`).
class NotificationSettings {
  const NotificationSettings({
    required this.coach,
    required this.dailyBriefing,
  });

  factory NotificationSettings.fromJson(Map<String, dynamic> json) =>
      NotificationSettings(
        coach: json['coach'] as bool,
        dailyBriefing: json['daily_briefing'] as bool? ?? false,
      );

  /// A coach with a profile: only they have a daily briefing.
  final bool coach;
  final bool dailyBriefing;
}

final notificationSettingsProvider =
    AsyncNotifierProvider.autoDispose<
      NotificationSettingsController,
      NotificationSettings
    >(
      NotificationSettingsController.new,
      // A failure shows Try again rather than retrying unseen.
      retry: (_, _) => null,
    );

class NotificationSettingsController
    extends AsyncNotifier<NotificationSettings> {
  @override
  Future<NotificationSettings> build() async => NotificationSettings.fromJson(
    await ref.watch(apiClientProvider).get('/api/v1/me/notifications'),
  );

  /// Turns the daily briefing on or off. Throws ApiError when it fails; the
  /// saved switch stays as it was.
  Future<void> setBriefing(bool on) async {
    final json = await ref
        .read(apiClientProvider)
        .patch('/api/v1/me/notifications', body: {'daily_briefing': on});
    final saved = NotificationSettings.fromJson(json);
    if (ref.mounted) state = AsyncData(saved);
  }
}

/// What this phone allows, read again each time the app comes back to the
/// front (from the phone's settings, say). Null on a build without push.
final phoneNoticesProvider = FutureProvider.autoDispose<PhoneNotices?>(
  retry: (_, _) => null,
  (ref) => ref.read(pushDevicesProvider).read(),
);

/// "Notifications" (spec, "Slice 8's choices", the settings screen): opened
/// from the coach's "Your profile and settings" and the student's Account
/// tab. It shows whether this phone shows notifications, with a way to turn
/// them on; for a coach, whether the alarm can show and the "Daily briefing
/// at 8 pm" switch, the only notice anyone can turn off. In the browser it
/// says notices come through the phone app, as the web app has neither
/// push nor the daily briefing.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({
    super.key,
    required this.side,
    required this.back,
  });

  final Side side;

  /// Where Back goes when there is nothing to pop.
  final String back;

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from the phone's settings: read what the phone allows again.
    // (AppFrame tells the server at the same moment, PushDevices.tell.)
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(phoneNoticesProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final web = ref.watch(isWebProvider);
    final coach = widget.side == Side.coach;
    void leave() => context.canPop() ? context.pop() : context.go(widget.back);
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                HiCoachShape.space4,
                HiCoachShape.space8,
                0,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: leave,
                  icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space32,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Notifications',
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  const SizedBox(height: HiCoachShape.space24),
                  if (web)
                    Text(
                      'Notifications come through the HiCoach app on your '
                      'phone. Open this screen in the app to check them.',
                      key: const ValueKey('notifications-web'),
                      style: HiCoachText.bodyText.copyWith(color: c.ink),
                    )
                  else ...[
                    _ThisPhone(coachSide: coach),
                    if (coach) const _Briefing(),
                  ],
                  const SizedBox(height: HiCoachShape.space24),
                  Text(
                    coach
                        ? 'Notifications about anything waiting for your '
                              "answer can't be turned off."
                        : 'Lesson reminders, and notifications about anything '
                              "waiting for your answer, can't be turned off.",
                    key: const ValueKey('notifications-always'),
                    style: HiCoachText.label.copyWith(color: c.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether this phone shows notifications and, for a coach, the alarm, each
/// with a button to the phone's question or settings when it doesn't.
class _ThisPhone extends ConsumerStatefulWidget {
  const _ThisPhone({required this.coachSide});

  /// On the coach side; the alarm row also needs the server to say this
  /// login is a coach with a profile.
  final bool coachSide;

  @override
  ConsumerState<_ThisPhone> createState() => _ThisPhoneState();
}

class _ThisPhoneState extends ConsumerState<_ThisPhone> {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(phoneNoticesProvider);
    final phone = state.value;
    if (phone == null && state.hasError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          const HcSectionLabel('This phone'),
          Text(
            "Couldn't read this phone's notification settings.",
            key: const ValueKey('phone-failed'),
            style: HiCoachText.bodyStrong.copyWith(color: c.ink),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const ValueKey('phone-try-again'),
              onPressed: () => ref.invalidate(phoneNoticesProvider),
              child: const Text('Try again'),
            ),
          ),
          const SizedBox(height: HiCoachShape.space16),
        ],
      );
    }
    // shortcut: a phone build without the Firebase settings (development)
    // shows no "This phone" part; every store build has them.
    if (phone == null) return const SizedBox.shrink();
    // Before the server answers, and for a coach login with no profile, no
    // alarm row.
    final coach =
        widget.coachSide &&
        (ref.watch(notificationSettingsProvider).value?.coach ?? false);
    final devices = ref.read(pushDevicesProvider);
    final allows = phone.allows;
    final android = phone.platform == 'android';
    // The phone's question answers without the app leaving the front, so
    // read again after any button too; the screen may be gone by then.
    void readAgain() {
      if (mounted) ref.invalidate(phoneNoticesProvider);
    }

    final String? line;
    final String? button;
    final Future<void> Function()? action;
    if (!allows.notifications) {
      line =
          'Turn them on to hear about your lessons, even with the app '
          'closed.';
      // Before the phone has asked its own question, its settings have no
      // notifications page yet, so the question comes first.
      button = allows.asked ? 'Open settings' : 'Turn on notifications';
      action = allows.asked ? devices.openNotificationSettings : devices.ask;
    } else if (coach && !allows.alarm) {
      line = android
          ? 'Allow full-screen notifications so a new lesson request can '
                'open over the lock screen, as an alarm does.'
          : 'Allow time-sensitive notifications so a new lesson request '
                'gets through Focus.';
      button = 'Open settings';
      action = android
          ? devices.askFullScreen
          : devices.openNotificationSettings;
    } else {
      line = null;
      button = null;
      action = null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HcSectionLabel('This phone'),
        const SizedBox(height: HiCoachShape.space8),
        HcList(
          children: [
            HcListRow(
              key: const ValueKey('phone-notifications'),
              icon: Symbols.notifications_rounded,
              title: 'Notifications',
              sub: allows.notifications ? 'On' : 'Off',
            ),
            if (coach)
              HcListRow(
                key: const ValueKey('phone-alarm'),
                icon: Symbols.alarm_rounded,
                title: 'Alarm for lesson requests',
                sub: !allows.notifications
                    ? 'Needs notifications on'
                    : allows.alarm
                    ? android
                          ? 'Opens over the lock screen'
                          : 'Gets through Focus'
                    : android
                    ? 'Comes as an ordinary notification'
                    : 'Stopped by Focus',
              ),
          ],
        ),
        if (line != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          Text(line, style: HiCoachText.label.copyWith(color: c.grey)),
          const SizedBox(height: HiCoachShape.space12),
          FilledButton(
            key: const ValueKey('phone-settings'),
            onPressed: () async {
              await action!();
              readAgain();
            },
            child: Text(button!),
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
      ],
    );
  }
}

/// The "Daily briefing at 8 pm" switch, saved as soon as it is switched. It
/// moves at once; a save that fails puts it back and says why.
class _Briefing extends ConsumerStatefulWidget {
  const _Briefing();

  @override
  ConsumerState<_Briefing> createState() => _BriefingState();
}

class _BriefingState extends ConsumerState<_Briefing> {
  /// The value shown while a save is on its way.
  bool? _sending;
  String? _error;

  Future<void> _switch(bool on) async {
    setState(() {
      _sending = on;
      _error = null;
    });
    try {
      await ref.read(notificationSettingsProvider.notifier).setBriefing(on);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) {
        setState(
          () => _error = "Couldn't save. Check your connection and try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = ref.watch(notificationSettingsProvider);
    final settings = state.value;
    if (settings == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          const HcSectionLabel('Daily briefing'),
          if (state.hasError) ...[
            Text(
              "Couldn't load your notification settings.",
              key: const ValueKey('briefing-failed'),
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => ref.invalidate(notificationSettingsProvider),
                child: const Text('Try again'),
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: HiCoachShape.space24,
              ),
              child: Center(
                child: CircularProgressIndicator(color: c.emerald500),
              ),
            ),
        ],
      );
    }
    if (!settings.coach) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HcSectionLabel('Daily briefing'),
        const SizedBox(height: HiCoachShape.space8),
        HcList(
          children: [
            // Its own Material: a ListTile can't draw its ink through the
            // list's coloured box.
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const ValueKey('briefing-switch'),
                value: _sending ?? settings.dailyBriefing,
                onChanged: _sending == null ? _switch : null,
                title: Text(
                  'Daily briefing at 8 pm',
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                subtitle: Text(
                  _error ??
                      "Tomorrow's lessons and group classes, the evening "
                          'before.',
                  key: const ValueKey('briefing-line'),
                  style: HiCoachText.label.copyWith(
                    color: _error == null ? c.grey : c.danger,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
