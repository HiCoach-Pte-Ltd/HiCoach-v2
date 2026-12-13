import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../push/lock_screen.dart';

/// Hides the app while it is on the screen over the lock screen (the coach's
/// alarm opened it, slice 8, piece 8): the alarm pop-up shows above this,
/// and once it is closed or snoozed this is all there is, until the coach
/// unlocks. Reads the phone when the app starts and each time it comes to
/// the front.
class LockScreenCover extends ConsumerStatefulWidget {
  const LockScreenCover({super.key, required this.child, this.alarm = false});

  final Widget child;

  /// The screen showing is an alarm of its own (the daily briefing): it
  /// shows over the lock screen as the pop-up does, and asks to unlock
  /// before it opens anything.
  final bool alarm;

  @override
  ConsumerState<LockScreenCover> createState() => _LockScreenCoverState();
}

class _LockScreenCoverState extends ConsumerState<LockScreenCover>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(overLockScreenProvider.notifier).check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(overLockScreenProvider.notifier).check();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final over = ref.watch(overLockScreenProvider) && !widget.alarm;
    final c = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Kept, so nothing is lost, but not drawn, tapped or read out.
        Offstage(offstage: over, child: widget.child),
        if (over)
          ColoredBox(
            color: c.paper,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(HiCoachShape.space24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: HiCoachShape.space16,
                    children: [
                      Icon(Symbols.lock_rounded, size: 32, color: c.grey),
                      Semantics(
                        header: true,
                        child: Text(
                          'Unlock your phone to use HiCoach.',
                          textAlign: TextAlign.center,
                          style: HiCoachText.title2.copyWith(color: c.ink),
                        ),
                      ),
                      FilledButton(
                        onPressed: () =>
                            ref.read(overLockScreenProvider.notifier).unlock(),
                        child: const Text('Unlock'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
