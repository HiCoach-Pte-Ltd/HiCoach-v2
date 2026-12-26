import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/whole_text.dart';

/// After "I'm a coach" or "Start coaching on HiCoach": the login is made a
/// coach as this opens, and the router then opens the set-up path. A failure
/// says so, and offers to try again or go back.
class HoldingScreen extends ConsumerStatefulWidget {
  const HoldingScreen({super.key});

  @override
  ConsumerState<HoldingScreen> createState() => _HoldingScreenState();
}

class _HoldingScreenState extends ConsumerState<HoldingScreen> {
  bool _working = true;
  String? _failure;

  @override
  void initState() {
    super.initState();
    Future.microtask(_become);
  }

  Future<void> _become() async {
    if (!mounted) return;
    setState(() {
      _working = true;
      _failure = null;
    });
    try {
      await ref.read(sessionControllerProvider.notifier).becomeCoach();
    } on ApiError catch (e) {
      if (mounted) setState(() => _failure = e.message);
    } on FormatException {
      if (mounted) {
        setState(() => _failure = unreadableAnswer);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final session = ref.watch(sessionControllerProvider);
    final name = session is SignedIn ? session.user.name : null;
    final failure = _failure;
    return Scaffold(
      body: SafeArea(
        // Fills the screen, and scrolls when large text needs more.
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.all(HiCoachShape.margin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: HiCoachShape.space8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: HiCoachLockup(),
                      ),
                      const Spacer(),
                      HcWholeWords(
                        failure == null
                            ? 'Setting up your coach account'
                            : "Couldn't set up your coach account",
                        style: HiCoachText.title1,
                        width: box.maxWidth - 2 * HiCoachShape.margin,
                      ),
                      const SizedBox(height: HiCoachShape.space12),
                      if (failure != null)
                        Text(
                          failure,
                          style: HiCoachText.bodyText.copyWith(color: c.grey),
                        )
                      else if (name != null)
                        Text(
                          'Signed in as $name.',
                          style: HiCoachText.bodyText.copyWith(color: c.grey),
                        ),
                      const SizedBox(height: HiCoachShape.space32),
                      if (_working)
                        Center(
                          child: CircularProgressIndicator(
                            color: c.emerald700,
                            semanticsLabel: 'Loading',
                          ),
                        )
                      else if (failure != null) ...[
                        FilledButton(
                          onPressed: _become,
                          child: const Text('Try again'),
                        ),
                        const SizedBox(height: HiCoachShape.space12),
                        // Home sends each person where they came from: the
                        // question, or the student side.
                        OutlinedButton(
                          onPressed: () => context.go(Routes.home),
                          child: const Text('Go back'),
                        ),
                      ],
                      const SizedBox(height: HiCoachShape.space16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
