import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../api/api_error.dart';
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

/// The words of hicoach.app's page (Identity::SignOutEverywhere).
const _everywhere = CalendarSheetWords(
  title: 'Sign out on all phones?',
  line:
      'This signs you out of HiCoach on every phone and in every browser, '
      'this one too. Then you can sign in here again.\n\n'
      'If you lost a phone that is signed in to your Google or Apple account, '
      'remove it from that account too. Otherwise HiCoach can be opened on it '
      'again.',
  confirmLabel: 'Sign out on all phones',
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

/// "Sign out on all phones" under "Sign out", on Account and in the coach's
/// settings: for a lost phone, or one that isn't theirs (P37). It asks first,
/// because this phone is signed out too.
class SignOutEverywhereButton extends ConsumerStatefulWidget {
  const SignOutEverywhereButton({super.key});

  @override
  ConsumerState<SignOutEverywhereButton> createState() =>
      _SignOutEverywhereButtonState();
}

class _SignOutEverywhereButtonState
    extends ConsumerState<SignOutEverywhereButton> {
  bool _leaving = false;

  Future<void> _signOut() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _leaving = true);
    try {
      final own = await ref
          .read(phoneCalendarSyncProvider)
          .signingOutTakesOwnEvents();
      if (!mounted) return;
      final words = own ? _everywhere.and(_calendarGoes.line) : _everywhere;
      if (!await askFirst(context, words, danger: true) || !mounted) return;
      await ref.read(sessionControllerProvider.notifier).signOutEverywhere();
    } on ApiError catch (e) {
      if (e.status == 401) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: _leaving ? null : _signOut,
    child: Text(
      _leaving ? 'Signing out…' : 'Sign out on all phones',
      textAlign: TextAlign.center,
      style: HiCoachText.bodyStrong.copyWith(color: context.colors.ink),
    ),
  );
}
