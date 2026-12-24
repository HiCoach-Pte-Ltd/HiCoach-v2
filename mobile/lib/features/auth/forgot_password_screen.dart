import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart' show isWebProvider, socialSignInProvider;
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/page_band.dart';

/// Forgotten password, for people who sign in with an email: first the email,
/// then the emailed code with a new password, which signs them in
/// (docs/requirements.md, "Forgotten password"). The rules are the API's.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});

  /// What was typed on the email sign-in screen, to start from.
  final String email;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  /// What the API said when the code was asked for; null on the first step.
  PasswordCodeRules? _asked;
  bool _sentAgain = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  SessionController get _session =>
      ref.read(sessionControllerProvider.notifier);

  Future<void> _run(Future<void> Function() call) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _sentAgain = false;
    });
    String? error;
    try {
      await call();
    } on ApiError catch (e) {
      error = e.message;
    } on Object {
      error = 'Something went wrong. Try again.';
    }
    // After a new password the router has moved on and this screen is gone.
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  /// Has something on both sides of an @. The API answers the same for every
  /// email, so only the phone can say that a code will never come.
  static final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+$');

  Future<void> _ask({bool again = false}) => _run(() async {
    if (!_emailShape.hasMatch(_email.text.trim())) {
      throw const ApiError(
        'not_an_email',
        'Enter a full email, like name@example.com.',
        0,
      );
    }
    final rules = await _session.askForPasswordCode(_email.text);
    if (!mounted) return;
    setState(() {
      _asked = rules;
      _sentAgain = again;
      _code.clear();
    });
  });

  Future<void> _finish() => _run(
    () => _session.resetPassword(_email.text, _code.text, _password.text),
  );

  // shortcut: the phone's own back gesture leaves the whole screen from the
  // second step; "I have a code already" is the way back to it.
  void _back() {
    if (_asked == null) {
      return context.canPop() ? context.pop() : context.go(Routes.signInEmail);
    }
    setState(() {
      _asked = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final asked = _asked;
    return HcInnerPage(
      band: HcPageBand(
        onBack: _back,
        title: asked == null ? 'Forgot password' : 'Set a new password',
        about: asked == null
            ? 'Enter the email you sign in with. HiCoach emails you a code to '
                  'set a new password.'
            : null,
      ),
      children: [
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: asked == null ? _emailStep() : _codeStep(asked),
          ),
        ),
      ],
    );
  }

  List<Widget> _emailStep() {
    final ready = !_busy && _email.text.trim().isNotEmpty;
    final before = _session.passwordCodeAsked;
    return [
      HcTextField(
        label: 'Email',
        controller: _email,
        enabled: !_busy,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.email],
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => ready ? _ask() : null,
      ),
      ..._messages(),
      const SizedBox(height: HiCoachShape.space24),
      FilledButton(
        onPressed: ready ? _ask : null,
        child: Text(_busy ? 'Sending…' : 'Email me a code'),
      ),
      // A second code would make the one in their hand worthless.
      if (before != null) ...[
        const SizedBox(height: HiCoachShape.space8),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _email.text = before.email;
                  _asked = before.rules;
                  _error = null;
                  _sentAgain = false;
                }),
          child: const Text('I have a code already'),
        ),
      ],
    ];
  }

  /// Where somebody whose account is with Google or Apple signs in. The sign-in
  /// page in the browser shows each only once this build has its id
  /// (sign_in_screen.dart); without it, that is the app on a phone.
  String _withoutPassword() {
    final social = ref.watch(socialSignInProvider);
    final web = ref.watch(isWebProvider);
    return switch ((
      !web || social.googleConfigured,
      !web || social.appleConfigured,
    )) {
      (true, true) => 'Go back and continue with Google or Apple.',
      (true, false) =>
        'Go back and continue with Google. With Apple, sign in on the '
            'HiCoach app on your phone.',
      (false, true) =>
        'Go back and continue with Apple. With Google, sign in on the '
            'HiCoach app on your phone.',
      (false, false) => 'Sign in on the HiCoach app on your phone.',
    };
  }

  List<Widget> _codeStep(PasswordCodeRules asked) {
    final c = context.colors;
    final ready = !_busy && _code.text.isNotEmpty && _password.text.isNotEmpty;
    return [
      // Read out when the screen moves on from the email.
      Semantics(
        liveRegion: true,
        child: Text(
          'If ${_email.text.trim()} has a HiCoach password, HiCoach emails '
          'a code to it. Each code lasts ${asked.codeLastsMinutes} minutes.',
          style: HiCoachText.bodyText.copyWith(color: c.ink),
        ),
      ),
      const SizedBox(height: HiCoachShape.space24),
      HcTextField(
        label: 'Code from the email',
        controller: _code,
        enabled: !_busy,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: asked.codeDigits,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: HiCoachShape.space4),
      Text(
        '${asked.codeDigits} digits. The email can take a few minutes. '
        'Look in your spam folder too.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      const SizedBox(height: HiCoachShape.space16),
      HcTextField(
        label: 'New password',
        controller: _password,
        enabled: !_busy,
        obscureText: true,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.newPassword],
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => ready ? _finish() : null,
      ),
      const SizedBox(height: HiCoachShape.space4),
      Text(
        '${asked.passwordMinLength} characters or more.',
        style: HiCoachText.caption.copyWith(color: c.grey),
      ),
      ..._messages(),
      const SizedBox(height: HiCoachShape.space24),
      FilledButton(
        onPressed: ready ? _finish : null,
        child: Text(_busy ? 'Setting…' : 'Set password and sign in'),
      ),
      const SizedBox(height: HiCoachShape.space8),
      TextButton(
        onPressed: _busy ? null : () => _ask(again: true),
        child: const Text('Send a new code'),
      ),
      const SizedBox(height: HiCoachShape.space8),
      // Last: at large text it pushed the box for the code out of sight.
      Text(
        'Signed up with Google or Apple? There is no password to set. '
        '${_withoutPassword()}',
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
      const SizedBox(height: HiCoachShape.space8),
      // The same for every email, so it tells nobody who has an account.
      Text(
        'No email after a few minutes? Check the address above, or go back '
        "and try another one you use. If you can't open that inbox, write "
        'to hello@hicoach.app.',
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
      const SizedBox(height: HiCoachShape.space8),
      Text(
        "Closed your account? No code is sent, because it can't be opened "
        'again.',
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
    ];
  }

  /// What went wrong, or that a new code was asked for: read out when it
  /// appears.
  List<Widget> _messages() {
    final c = context.colors;
    final text =
        _error ??
        (_sentAgain
            ? 'Asked for a new code. It replaces the one before.'
            : null);
    if (text == null) return const [];
    return [
      const SizedBox(height: HiCoachShape.space12),
      Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: HiCoachText.label.copyWith(
            color: _error == null ? c.emerald700 : c.danger,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ];
  }
}
