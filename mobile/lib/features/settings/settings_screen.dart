import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/calendar/phone_calendar.dart';
import '../../core/help_pages.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/list_row.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/refusal.dart';
import '../../core/widgets/sign_out_button.dart';
import '../auth/whatsapp_number_screen.dart' show whatsappNumberLabel;
import '../calendar/calendar_controller.dart';
import '../payments/bank_account_controller.dart';
import 'close_account_screen.dart';
import 'settings_controller.dart';
import 'settings_models.dart';
import 'settings_sheets.dart';

/// "Your profile and settings" (spec, "Coach set-up, 7 Dec 2026"): opened
/// from the photo at the top of Home, and on a computer from the bottom of
/// the side menu. The profile rows open the set-up steps; the lesson rules
/// open a sheet each and save as soon as a choice is picked.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    void leave() => context.canPop() ? context.pop() : context.go(Routes.home);
    final session = ref.watch(sessionControllerProvider);
    final name = session is SignedIn ? session.user.name : null;
    final both = session is SignedIn && session.user.sides.length > 1;
    final number = session is SignedIn ? session.user.whatsappNumber : null;
    final calendar = ref.watch(calendarProvider).value;
    final iphoneApple = ref.watch(phoneCalendarProvider).available
        ? calendar?.apple
        : null;
    // "DBS / POSB account ending 4321" once the coach has added one.
    final bankLine = ref.watch(bankAccountProvider).value?.currentLine;
    // "4.8 (12 reviews)", once the settings have loaded.
    final ratingLine = ref.watch(settingsProvider).value?.ratingLine;
    // While the coach has 5 or more penalty points (slice 11, piece 10).
    final hiddenLine = ref.watch(settingsProvider).value?.hiddenLine;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space8,
                HiCoachShape.space4,
                HiCoachShape.space8,
                0,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: leave,
                      icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
                    ),
                  ),
                ],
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
                    child: Text(
                      'Your profile and settings',
                      style: HiCoachText.title1.copyWith(color: c.ink),
                    ),
                  ),
                  if (name != null) ...[
                    const SizedBox(height: HiCoachShape.space4),
                    Text(
                      name,
                      style: HiCoachText.bodyText.copyWith(color: c.grey),
                    ),
                  ],
                  if (hiddenLine != null) ...[
                    const SizedBox(height: HiCoachShape.space16),
                    _HiddenNotice(hiddenLine),
                  ],
                  const SizedBox(height: HiCoachShape.space24),
                  const HcSectionLabel('Profile'),
                  const SizedBox(height: HiCoachShape.space8),
                  HcList(
                    children: [
                      HcListRow(
                        icon: Symbols.photo_camera_rounded,
                        title: 'Photo and showcase video',
                        sub: 'What students see first',
                        onTap: () => context.push(
                          Routes.fromSettings(Routes.setupPhoto),
                        ),
                      ),
                      HcListRow(
                        key: const ValueKey('settings-number'),
                        icon: Symbols.call_rounded,
                        title: 'WhatsApp number',
                        sub: number == null
                            ? 'Not added yet'
                            : whatsappNumberLabel(number),
                        onTap: () => context.push(Routes.settingsNumber),
                      ),
                      HcListRow(
                        key: const ValueKey('settings-bank-account'),
                        icon: Symbols.account_balance_rounded,
                        title: 'Bank account',
                        sub: bankLine ?? 'Where your withdrawals are paid',
                        onTap: () => context.push(Routes.settingsBankAccount),
                      ),
                      HcListRow(
                        icon: Symbols.sports_tennis_rounded,
                        title: 'Sports and rates',
                        sub: 'What you teach, and what an hour costs',
                        onTap: () => context.push(Routes.settingsRates),
                      ),
                      HcListRow(
                        key: const ValueKey('settings-packages'),
                        icon: Symbols.confirmation_number_rounded,
                        title: 'Packages',
                        sub: 'Hours a student buys in one go',
                        onTap: () => context.push(Routes.settingsPackages),
                      ),
                      HcListRow(
                        key: const ValueKey('settings-promo-codes'),
                        icon: Symbols.sell_rounded,
                        title: 'Promo codes',
                        sub: 'A discount for students who type your code',
                        onTap: () => context.push(Routes.settingsPromoCodes),
                      ),
                      HcListRow(
                        icon: Symbols.schedule_rounded,
                        title: 'Weekly hours',
                        sub: 'When students can book you',
                        onTap: () => context.push(
                          Routes.fromSettings(Routes.setupHours),
                        ),
                      ),
                      // On an iPhone the row is there for Apple Calendar too,
                      // also while Google Calendar is off on the server, and
                      // says which calendar is connected.
                      if (calendar != null && iphoneApple != null)
                        HcListRow(
                          key: const ValueKey('settings-calendar'),
                          icon: Symbols.event_available_rounded,
                          title: iphoneApple.rowLabel,
                          sub:
                              calendar.calendarLabel ??
                              (calendar.accessLost ? 'Connect again' : null),
                          onTap: () => context.push(Routes.settingsCalendar),
                        )
                      else if (calendar != null && calendar.shown)
                        HcListRow(
                          key: const ValueKey('settings-calendar'),
                          icon: Symbols.event_available_rounded,
                          title: 'Google Calendar',
                          sub: !calendar.connected
                              ? 'Busy times block lesson times'
                              : calendar.accessLost
                              ? 'Connect again'
                              : calendar.googleAccount,
                          onTap: () => context.push(Routes.settingsCalendar),
                        ),
                      HcListRow(
                        icon: Symbols.link_rounded,
                        title: 'Booking page',
                        sub: 'Share it with students',
                        onTap: () => context.push(Routes.inviteFrom(0)),
                      ),
                      HcListRow(
                        key: const ValueKey('settings-reviews'),
                        icon: Symbols.star_rounded,
                        title: 'Reviews',
                        sub: ratingLine,
                        onTap: () => context.push(Routes.settingsReviews),
                      ),
                    ],
                  ),
                  const SizedBox(height: HiCoachShape.space24),
                  const _Rules(),
                  const SizedBox(height: HiCoachShape.space24),
                  const HcSectionLabel('Account'),
                  const SizedBox(height: HiCoachShape.space8),
                  HcList(
                    children: [
                      HcListRow(
                        key: const ValueKey('settings-notifications'),
                        icon: Symbols.notifications_rounded,
                        title: 'Notifications',
                        sub: 'This phone, the alarm and the daily briefing',
                        onTap: () => context.push(Routes.settingsNotifications),
                      ),
                      if (both)
                        HcListRow(
                          key: const ValueKey('settings-student-side'),
                          icon: Symbols.swap_horiz_rounded,
                          title: 'Go to your student screens',
                          sub: 'Lessons you booked for yourself or your child',
                          onTap: () => ref
                              .read(sessionControllerProvider.notifier)
                              .useSide(Side.student),
                        ),
                      // The last row: the screen behind it says what closing
                      // does before anything is closed.
                      HcListRow(
                        key: const ValueKey('settings-close-account'),
                        icon: Symbols.no_accounts_rounded,
                        title: CloseAccountScreen.title,
                        sub: 'What it does, and what to finish first',
                        onTap: () => context.push(Routes.settingsCloseAccount),
                      ),
                    ],
                  ),
                  const SizedBox(height: HiCoachShape.space24),
                  const HcSectionLabel('Help'),
                  const SizedBox(height: HiCoachShape.space8),
                  HcList(
                    children: [
                      for (final page in HelpPage.values)
                        HcListRow(
                          key: ValueKey('settings-${page.name}'),
                          icon: page.icon,
                          title: page.title,
                          onTap: () => page.open(context, ref),
                        ),
                    ],
                  ),
                  const SizedBox(height: HiCoachShape.space12),
                  const SignOutButton(
                    key: ValueKey('settings-sign-out'),
                    icon: true,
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

/// The lesson rules, the distance surcharges and the tags: everything that
/// comes from `GET /api/v1/coach/settings`.
class _Rules extends ConsumerWidget {
  const _Rules();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(settingsProvider);
    final s = state.value;
    if (s == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: HiCoachShape.space8,
        children: [
          const HcSectionLabel('Lesson rules'),
          if (state.hasError) ...[
            Text(
              "Couldn't load your settings.",
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => ref.invalidate(settingsProvider),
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
    void open(RuleKind kind) => showRuleSheet(context, kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HcSectionLabel('Lesson rules'),
        const SizedBox(height: HiCoachShape.space8),
        HcList(
          children: [
            for (final kind in RuleKind.values)
              HcListRow(
                key: ValueKey('rule-${kind.name}'),
                icon: kind.icon,
                title: kind.title,
                sub: selectedLabel(kind.choices(s)),
                onTap: () => open(kind),
              ),
            HcListRow(
              key: const ValueKey('rule-surcharges'),
              icon: Symbols.directions_car_rounded,
              title: 'Distance surcharges',
              sub: s.surchargeTiers.isEmpty
                  ? 'None'
                  : [
                      s.surchargeTiers.map((t) => t.label).join(', '),
                      // Without a picked start there is nothing to measure.
                      if (s.tripsStartPlaceId == null)
                        'Not charged until you pick where your trips start',
                    ].join('. '),
              onTap: () => showSurchargeSheet(context),
            ),
            // The same sheet as the row above. Its own row because Earnings and
            // New lesson send the coach here to pick it.
            HcListRow(
              key: const ValueKey('rule-trips-start'),
              icon: Symbols.trip_origin_rounded,
              title: 'Where your trips start',
              sub: s.tripsStartPlaceId == null
                  ? 'Not picked yet'
                  : s.tripsStartFrom ?? '',
              onTap: () => showSurchargeSheet(context),
            ),
            _CustomTimes(settings: s),
          ],
        ),
        if (s.confirmSameTimeAccept case final on?) ...[
          const SizedBox(height: HiCoachShape.space24),
          const HcSectionLabel('Same-time requests'),
          const SizedBox(height: HiCoachShape.space8),
          // "Don't ask me again" on that question turns it off; this is where
          // it is turned back on (spec, Joshua, 11 Dec 2026).
          _SettingSwitch(
            field: 'confirm_same_time_accept',
            on: on,
            title: 'Ask before accepting one of several requests for the same time',
            line: s.lines.confirmSameTimeAccept,
          ),
        ],
        if (s.inFindACoach case final on?) ...[
          const SizedBox(height: HiCoachShape.space24),
          const HcSectionLabel('Find a coach'),
          const SizedBox(height: HiCoachShape.space8),
          _SettingSwitch(
            field: 'in_find_a_coach',
            on: on,
            title: 'Show me in Find a coach',
            line: s.lines.inFindACoach,
          ),
        ],
        const SizedBox(height: HiCoachShape.space24),
        const HcSectionLabel('Tags'),
        const SizedBox(height: HiCoachShape.space4),
        Text(
          'Students can narrow their search by these.',
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space8),
        _Tags(settings: s),
        const SizedBox(height: HiCoachShape.space24),
        const HcSectionLabel('Chat replies'),
        const SizedBox(height: HiCoachShape.space4),
        Text(
          s.responseTime == null
              ? "Students see how fast you usually reply once you've "
                    'answered 5 messages. 10 pm to 10 am is not counted.'
              : 'Students see "${s.responseTime}" on your booking page and '
                    'in chat. 10 pm to 10 am is not counted.',
          key: const ValueKey('settings-response-time'),
          style: HiCoachText.label.copyWith(color: c.grey),
        ),
      ],
    );
  }
}

/// Whether students can ask for a custom time on the booking page (spec, "A
/// custom time, 11 Dec 2026"), saved as soon as it is switched. The line under
/// it is the API's.
class _CustomTimes extends ConsumerStatefulWidget {
  const _CustomTimes({required this.settings});

  final CoachSettings settings;

  @override
  ConsumerState<_CustomTimes> createState() => _CustomTimesState();
}

class _CustomTimesState extends ConsumerState<_CustomTimes> {
  bool _sending = false;
  String? _error;

  Future<void> _switch(bool on) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).change({'custom_times': on});
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = widget.settings.lines.customTimes;
    return Material(
      type: MaterialType.transparency,
      child: SwitchListTile(
        key: const ValueKey('rule-custom-times'),
        value: widget.settings.customTimes,
        onChanged: _sending ? null : _switch,
        secondary: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: c.emerald50,
            borderRadius: BorderRadius.circular(HiCoachShape.radiusSm),
          ),
          child: ExcludeSemantics(
            child: Icon(
              Symbols.edit_calendar_rounded,
              size: 22,
              color: c.emerald700,
            ),
          ),
        ),
        title: Text(
          'Custom times',
          style: HiCoachText.bodyStrong.copyWith(color: c.ink),
        ),
        subtitle: line == null && _error == null
            ? null
            : Text(
                _error ?? line!,
                style: HiCoachText.label.copyWith(
                  color: _error == null ? c.grey : c.danger,
                ),
              ),
      ),
    );
  }
}

/// A setting that is on or off, in a box of its own, saved as soon as it is
/// flipped. The line under it is the API's.
class _SettingSwitch extends ConsumerStatefulWidget {
  const _SettingSwitch({
    required this.field,
    required this.on,
    required this.title,
    required this.line,
  });

  /// The setting's name in `PATCH /api/v1/coach/settings`.
  final String field;
  final bool on;
  final String title;
  final String? line;

  @override
  ConsumerState<_SettingSwitch> createState() => _SettingSwitchState();
}

class _SettingSwitchState extends ConsumerState<_SettingSwitch> {
  bool _sending = false;
  String? _error;

  Future<void> _flip(bool on) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).change({widget.field: on});
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = _error ?? widget.line;
    return HcList(
      children: [
        // Its own Material: a ListTile can't draw its ink through the list's
        // coloured box.
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            key: ValueKey('setting-${widget.field}'),
            value: widget.on,
            onChanged: _sending ? null : _flip,
            title: Text(
              widget.title,
              style: HiCoachText.bodyStrong.copyWith(color: c.ink),
            ),
            subtitle: line == null
                ? null
                : Text(
                    line,
                    style: HiCoachText.label.copyWith(
                      color: _error == null ? c.grey : c.danger,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// The server's line while the coach is hidden from Find a coach for penalty
/// points: a plain box, as it asks for no answer (amber is only for that,
/// docs/brand.md).
class _HiddenNotice extends StatelessWidget {
  const _HiddenNotice(this.line);

  final String line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: const ValueKey('settings-hidden-line'),
      padding: const EdgeInsets.all(HiCoachShape.space12),
      decoration: BoxDecoration(
        color: c.paper2,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: HiCoachShape.space8,
        children: [
          ExcludeSemantics(
            child: Icon(Symbols.info_rounded, size: 20, color: c.ink),
          ),
          Expanded(
            child: Text(
              line,
              style: HiCoachText.bodyText.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tags, each saved as soon as it is ticked or cleared.
class _Tags extends ConsumerStatefulWidget {
  const _Tags({required this.settings});

  final CoachSettings settings;

  @override
  ConsumerState<_Tags> createState() => _TagsState();
}

class _TagsState extends ConsumerState<_Tags> {
  bool _sending = false;
  String? _error;

  Future<void> _toggle(TagChoice tag) async {
    final tags = [
      for (final t in widget.settings.tags)
        if (t.tag == tag.tag ? !t.selected : t.selected) t.tag,
    ];
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).change({'tags': tags});
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HcList(
          children: [
            for (final t in widget.settings.tags)
              // Its own Material: a ListTile can't draw its ink through the
              // list's coloured box.
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  key: ValueKey('tag-${t.tag}'),
                  value: t.selected,
                  onChanged: _sending ? null : (_) => _toggle(t),
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: c.emerald700,
                  title: Text(
                    t.label,
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
                ),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: HiCoachShape.space8),
          HcRefusal(_error!),
        ],
      ],
    );
  }
}
