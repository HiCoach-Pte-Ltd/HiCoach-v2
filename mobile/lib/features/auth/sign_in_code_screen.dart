import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';

/// Google or Apple sign-in found a HiCoach account, moved from the old app,
/// under another email: the person types the code HiCoach emailed to that
/// account's address, once, and is signed in (docs/requirements.md, "Google
/// and Apple for accounts moved from v1"). The rules are the API's.
/// Pops with the API's message when the sign-in itself has run out: the
/// Google or Apple sign-in has to start again from Sign in.
class SignInCodeScreen extends ConsumerStatefulWidget {
  const SignInCodeScreen({super.key, required this.pending});

  final EmailCodeNeeded pending;

  @override
  ConsumerState<SignInCodeScreen> createState() => _SignInCodeScreenState();
}

class _SignInCodeScreenState extends ConsumerState<SignInCodeScreen> {
  final _code = TextEditingController();
  late SignInCodeRules _rules = widget.pending.rules;
  bool _busy = false;
  bool _signingIn = false;
  bool _sentAgain = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  SessionController get _session =>
      ref.read(sessionControllerProvider.notifier);

  Future<void> _run(
    Future<void> Function() call, {
    bool signingIn = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _signingIn = signingIn;
      _error = null;
      _sentAgain = false;
    });
    String? error;
    try {
      await call();
    } on ApiError catch (e) {
      if (e.code == 'sign_in_again') {
        if (mounted) context.pop(e.message);
        return;
      }
      error = switch (e.code) {
        'invalid_code' || 'too_many_tries' || 'network_error' => e.message,
        _ => 'Something went wrong. Try again.',
      };
    } on Object {
      error = 'Something went wrong. Try again.';
    }
    // After the right code the router has moved on and this screen is gone.
    if (!mounted) return;
    setState(() {
      _busy = false;
      _signingIn = false;
      _error = error;
    });
  }

  Future<void> _finish() => _run(
    () => _session.signInWithCode(widget.pending.confirmation, _code.text),
    signingIn: true,
  );

  Future<void> _askAgain() => _run(() async {
    final rules = await _session.askForSignInCode(widget.pending.confirmation);
    if (!mounted) return;
    setState(() {
      _rules = rules;
      _sentAgain = true;
      _code.clear();
    });
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final provider = widget.pending.provider;
    final ready = !_busy && _code.text.isNotEmpty;
    final message =
        _error ??
        (_sentAgain
            ? 'Asked for a new code. It replaces the one before.'
            : null);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.pop()),
        title: const Text('Enter your code'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Read out when the screen opens.
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Your $provider account is linked to a HiCoach account '
                    'under another email address. A code is on its way to '
                    '${_rules.sentTo}. The code lasts '
                    '${_rules.codeLastsMinutes} minutes.',
                    style: HiCoachText.bodyText.copyWith(color: c.ink),
                  ),
                ),
                const SizedBox(height: HiCoachShape.space8),
                Text(
                  'You do this once. After that, $provider signs you in '
                  "straight away. Can't open that inbox? Go back and sign in "
                  'with your email and password.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
                const SizedBox(height: HiCoachShape.space8),
                // The way on for someone new whose Google or Apple account the
                // old app held for another person.
                Text(
                  "New to HiCoach, and that address isn't yours? Go back and "
                  'start with a different Google or Apple account.',
                  style: HiCoachText.label.copyWith(color: c.grey),
                ),
                const SizedBox(height: HiCoachShape.space24),
                HcTextField(
                  label: 'Code from the email',
                  controller: _code,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: _rules.codeDigits,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => ready ? _finish() : null,
                ),
                const SizedBox(height: HiCoachShape.space4),
                Text(
                  '${_rules.codeDigits} digits.',
                  style: HiCoachText.caption.copyWith(color: c.grey),
                ),
                // What went wrong, or that a new code was asked for: read out
                // when it appears.
                if (message != null) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: HiCoachText.label.copyWith(
                        color: _error == null ? c.emerald700 : c.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: HiCoachShape.space24),
                FilledButton(
                  onPressed: ready ? _finish : null,
                  child: Text(_signingIn ? 'Signing in…' : 'Sign in'),
                ),
                const SizedBox(height: HiCoachShape.space8),
                TextButton(
                  onPressed: _busy ? null : _askAgain,
                  child: const Text('Send a new code'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
