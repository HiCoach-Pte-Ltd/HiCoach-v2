import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/push/push_devices.dart';
import '../lesson/series_scope_sheet.dart' show SheetGrabber, showLessonSheet;

/// The first Home asks for notifications once (spec, Notifications, "Slice
/// 8's choices"): a sheet with one line saying why, whose one button opens
/// the phone's own question. Closing the sheet any other way opens it too,
/// as Apple asks of a screen shown before its question.
///
/// Then, on a coach's Home on Android 14 and later, it asks once to allow
/// full-screen notices, so the alarm opens over the lock screen (slice 8,
/// piece 8): a second sheet whose button opens the phone's setting. Without
/// it the alarm still comes, as an ordinary notice over the screen in use.
class AskForNotifications extends ConsumerStatefulWidget {
  const AskForNotifications({
    super.key,
    required this.side,
    required this.child,
  });

  final Side side;
  final Widget child;

  @override
  ConsumerState<AskForNotifications> createState() =>
      _AskForNotificationsState();
}

class _AskForNotificationsState extends ConsumerState<AskForNotifications> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askOnce());
  }

  Future<void> _askOnce() async {
    final devices = ref.read(pushDevicesProvider);
    if (await devices.shouldAsk() && mounted) {
      await showLessonSheet<void>(
        context,
        (_) => _NotificationsSheet(side: widget.side),
      );
      // Home is gone (signed out meanwhile): the phone's question waits for
      // the next time.
      if (!mounted) return;
      await devices.ask();
    }
    if (widget.side != Side.coach || !mounted) return;
    if (!await devices.shouldAskFullScreen() || !mounted) return;
    final open = await showLessonSheet<bool>(
      context,
      (_) => const _FullScreenSheet(),
    );
    if (open == true) await devices.askFullScreen();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _NotificationsSheet extends StatelessWidget {
  const _NotificationsSheet({required this.side});

  final Side side;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Scrolls when large text makes it taller than the screen.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                'Turn on notifications',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(switch (side) {
              Side.coach =>
                'Hear about lesson requests and changes as they come in, '
                    'even with the app closed.',
              Side.student =>
                'Hear about changes to your lessons and anything waiting '
                    'for your answer, even with the app closed.',
            }, style: HiCoachText.bodyText.copyWith(color: c.grey)),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FullScreenSheet extends StatelessWidget {
  const _FullScreenSheet();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Scrolls when large text makes it taller than the screen.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HiCoachShape.space20,
          HiCoachShape.space8,
          HiCoachShape.space20,
          HiCoachShape.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HiCoachShape.space16,
          children: [
            const SheetGrabber(),
            Semantics(
              header: true,
              child: Text(
                'Show requests over the lock screen',
                style: HiCoachText.title2.copyWith(color: c.ink),
              ),
            ),
            Text(
              'A new lesson request can open over the lock screen, as an '
              'alarm does. Android asks you to allow this in its settings. '
              'Without it, requests still come as notifications.',
              style: HiCoachText.bodyText.copyWith(color: c.grey),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Open settings'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
