import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/whole_text.dart';

/// Email and password sign-in for people who already have a login.
class EmailSignInScreen extends ConsumerStatefulWidget {
  const EmailSignInScreen({super.key});

  @override
  ConsumerState<EmailSignInScreen> createState() => _EmailSignInScreenState();
}

class _EmailSignInScreenState extends ConsumerState<EmailSignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_submitting &&
      _email.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    String? error;
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .signInWithEmail(_email.text, _password.text);
    } on ApiError catch (e) {
      error = switch (e.code) {
        'invalid_login' => "That email and password don't match.",
        // The server's own sentence, also for a refusal added after this app was built.
        _ => e.message,
      };
    } on Object {
      error = 'Something went wrong. Try again.';
    }
    // On success the router has already moved on and this screen is gone.
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(Routes.signIn),
        ),
        title: HcWholeText('Sign in with email', style: HiCoachText.title2),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HcTextField(
                  label: 'Email',
                  controller: _email,
                  enabled: !_submitting,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: HiCoachShape.space16),
                HcTextField(
                  label: 'Password',
                  controller: _password,
                  enabled: !_submitting,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: HiCoachText.label.copyWith(
                        color: c.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: HiCoachShape.space24),
                FilledButton(
                  onPressed: _canSubmit ? _submit : null,
                  child: const Text('Sign in'),
                ),
                const SizedBox(height: HiCoachShape.space8),
                TextButton(
                  onPressed: _submitting
                      ? null
                      : () => context.push(
                          Routes.signInForgot,
                          extra: _email.text.trim(),
                        ),
                  child: const Text('Forgot password?'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
