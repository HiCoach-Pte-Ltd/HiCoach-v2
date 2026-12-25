import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/short_name.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/page_band.dart';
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
    final session = ref.watch(sessionControllerProvider);
    final name = session is SignedIn ? session.user.name : null;
    final firstName = name == null ? null : shortName(name);
    final state = ref.watch(setupProvider);
    final progress = state.value;
    final sport = progress?.steps.where((s) => s.key == 'sport').firstOrNull;
    final next = progress?.nextAfter(ref.watch(skippedStepsProvider));
    final skip = ref.read(skippedStepsProvider.notifier).add;

    return HcInnerPage(
      band: HcPageBand(
        onBack: null,
        lead: HcAvatar(
          name: name,
          photoUrl: null,
          onDark: HcPageBand.darkOf(context),
        ),
        trailing: HcBandButton(
          progress?.complete ?? false ? 'Done' : 'Skip for now',
          onPressed: () => context.go(Routes.home),
        ),
        title: firstName == null ? 'Welcome' : 'Welcome, $firstName',
        about: [
          if (sport != null && sport.done) '${sport.line} coach',
          if (!(progress?.complete ?? false))
            'Skip any step and come back to it later.',
        ].join('\n'),
      ),
      onRefresh: () async {
        ref.invalidate(setupProvider);
        try {
          await ref.read(setupProvider.future);
        } on Object {
          // The screen shows the failure.
        }
      },
      footer: progress == null
          ? null
          : FilledButton(
              onPressed: () => next == null
                  ? context.go(Routes.home)
                  : openSetupStep(context, next.key, onSkipped: skip),
              child: Text(
                next == null
                    ? 'Go to Home'
                    // With one of the two added, the API's line names the other.
                    : next.key == 'photo_video' && next.line.startsWith('Add ')
                    ? next.line
                    : setupStepAction(next.key),
              ),
            ),
      children: [
        if (progress != null)
          SetupStepsCard(progress: progress, next: next, onSkipped: skip)
        else
          SetupLoading(
            error: state.error,
            onRetry: () => ref.invalidate(setupProvider),
          ),
      ],
    );
  }
}
