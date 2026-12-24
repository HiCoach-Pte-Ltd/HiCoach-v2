import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/sign_out_button.dart';
import '../../core/widgets/whole_text.dart';

/// Someone new is asked once how they will use HiCoach (design/student,
/// Welcome). The router moves on when the answer is saved.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _saving = false;
  String? _failure;

  Future<void> _student() async {
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      await ref.read(sessionControllerProvider.notifier).becomeStudent();
    } on ApiError catch (e) {
      if (mounted) setState(() => _failure = e.message);
    } on FormatException {
      if (mounted) {
        setState(() => _failure = unreadableAnswer);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final session = ref.watch(sessionControllerProvider);
    final failure = _failure;
    return Scaffold(
      // Fills the screen, and scrolls when large text needs more.
      body: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: HcInkBand(
                      padding: const EdgeInsets.symmetric(
                        horizontal: HiCoachShape.space20,
                        vertical: HiCoachShape.space32,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const HiCoachLockup(reversed: true),
                          const Spacer(),
                          const SizedBox(height: HiCoachShape.space40),
                          if (session is SignedIn)
                            Text(
                              'Hi ${session.user.firstName}',
                              style: HiCoachText.bodyText.copyWith(
                                color: c.greyOnDark,
                              ),
                            ),
                          const SizedBox(height: HiCoachShape.space8),
                          Semantics(
                            header: true,
                            child: HcWholeWords(
                              'How will you use HiCoach?',
                              style: HiCoachText.displayLarge.copyWith(
                                color: c.paper,
                              ),
                              width: box.maxWidth - 2 * HiCoachShape.space20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        HiCoachShape.space20,
                        HiCoachShape.space24,
                        HiCoachShape.space20,
                        HiCoachShape.space24,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Choice(
                            width: box.maxWidth - 2 * HiCoachShape.space20,
                            title: "I'm a student or parent",
                            text: 'Book lessons for yourself or your child.',
                            busy: _saving,
                            onTap: _saving ? null : _student,
                          ),
                          const SizedBox(height: HiCoachShape.space12),
                          _Choice(
                            width: box.maxWidth - 2 * HiCoachShape.space20,
                            title: "I'm a coach",
                            text: 'Take bookings and get paid.',
                            onTap: _saving
                                ? null
                                : () => context.go(Routes.holding, extra: true),
                          ),
                          const SizedBox(height: HiCoachShape.space16),
                          if (failure != null)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                failure,
                                style: HiCoachText.label.copyWith(
                                  color: c.danger,
                                ),
                              ),
                            )
                          else
                            Text(
                              'You can start coaching later, from Account.',
                              style: HiCoachText.label.copyWith(color: c.grey),
                            ),
                          const SizedBox(height: HiCoachShape.space8),
                          // For the first three months after the move, as on
                          // the sign-in screen: another email than before
                          // makes a new, empty account.
                          Text(
                            'Had lessons or students in the old HiCoach app? '
                            "They aren't in this account. Sign out and sign "
                            'in the way you did before, or write to '
                            'hello@hicoach.app.',
                            style: HiCoachText.label.copyWith(color: c.grey),
                          ),
                          const SizedBox(height: HiCoachShape.space16),
                          SignOutButton(enabled: !_saving),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.width,
    required this.title,
    required this.text,
    required this.onTap,
    this.busy = false,
  });

  /// The page measures its choices, so it says how wide they are.
  final double width;
  final String title;
  final String text;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Less the edge, the space inside it, and the arrow with its gap.
    const beside = 2 + 2 * HiCoachShape.space20 + HiCoachShape.space16 + 24;
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: HcPressable(
          onTap: onTap,
          radius: radius,
          builder: (context, pressed) => Container(
            constraints: const BoxConstraints(minHeight: 96),
            padding: const EdgeInsets.all(HiCoachShape.space20),
            decoration: BoxDecoration(
              color: pressed ? c.emerald50 : c.paper,
              border: Border.all(color: pressed ? c.emerald600 : c.grey),
              borderRadius: radius,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HcWholeWords(
                        title,
                        style: HiCoachText.title2.copyWith(color: c.ink),
                        width: width - beside,
                      ),
                      const SizedBox(height: HiCoachShape.space4),
                      HcWholeWords(
                        text,
                        width: width - beside,
                        style: HiCoachText.label.copyWith(color: c.grey),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: HiCoachShape.space16),
                SizedBox.square(
                  dimension: 24,
                  child: busy
                      ? CircularProgressIndicator(
                          color: c.emerald700,
                          strokeWidth: 3,
                        )
                      : Icon(Symbols.chevron_right_rounded, color: c.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
