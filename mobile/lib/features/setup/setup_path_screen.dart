import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/page_list.dart';
import 'setup_controller.dart';
import 'setup_scaffold.dart';
import 'setup_steps_card.dart';

/// The set-up path (design Setup-path): the six steps, which are done, and a
/// button for the next one. Any step can be skipped; "Skip for now" goes
/// Home, which keeps a "Get set up" card until every step is done.
class SetupPathScreen extends ConsumerWidget {
  const SetupPathScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final session = ref.watch(sessionControllerProvider);
    final name = session is SignedIn ? session.user.name : null;
    final firstName = name?.split(' ').first;
    final state = ref.watch(setupProvider);
    final progress = state.value;
    final sport = progress?.steps.where((s) => s.key == 'sport').firstOrNull;
    final next = progress?.next;
    final nextRoute = next == null ? null : setupStepRoute(next.key);

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space20,
                HiCoachShape.space16,
                HiCoachShape.space8,
                0,
              ),
              child: Row(
                children: [
                  HcAvatar(name: name, photoUrl: null),
                  const Spacer(),
                  TextButton(
                    onPressed: () => context.go(Routes.home),
                    child: Text(
                      progress?.complete ?? false ? 'Done' : 'Skip for now',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: c.emerald700,
                backgroundColor: c.paper,
                onRefresh: () async {
                  ref.invalidate(setupProvider);
                  try {
                    await ref.read(setupProvider.future);
                  } on Object {
                    // The screen shows the failure.
                  }
                },
                child: HcPageList(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    HiCoachShape.space20,
                    HiCoachShape.space16,
                    HiCoachShape.space20,
                    HiCoachShape.space20,
                  ),
                  children: [
                    if (sport != null && sport.done)
                      Text(
                        '${sport.line} coach',
                        style: HiCoachText.labelStrong.copyWith(
                          color: c.emerald700,
                        ),
                      ),
                    const SizedBox(height: HiCoachShape.space4),
                    Semantics(
                      header: true,
                      child: Text(
                        firstName == null ? 'Welcome' : 'Welcome, $firstName',
                        style: HiCoachText.title1.copyWith(color: c.ink),
                      ),
                    ),
                    if (!(progress?.complete ?? false)) ...[
                      const SizedBox(height: HiCoachShape.space4),
                      Text(
                        'Skip any step and come back to it later.',
                        style: HiCoachText.bodyText.copyWith(color: c.grey),
                      ),
                    ],
                    const SizedBox(height: HiCoachShape.space20),
                    if (progress != null)
                      SetupStepsCard(progress: progress)
                    else
                      SetupLoading(
                        error: state.error,
                        onRetry: () => ref.invalidate(setupProvider),
                      ),
                  ],
                ),
              ),
            ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HiCoachShape.space20,
                  HiCoachShape.space8,
                  HiCoachShape.space20,
                  HiCoachShape.space16,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: nextRoute != null
                        ? () => context.push(nextRoute)
                        : () => context.go(Routes.home),
                    child: Text(
                      next != null ? setupStepAction(next.key) : 'Go to Home',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
