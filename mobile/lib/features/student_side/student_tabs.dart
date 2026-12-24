import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/calendar/phone_calendar.dart' show phoneCalendarProvider;
import '../../core/help_pages.dart';
import '../../core/layout/wide_layout.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/sign_out_button.dart';
import '../../core/widgets/tab_bar.dart';
import '../../core/widgets/whole_text.dart';
import '../auth/change_password_screen.dart';
import '../chat/chat_parts.dart' show ChatRow;
import '../settings/close_account_screen.dart' show CloseAccountScreen;
import 'student_chat_controller.dart';
import 'student_page.dart';
import 'student_providers.dart';

// Messages and Account, the last two tabs of a student or parent
// (docs/requirements.md, "Student screens in the phone app").

/// A screen's name, with a line under it when there is one. It stands over the
/// list, or first in it ([inList]) where it would leave the list little room.
class _Title extends StatelessWidget {
  const _Title(this.title, {this.sub, this.inList = false});

  final String title;
  final String? sub;
  final bool inList;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sub = this.sub;
    if (inList != HcLayout.lowOf(context)) {
      // Over the list, the room behind the phone's clock stays.
      return SizedBox(height: inList ? 0 : MediaQuery.paddingOf(context).top);
    }
    return SafeArea(
      top: !inList,
      bottom: false,
      child: Padding(
        padding: inList
            ? const EdgeInsets.only(
                top: HiCoachShape.space4,
                bottom: HiCoachShape.space16,
              )
            : const EdgeInsets.fromLTRB(
                HiCoachShape.space20,
                HiCoachShape.space20,
                HiCoachShape.space20,
                0,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: HcWholeText(
                title,
                style: HiCoachText.title1.copyWith(color: c.ink),
              ),
            ),
            if (sub != null)
              Text(sub, style: HiCoachText.bodyText.copyWith(color: c.grey)),
          ],
        ),
      ),
    );
  }
}

/// The Messages tab (design/student, Messages; spec, "The student's chat in
/// the app"): the person's chats, the latest first, each with the coach's
/// photo, the last line, when and the unread count. Pulled down, it reads
/// again.
class StudentMessagesScreen extends ConsumerWidget {
  const StudentMessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final state = ref.watch(studentChatListProvider);
    final list = state.value;
    // With no coach at all, the way to find one, as on Home.
    final find = list != null && list.chats.isEmpty
        ? ref.watch(studentHomeProvider).value?.findCoach
        : null;
    const padding = EdgeInsets.fromLTRB(
      HiCoachShape.space20,
      HiCoachShape.space16,
      HiCoachShape.space20,
      HiCoachShape.space32,
    );
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Title('Messages'),
          Expanded(
            child: StudentList(
              onRefresh: () => ref.refresh(studentChatListProvider.future),
              padding: padding,
              children: [
                const _Title('Messages', inList: true),
                if (list == null)
                  StudentNotLoaded(
                    state: state,
                    failed: "Couldn't load your messages.",
                    onRetry: () => ref.invalidate(studentChatListProvider),
                  )
                else if (list.chats.isEmpty)
                  HcEmptyStateCard(
                    title: 'No messages yet',
                    text:
                        find?.line ??
                        'To write to a coach, tap Message on one of your '
                            'lessons or on their card on Home.',
                    actionLabel: find?.button,
                    onAction: () => context.push(Routes.studentFind),
                  )
                else
                  HcList(
                    children: [
                      for (final chat in list.chats)
                        ChatRow(
                          key: ValueKey('chat-${chat.coach.slug}'),
                          name: chat.coach.name,
                          photoUrl: chat.coach.photoUrl,
                          line: null,
                          preview: chat.preview,
                          when: chat.when,
                          unread: chat.unread,
                          onTap: () =>
                              context.push(Routes.studentChat(chat.coach.slug)),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: const StudentTabBar(HcStudentTabBar.messagesIndex),
    );
  }
}

/// The Account tab (design/student, Account; spec, "The app's Account tab and
/// Your children"): the person's name, then the API's rows in the drawing's
/// order, each with its line as the server writes it, then changing over to
/// the coach side, and signing out. Those two stay while the rows load or
/// fail, so a person can always sign out. Pulled down, it reads again.
class StudentAccountScreen extends ConsumerWidget {
  const StudentAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final session = ref.watch(sessionControllerProvider);
    final user = session is SignedIn ? session.user : null;
    final coaches = user != null && user.sides.contains(Side.coach);
    final control = ref.read(sessionControllerProvider.notifier);
    final state = ref.watch(studentAccountProvider);
    final account = state.value;
    // On an iPhone the calendar row is there for Apple Calendar too, also
    // while Google Calendar is off on the server, named by the calendar
    // screen's Apple part (spec, "Slice 9's choices").
    final iphoneRow = ref.watch(phoneCalendarProvider).available
        ? ref.watch(studentCalendarProvider(null)).value?.apple?.rowLabel
        : null;
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Title('Account', sub: account?.name ?? user?.name),
          Expanded(
            child: StudentList(
              onRefresh: () {
                // On an iPhone the calendar row's name is read from the
                // calendar screen, so a pull reads that again too.
                ref.invalidate(studentCalendarProvider(null));
                return ref.refresh(studentAccountProvider.future);
              },
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space20,
                HiCoachShape.space16,
                HiCoachShape.space20,
                HiCoachShape.space32,
              ),
              children: [
                _Title(
                  'Account',
                  sub: account?.name ?? user?.name,
                  inList: true,
                ),
                if (account == null)
                  StudentNotLoaded(
                    state: state,
                    failed: "Couldn't load your account.",
                    onRetry: () => ref.invalidate(studentAccountProvider),
                  )
                else
                  HcList(
                    children: [
                      if (account.card case final card?)
                        _Row(
                          key: const ValueKey('account-card'),
                          icon: Symbols.credit_card_rounded,
                          name: card.label,
                          value: card.line,
                          // A card saved there: the line is read again on
                          // the way back.
                          onTap: () async {
                            await context.push(Routes.studentCard);
                            ref.invalidate(studentAccountProvider);
                          },
                        ),
                      if (account.payments case final payments?)
                        _Row(
                          key: const ValueKey('account-payments'),
                          icon: Symbols.receipt_long_rounded,
                          name: payments.label,
                          value: payments.line,
                          onTap: () => context.push(Routes.studentPayments),
                        ),
                      _Row(
                        key: const ValueKey('account-children'),
                        icon: Symbols.group_rounded,
                        name: account.children.label,
                        value: account.children.line,
                        onTap: () => context.push(Routes.studentChildren),
                      ),
                      _Row(
                        key: const ValueKey('account-holidays'),
                        icon: Symbols.event_busy_rounded,
                        name: account.holidays.label,
                        value: account.holidays.line,
                        onTap: () => context.push(Routes.studentHolidays),
                      ),
                      if (iphoneRow != null || account.googleCalendar != null)
                        _Row(
                          key: const ValueKey('account-calendar'),
                          icon: Symbols.event_available_rounded,
                          name: iphoneRow ?? account.googleCalendar!.label,
                          value: iphoneRow != null
                              ? account.calendarLine
                              : account.googleCalendar!.line,
                          // Connected or disconnected there: the line is
                          // read again on the way back.
                          onTap: () async {
                            await context.push(Routes.studentCalendar);
                            ref.invalidate(studentAccountProvider);
                          },
                        ),
                      _Row(
                        key: const ValueKey('account-name'),
                        icon: Symbols.person_rounded,
                        name: 'Your name',
                        value: account.name,
                        onTap: () => context.push(Routes.studentName),
                      ),
                      _Row(
                        key: const ValueKey('account-whatsapp'),
                        icon: Symbols.call_rounded,
                        name: account.whatsapp.label,
                        value: account.whatsapp.line ?? 'Add your number',
                        onTap: () => context.push(Routes.studentNumber),
                      ),
                      if (ref.watch(sessionControllerProvider)
                          case SignedIn(:final user) when user.hasPassword)
                        _Row(
                          key: const ValueKey('account-password'),
                          icon: Symbols.lock_rounded,
                          name: ChangePasswordScreen.title,
                          onTap: () => context.push(Routes.studentPassword),
                        ),
                    ],
                  ),
                const SizedBox(height: HiCoachShape.space16),
                HcList(
                  children: [
                    // For everyone with a student side, coach or none.
                    _Row(
                      key: const ValueKey('account-find-coach'),
                      icon: Symbols.person_search_rounded,
                      name: 'Find a coach',
                      onTap: () => context.push(Routes.studentFind),
                    ),
                    _Row(
                      key: const ValueKey('account-notifications'),
                      icon: Symbols.notifications_rounded,
                      name: 'Notifications',
                      onTap: () => context.push(Routes.studentNotifications),
                    ),
                    _Row(
                      icon: Symbols.sports_tennis_rounded,
                      name: coaches
                          ? 'Go to your coach screens'
                          : 'Start coaching on HiCoach',
                      onTap: coaches
                          ? () => control.useSide(Side.coach)
                          : () => context.go(Routes.holding, extra: true),
                    ),
                    // The last row, as at the bottom of the coach's Settings:
                    // the screen behind it says what closing does before
                    // anything is closed.
                    _Row(
                      key: const ValueKey('account-close'),
                      icon: Symbols.no_accounts_rounded,
                      name: CloseAccountScreen.title,
                      onTap: () => context.push(Routes.studentCloseAccount),
                    ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space16),
                HcList(
                  children: [
                    for (final page in HelpPage.values)
                      _Row(
                        key: ValueKey('account-${page.name}'),
                        icon: page.icon,
                        name: page.title,
                        onTap: () => page.open(context, ref),
                      ),
                  ],
                ),
                const SizedBox(height: HiCoachShape.space24),
                SignOutButton(
                  key: const ValueKey('account-sign-out'),
                  icon: true,
                  style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                ),
                const SignOutEverywhereButton(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: const StudentTabBar(3),
    );
  }
}

/// A row of Account: its icon, name and the line beside it (Grey, as drawn),
/// and a chevron. Large text wraps the line under the name rather than
/// squeezing it.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.name,
    required this.onTap,
    this.value,
  });

  final IconData icon;
  final String name;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = this.value;
    final nameText = HcWholeWords(
      name,
      style: HiCoachText.labelStrong.copyWith(color: c.ink),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: HcPressable(
          onTap: onTap,
          builder: (context, pressed) => Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.fromLTRB(
              HiCoachShape.space16,
              HiCoachShape.space8,
              HiCoachShape.space12,
              HiCoachShape.space8,
            ),
            color: pressed ? c.emerald50 : c.paper,
            child: Row(
              children: [
                Icon(icon, size: 20, color: c.grey),
                const SizedBox(width: HiCoachShape.space8),
                Expanded(
                  child: value == null
                      ? nameText
                      : Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: HiCoachShape.space8,
                          children: [
                            nameText,
                            HcWholeWords(
                              value,
                              style: HiCoachText.label.copyWith(color: c.grey),
                            ),
                          ],
                        ),
                ),
                const SizedBox(width: HiCoachShape.space8),
                Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
