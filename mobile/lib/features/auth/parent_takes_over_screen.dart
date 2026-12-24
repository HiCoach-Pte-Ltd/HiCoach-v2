import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/sign_out_button.dart';

/// Asked once, right after signing in, of one of the old app's students under
/// 18: a parent gives their name, ticks that they are 18 or over, and the
/// login is theirs (docs/requirements.md, "Sign-in"). The words are the
/// server's. Everyone is then signed out, and the parent signs in again.
class ParentTakesOverScreen extends ConsumerStatefulWidget {
  const ParentTakesOverScreen({super.key});

  @override
  ConsumerState<ParentTakesOverScreen> createState() =>
      _ParentTakesOverScreenState();
}

class _ParentTakesOverScreenState extends ConsumerState<ParentTakesOverScreen> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _adult = false;
  bool _sending = false;
  String? _nameError;
  String? _passwordError;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send(ParentQuestion ask) async {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = "Type the parent's name.");
      return;
    }
    setState(() {
      _sending = true;
      _nameError = _passwordError = _error = null;
    });
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .takeOverAsParent(
            _name.text,
            password: ask.newPassword == null ? null : _password.text,
          );
    } on ApiError catch (e) {
      if (mounted) {
        setState(
          () => switch (e.code) {
            'invalid_name' => _nameError = e.message,
            'invalid_password' => _passwordError = e.message,
            _ => _error = e.message,
          },
        );
      }
    } on FormatException {
      if (mounted) {
        setState(() => _error = unreadableAnswer);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _help(ParentQuestion ask) async {
    var opened = false;
    try {
      opened = await ref.read(sharingProvider).open(ask.helpUrl);
    } on Object {
      // Nothing on the phone opens it.
    }
    if (!opened && mounted) {
      setState(() => _error = "Couldn't open WhatsApp. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ask = switch (ref.watch(sessionControllerProvider)) {
      SignedIn(:final user) => user.parentQuestion,
      _ => null,
    };
    // Answered: the router is moving on.
    if (ask == null) return Scaffold(backgroundColor: c.paper);
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          children: [
            const SizedBox(height: HiCoachShape.space8),
            const Align(
              alignment: Alignment.centerLeft,
              child: HiCoachLockup(),
            ),
            const SizedBox(height: HiCoachShape.space32),
            Semantics(
              header: true,
              child: Text(
                ask.title,
                style: HiCoachText.title1.copyWith(color: c.ink),
              ),
            ),
            for (final line in ask.lines) ...[
              const SizedBox(height: HiCoachShape.space8),
              Text(line, style: HiCoachText.bodyText.copyWith(color: c.grey)),
            ],
            const SizedBox(height: HiCoachShape.space24),
            HcTextField(
              label: "Parent's name",
              controller: _name,
              enabled: !_sending,
              keyboardType: TextInputType.name,
              autofillHints: const [AutofillHints.name],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 80,
              errorText: _nameError,
            ),
            if (ask.newPassword case final rule?) ...[
              const SizedBox(height: HiCoachShape.space16),
              HcTextField(
                label: 'New password',
                controller: _password,
                enabled: !_sending,
                obscureText: true,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                errorText: _passwordError,
              ),
              const SizedBox(height: HiCoachShape.space4),
              Text(rule, style: HiCoachText.caption.copyWith(color: c.grey)),
            ],
            const SizedBox(height: HiCoachShape.space12),
            CheckboxListTile(
              value: _adult,
              onChanged: _sending
                  ? null
                  : (on) => setState(() => _adult = on == true),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              activeColor: c.emerald700,
              title: Text(
                ask.tick,
                style: HiCoachText.bodyStrong.copyWith(color: c.ink),
              ),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: HiCoachShape.space12),
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: HiCoachText.label.copyWith(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: HiCoachShape.space24),
            FilledButton(
              onPressed: _adult && !_sending ? () => _send(ask) : null,
              child: const Text('Continue'),
            ),
            if (!_adult) ...[
              const SizedBox(height: HiCoachShape.space8),
              Text(
                'Tick the box above to continue.',
                textAlign: TextAlign.center,
                style: HiCoachText.caption.copyWith(color: c.grey),
              ),
            ],
            const SizedBox(height: HiCoachShape.space24),
            Text(
              ask.helpLine,
              textAlign: TextAlign.center,
              style: HiCoachText.label.copyWith(color: c.grey),
            ),
            TextButton(onPressed: () => _help(ask), child: Text(ask.helpLabel)),
            SignOutButton(enabled: !_sending),
            const SizedBox(height: HiCoachShape.space16),
          ],
        ),
      ),
    );
  }
}
