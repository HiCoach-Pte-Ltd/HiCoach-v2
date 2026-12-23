import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../calendar/apple_calendar_part.dart';
import '../calendar/apple_calendar_widgets.dart';
import '../calendar/phone_calendar_sync.dart';

/// Signing out takes the HiCoach calendar off the iPhone (spec, "Slice 9's
/// choices").
const _calendarGoes = CalendarSheetWords(
  title: 'Sign out?',
  line:
      'Signing out takes the HiCoach calendar off this iPhone. Any events you '
      'added to it yourself are deleted too.',
  confirmLabel: 'Sign out',
  keepLabel: 'Stay signed in',
);

/// "Sign out". The server is told first, which can take a while on a bad
/// connection, so the button says it is working and takes no second tap. It
/// asks first only when events the person added to the iPhone's HiCoach
/// calendar would go.
class SignOutButton extends ConsumerStatefulWidget {
  const SignOutButton({
    super.key,
    this.enabled = true,
    this.icon = false,
    this.style,
  });

  /// Off while the screen is saving something.
  final bool enabled;

  /// With the way-out icon, as in Account and the coach's settings.
  final bool icon;
  final ButtonStyle? style;

  @override
  ConsumerState<SignOutButton> createState() => _SignOutButtonState();
}

class _SignOutButtonState extends ConsumerState<SignOutButton> {
  bool _leaving = false;

  Future<void> _signOut() async {
    setState(() => _leaving = true);
    try {
      if (await ref
          .read(phoneCalendarSyncProvider)
          .signingOutTakesOwnEvents()) {
        if (!mounted) return;
        if (!await askFirst(context, _calendarGoes, danger: true)) return;
        if (!mounted) return;
      }
      await ref.read(sessionControllerProvider.notifier).signOut();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: widget.enabled && !_leaving ? _signOut : null,
    icon: widget.icon ? const Icon(Symbols.logout_rounded, size: 18) : null,
    label: Text(_leaving ? 'Signing out…' : 'Sign out'),
    style: widget.style,
  );
}
