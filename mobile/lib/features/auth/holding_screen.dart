import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hicoach_logo.dart';

/// For a login that is not a coach yet (no role, or only student or parent).
class HoldingScreen extends ConsumerWidget {
  const HoldingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final session = ref.watch(sessionControllerProvider);
    final name = session is SignedIn ? session.user.name : null;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: HiCoachShape.space8),
              const HiCoachLockup(),
              const Spacer(),
              Text(
                'Coach setup is coming in the next update',
                style: HiCoachText.title1,
              ),
              if (name != null) ...[
                const SizedBox(height: HiCoachShape.space12),
                Text(
                  'Signed in as $name.',
                  style: HiCoachText.bodyText.copyWith(color: c.grey),
                ),
              ],
              const SizedBox(height: HiCoachShape.space32),
              OutlinedButton(
                onPressed: () =>
                    ref.read(sessionControllerProvider.notifier).signOut(),
                child: const Text('Sign out'),
              ),
              const SizedBox(height: HiCoachShape.space16),
            ],
          ),
        ),
      ),
    );
  }
}
