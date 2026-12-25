import 'package:flutter/services.dart';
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
/// 18: a parent types their own email, then the code sent to it, their name
/// and a new password, ticks that they are 18 or over, and the login is theirs
/// (docs/requirements.md, "Sign-in"). The rules and most words are the
/// server's. Everyone is then signed out, and the parent signs in again.
class ParentTakesOverScreen extends ConsumerStatefulWidget {
  const ParentTakesOverScreen({super.key});

  @override
  ConsumerState<ParentTakesOverScreen> createState() =>
      _ParentTakesOverScreenState();
}

class _ParentTakesOverScreenState extends ConsumerState<ParentTakesOverScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _adult = false;
  bool _sending = false;

  /// Where the code went, once one was asked for.
  SignInCodeRules? _rules;
  bool _sentAgain = false;
  String? _emailError;
  String? _codeError;
  String? _nameError;
  String? _passwordError;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(SessionController) call) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _sentAgain = false;
      _emailError = _codeError = _nameError = _passwordError = _error = null;
    });
    try {
      await call(ref.read(sessionControllerProvider.notifier));
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          switch (e.code) {
            case 'invalid_email':
              _emailError = e.message;
            // Back to the email: another one is needed.
            case 'email_taken':
              _emailError = e.message;
              _rules = null;
            case 'invalid_code':
              _codeError = e.message;
            case 'invalid_name':
              _nameError = e.message;
            case 'invalid_password':
              _passwordError = e.message;
            default:
              _error = e.message;
          }
        });
      }
    } on Object {
      if (mounted) setState(() => _error = unreadableAnswer);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _ask(String email, {bool again = false}) =>
      _run((session) async {
        final rules = await session.askForParentCode(email);
        if (!mounted) return;
        setState(() {
          _rules = rules;
          _sentAgain = again;
          _code.clear();
        });
      });

  Future<void> _send(SignInCodeRules rules) async {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = "Type the parent's name.");
      return;
    }
    await _run(
      (session) => session.takeOverAsParent(
        _name.text,
        email: rules.sentTo,
        code: _code.text,
        password: _password.text,
      ),
    );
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
            ...switch (_rules) {
              null => _emailStep(c, ask),
              final rules => _codeStep(c, ask, rules),
            },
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

  Widget _line(HiCoachColors c, String text) => Padding(
    padding: const EdgeInsets.only(top: HiCoachShape.space8),
    child: Text(text, style: HiCoachText.bodyText.copyWith(color: c.grey)),
  );

  Widget _hint(HiCoachColors c, String text) => Padding(
    padding: const EdgeInsets.only(top: HiCoachShape.space4),
    child: Text(text, style: HiCoachText.caption.copyWith(color: c.grey)),
  );

  /// What went wrong, or that a new code was asked for: read out when it
  /// appears.
  List<Widget> _message(HiCoachColors c) {
    final message =
        _error ??
        (_sentAgain
            ? 'Asked for a new code. It replaces the one before.'
            : null);
    return [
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
    ];
  }

  List<Widget> _emailStep(HiCoachColors c, ParentQuestion ask) {
    final ready = !_sending && _email.text.trim().isNotEmpty;
    return [
      for (final line in ask.lines) _line(c, line),
      const SizedBox(height: HiCoachShape.space24),
      HcTextField(
        label: "Parent's email",
        controller: _email,
        enabled: !_sending,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        textInputAction: TextInputAction.done,
        maxLength: 254,
        errorText: _emailError,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => ready ? _ask(_email.text) : null,
      ),
      _hint(c, ask.email),
      ..._message(c),
      FilledButton(
        onPressed: ready ? () => _ask(_email.text) : null,
        child: const Text('Email me a code'),
      ),
    ];
  }

  List<Widget> _codeStep(
    HiCoachColors c,
    ParentQuestion ask,
    SignInCodeRules rules,
  ) => [
    Semantics(
      liveRegion: true,
      child: _line(
        c,
        'HiCoach emails a code to ${rules.sentTo}. Each code lasts '
        '${rules.codeLastsMinutes} minutes.',
      ),
    ),
    const SizedBox(height: HiCoachShape.space24),
    HcTextField(
      label: 'Code from the email',
      controller: _code,
      enabled: !_sending,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: rules.codeDigits,
      errorText: _codeError,
    ),
    _hint(
      c,
      '${rules.codeDigits} digits. The email can take a few minutes. Look in '
      'your spam folder too.',
    ),
    const SizedBox(height: HiCoachShape.space16),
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
    _hint(c, ask.newPassword),
    const SizedBox(height: HiCoachShape.space12),
    CheckboxListTile(
      value: _adult,
      onChanged: _sending ? null : (on) => setState(() => _adult = on == true),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      activeColor: c.emerald700,
      title: Text(
        ask.tick,
        style: HiCoachText.bodyStrong.copyWith(color: c.ink),
      ),
    ),
    ..._message(c),
    FilledButton(
      onPressed: _adult && !_sending ? () => _send(rules) : null,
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
    const SizedBox(height: HiCoachShape.space8),
    TextButton(
      onPressed: _sending ? null : () => _ask(rules.sentTo, again: true),
      child: const Text('Send a new code'),
    ),
    TextButton(
      onPressed: _sending
          ? null
          : () => setState(() {
              _rules = null;
              _sentAgain = false;
              _codeError = _nameError = _passwordError = _error = null;
            }),
      child: const Text('Use another email'),
    ),
  ];
}
