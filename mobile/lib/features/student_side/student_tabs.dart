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
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/milestone_row.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/tab_bar.dart';

// The four screens of a student or parent (docs/requirements.md, "Student
// screens in the phone app"). Home's and Lessons' content comes with piece A3
// of the student app plan, Messages with A8 and Account's rows with A9; until
// then each says where to find it.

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
    bottomNavigationBar: HcStudentTabBar(
      currentIndex: index,
      onSelected: (i) => context.go(Routes.forStudentTab(i)),
    ),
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

class _NotHereYet extends StatelessWidget {
  const _NotHereYet(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(HiCoachShape.space20),
    child: HcEmptyStateCard(title: title, text: text),
  );
}

class StudentHomeScreen extends ConsumerWidget {
  const StudentHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    return _StudentTab(
      index: 0,
      children: [
        HcInkBand(
          child: Semantics(
            header: true,
            child: Text(
              session is SignedIn ? 'Hi ${session.user.firstName}' : 'Hi',
              style: HiCoachText.title1.copyWith(color: context.colors.paper),
            ),
          ),
        ),
        const _NotHereYet(
          "Lessons aren't in the app yet",
          "See yours on hicoach.app. To book one, open your coach's link.",
        ),
      ],
    );
  }
}

class StudentLessonsScreen extends StatelessWidget {
  const StudentLessonsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _StudentTab(
    index: 1,
    children: [
      _Title('Lessons'),
      _NotHereYet("Lessons aren't in the app yet", 'See yours on hicoach.app.'),
    ],
  );
}

class StudentMessagesScreen extends StatelessWidget {
  const StudentMessagesScreen({super.key});

  @override
  Widget build(BuildContext context) => const _StudentTab(
    index: 2,
    children: [
      _Title('Messages'),
      _NotHereYet(
        "Messages aren't in the app yet",
        'Read and answer yours on hicoach.app.',
      ),
    ],
  );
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
