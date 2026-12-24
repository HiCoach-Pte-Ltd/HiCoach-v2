import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../app/web_links.dart';
import '../../core/auth/session_controller.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/page_list.dart';
import '../../core/widgets/sign_out_button.dart';

/// A student or parent in the browser build once v2 is live
/// (`studentsOnWebsiteProvider`): signing in sends them to hicoach.app/home,
/// which has every page (docs/requirements.md, "Student screens in the phone
/// app"). This stays behind for whoever comes back: opening it with a saved
/// sign-in sends nobody, so Back works, and someone who wants to coach, or
/// used the wrong account, isn't stuck.
class OnTheWebsiteScreen extends ConsumerStatefulWidget {
  const OnTheWebsiteScreen({super.key});

  @override
  ConsumerState<OnTheWebsiteScreen> createState() => _OnTheWebsiteScreenState();
}

class _OnTheWebsiteScreenState extends ConsumerState<OnTheWebsiteScreen> {
  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionControllerProvider);
    if (session is SignedIn && !session.restored) Future.microtask(_leave);
  }

  void _leave() {
    if (mounted) ref.read(leaveForProvider)(Uri.https(webHost, '/home'));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final session = ref.watch(sessionControllerProvider);
    return Scaffold(
      body: SafeArea(
        child: HcPageList(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          children: [
            const SizedBox(height: HiCoachShape.space8),
            const Align(
              alignment: Alignment.centerLeft,
              child: HiCoachLockup(),
            ),
            const SizedBox(height: HiCoachShape.space40),
            Semantics(
              header: true,
              child: Text(
                'Your lessons are on hicoach.app',
                style: HiCoachText.title1,
              ),
            ),
            const SizedBox(height: HiCoachShape.space12),
            Text(
              'Students and parents book, pay and message their coach there. '
              'Sign in with the same account.',
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
            const SizedBox(height: HiCoachShape.space32),
            FilledButton(
              onPressed: _leave,
              child: const Text('Go to hicoach.app'),
            ),
            const SizedBox(height: HiCoachShape.space12),
            OutlinedButton(
              onPressed: () => context.go(Routes.holding, extra: true),
              child: const Text('Start coaching on HiCoach'),
            ),
            const SizedBox(height: HiCoachShape.space12),
            const SignOutButton(),
            if (session is SignedIn) ...[
              const SizedBox(height: HiCoachShape.space16),
              Text(
                'Signed in as ${session.user.name}.',
                style: HiCoachText.label.copyWith(color: c.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
