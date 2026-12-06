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

/// Forgotten password, step 1: the email to send a code to. The API answers
/// the same for every email, so this always moves on to the code screen.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.email});

  /// Filled in from the screen that opened this one, when known.
  final String? email;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late final _email = TextEditingController(text: widget.email?.trim() ?? '');
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  bool get _canSend => !_sending && _email.text.trim().isNotEmpty;

  Future<void> _send() async {
    if (!_canSend) return;
    final email = _email.text.trim();
    setState(() {
      _sending = true;
      _error = null;
    });
    String? error;
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .sendPasswordCode(email);
    } on ApiError catch (e) {
      error = e.code == 'network_error' || e.code == 'too_many_requests'
          ? e.message
          : 'Something went wrong. Try again.';
    } on Object {
      error = 'Something went wrong. Try again.';
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
    });
    if (error == null) context.push(Routes.signInResetCode, extra: email);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.pop()),
        title: const Text('Reset your password'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Enter your email and we'll send you a code.",
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
              const SizedBox(height: HiCoachShape.space24),
              HcTextField(
                label: 'Email',
                controller: _email,
                enabled: !_sending,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.email],
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _send(),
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
                onPressed: _canSend ? _send : null,
                child: const Text('Send code'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
