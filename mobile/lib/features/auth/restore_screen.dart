import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/waiting.dart';

/// Shown while a saved sign-in is checked on launch. If HiCoach cannot be
/// reached, the person stays signed in and can try again.
class RestoreScreen extends ConsumerWidget {
  const RestoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final failed = ref.watch(sessionControllerProvider) is RestoreFailed;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(HiCoachShape.margin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HiCoachLockup(),
                const SizedBox(height: HiCoachShape.space32),
                if (failed) ...[
                  Text(
                    "Can't reach HiCoach right now.",
                    textAlign: TextAlign.center,
                    style: HiCoachText.bodyText.copyWith(color: c.grey),
                  ),
                  const SizedBox(height: HiCoachShape.space16),
                  FilledButton(
                    onPressed: () =>
                        ref.read(sessionControllerProvider.notifier).restore(),
                    child: const Text('Try again'),
                  ),
                ] else
                  const HcWaiting(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
