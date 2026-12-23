import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/push/push_devices.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/whole_text.dart';

/// The coach's two switches (`GET /api/v1/me/notifications`): the daily
/// briefing and the notice of a new review.
class NotificationSettings {
  const NotificationSettings({
    required this.coach,
    required this.dailyBriefing,
    this.reviewNotices,
  });

  factory NotificationSettings.fromJson(Map<String, dynamic> json) =>
      NotificationSettings(
        coach: json['coach'] as bool,
        dailyBriefing: json['daily_briefing'] as bool? ?? false,
        reviewNotices: json['review_notices'] as bool?,
      );

  /// A coach with a profile: only they have these switches.
  final bool coach;
  final bool dailyBriefing;

  /// Null from a server older than slice 11's piece 4: no switch shows.
  final bool? reviewNotices;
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
  Future<void> setBriefing(bool on) => _set('daily_briefing', on);

  /// Turns the notice of a new review on or off, as [setBriefing].
  Future<void> setReviewNotices(bool on) => _set('review_notices', on);

  Future<void> _set(String name, bool on) async {
    final json = await ref
        .read(apiClientProvider)
        .patch('/api/v1/me/notifications', body: {name: on});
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
/// them on; for a coach, whether the alarm can show, the "Daily briefing at
/// 8 pm" switch and the "New reviews" switch, the only notices anyone can
/// turn off. In the browser it says notices come through the phone app, as
/// the web app has neither push nor the daily briefing, and a coach has the
/// "New reviews" switch there too.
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
              child: HcPageList(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space32,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: HcWholeWords(
                      'Notifications',
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  const SizedBox(height: HiCoachShape.space24),
                  if (web) ...[
                    Text(
                      'Notifications come through the HiCoach app on your '
                      'phone. Open this screen in the app to check them.',
                      key: const ValueKey('notifications-web'),
                      style: HiCoachText.bodyText.copyWith(color: c.ink),
                    ),
                    if (coach) ...[
                      const SizedBox(height: HiCoachShape.space24),
                      const _Switches(briefing: false),
                    ],
                  ] else ...[
                    _ThisPhone(coachSide: coach),
                    if (coach) const _Switches(briefing: true),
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

/// The coach's switches: "Daily briefing at 8 pm" ([briefing]: on a phone
/// only, as the web app has no briefing) and, under it, "New reviews", which
/// also stops the notice in the list of notices, so the browser has it too.
class _Switches extends ConsumerWidget {
  const _Switches({required this.briefing});

  final bool briefing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(notificationSettingsProvider);
    final settings = state.value;
    final controller = ref.read(notificationSettingsProvider.notifier);
    if (settings == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          HcSectionLabel(briefing ? 'Daily briefing' : 'Reviews'),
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
                child: CircularProgressIndicator(color: c.emerald700),
              ),
            ),
        ],
      );
    }
    if (!settings.coach) return const SizedBox.shrink();
    final reviews = settings.reviewNotices;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (briefing)
          _Switch(
            key: const ValueKey('briefing'),
            section: 'Daily briefing',
            switchKey: 'briefing',
            title: 'Daily briefing at 8 pm',
            line:
                "Tomorrow's lessons and group classes, the evening "
                'before.',
            value: settings.dailyBriefing,
            save: controller.setBriefing,
          ),
        if (briefing && reviews != null)
          const SizedBox(height: HiCoachShape.space24),
        // The words are the app's, as the briefing's are: the endpoint
        // sends none (Recommended: Claude's choice, 14 Dec 2026).
        if (reviews != null)
          _Switch(
            key: const ValueKey('reviews'),
            section: 'Reviews',
            switchKey: 'review-notices',
            title: 'New reviews',
            line: 'When a student rates you.',
            value: reviews,
            save: controller.setReviewNotices,
          ),
      ],
    );
  }
}

/// One switch, saved as soon as it is switched. It moves at once; a save
/// that fails puts it back and says why, and an answer shows what the server
/// saved.
class _Switch extends StatefulWidget {
  const _Switch({
    super.key,
    required this.section,
    required this.switchKey,
    required this.title,
    required this.line,
    required this.value,
    required this.save,
  });

  final String section;

  /// Names its keys: `<switchKey>-switch` and `<switchKey>-line`.
  final String switchKey;
  final String title;
  final String line;
  final bool value;
  final Future<void> Function(bool on) save;

  @override
  State<_Switch> createState() => _SwitchState();
}

class _SwitchState extends State<_Switch> {
  /// The value shown while a save is on its way.
  bool? _sending;
  String? _error;

  Future<void> _switch(bool on) async {
    setState(() {
      _sending = on;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    const other = "Couldn't save. Check your connection and try again.";
    try {
      await widget.save(on);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e, other: other)) return;
      setState(() => _error = refusalMessage(e, other: other));
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HcSectionLabel(widget.section),
        const SizedBox(height: HiCoachShape.space8),
        HcList(
          children: [
            // Its own Material: a ListTile can't draw its ink through the
            // list's coloured box.
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: ValueKey('${widget.switchKey}-switch'),
                value: _sending ?? widget.value,
                onChanged: _sending == null ? _switch : null,
                title: Text(
                  widget.title,
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
                subtitle: Text(
                  _error ?? widget.line,
                  key: ValueKey('${widget.switchKey}-line'),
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
