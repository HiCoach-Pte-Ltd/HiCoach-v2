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

/// Google sign-in matched an existing login that Google does not vouch for:
/// the person enters that login's password once to link Google to it.
/// Pops with `true` when the Google token itself was refused (e.g. it
/// expired): the Google sign-in has to start again from Sign in.
class GooglePasswordScreen extends ConsumerStatefulWidget {
  const GooglePasswordScreen({super.key, required this.pending});

  final GooglePasswordNeeded pending;

  @override
  ConsumerState<GooglePasswordScreen> createState() =>
      _GooglePasswordScreenState();
}

class _GooglePasswordScreenState extends ConsumerState<GooglePasswordScreen> {
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_submitting && _password.text.isNotEmpty;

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
          .linkGoogleWithPassword(widget.pending.idToken, _password.text);
    } on ApiError catch (e) {
      if (e.code == 'invalid_token') {
        if (mounted) context.pop(true);
        return;
      }
      error = switch (e.code) {
        // The same line as a wrong password on the email sign-in screen.
        'invalid_login' => "That email and password don't match.",
        'network_error' => e.message,
        _ => 'Something went wrong. Try again.',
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
        leading: BackButton(onPressed: () => context.pop()),
        title: const Text('Enter your HiCoach password'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${widget.pending.email} already has a HiCoach account. '
                  'Enter its password once to sign in with Google from now on.',
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
                const SizedBox(height: HiCoachShape.space24),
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
                  child: const Text('Continue'),
                ),
                const SizedBox(height: HiCoachShape.space12),
                TextButton(
                  onPressed: _submitting
                      ? null
                      : () => context.push(
                          Routes.signInReset,
                          extra: widget.pending.email,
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
