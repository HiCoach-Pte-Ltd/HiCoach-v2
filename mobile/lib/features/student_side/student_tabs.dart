import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/empty_state_card.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/tab_bar.dart';
import '../chat/chat_parts.dart' show ChatRow;
import 'student_chat_controller.dart';
import 'student_page.dart';

// Messages and Account, the last two tabs of a student or parent
// (docs/requirements.md, "Student screens in the phone app"). Account's
// content comes with piece A9 of the student app plan.

/// A student screen with its tab lit.
class _StudentTab extends StatelessWidget {
  const _StudentTab({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.colors.paper2,
    // Each screen's top part covers the status bar itself.
    body: ListView(padding: EdgeInsets.zero, children: children),
    bottomNavigationBar: StudentTabBar(index),
  );
}

/// A screen's name, with a line under it when there is one.
class _Title extends StatelessWidget {
  const _Title(this.title, {this.sub});

  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sub = this.sub;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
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
              child: Text(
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
                if (list == null)
                  StudentNotLoaded(
                    state: state,
                    failed: "Couldn't load your messages.",
                    onRetry: () => ref.invalidate(studentChatListProvider),
                  )
                else if (list.chats.isEmpty)
                  const HcEmptyStateCard(
                    title: 'No messages yet',
                    text:
                        'To write to a coach, tap Message on one of your '
                        'lessons or on their card on Home.',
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

/// Changing over to the coach side, and signing out.
class StudentAccountScreen extends ConsumerWidget {
  const StudentAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final user = session is SignedIn ? session.user : null;
    final coaches = user != null && user.sides.contains(Side.coach);
    final control = ref.read(sessionControllerProvider.notifier);
    return _StudentTab(
      index: 3,
      children: [
        _Title('Account', sub: user?.name),
        Padding(
          padding: const EdgeInsets.all(HiCoachShape.space20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HcList(
                children: [
                  _Row(
                    icon: Symbols.sports_tennis_rounded,
                    name: coaches
                        ? 'Go to your coach screens'
                        : 'Start coaching on HiCoach',
                    onTap: coaches
                        ? () => control.useSide(Side.coach)
                        : () => context.go(Routes.holding, extra: true),
                  ),
                ],
              ),
              const SizedBox(height: HiCoachShape.space24),
              OutlinedButton.icon(
                key: const ValueKey('account-sign-out'),
                onPressed: control.signOut,
                icon: const Icon(Symbols.logout_rounded, size: 18),
                label: const Text('Sign out'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: context.colors.paper,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.name, required this.onTap});

  final IconData icon;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: HcPressable(
          onTap: onTap,
          builder: (context, pressed) => Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(
              horizontal: HiCoachShape.space16,
              vertical: HiCoachShape.space8,
            ),
            color: pressed ? c.emerald50 : c.paper,
            child: Row(
              children: [
                Icon(icon, size: 20, color: c.grey),
                const SizedBox(width: HiCoachShape.space8),
                Expanded(
                  child: Text(
                    name,
                    style: HiCoachText.labelStrong.copyWith(color: c.ink),
                  ),
                ),
                Icon(Symbols.chevron_right_rounded, size: 20, color: c.grey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
