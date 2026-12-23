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
import '../../core/widgets/left_early.dart';
import '../settings/rates_screen.dart' show SettingsPage;

/// "Change password", from the coach's Settings and the student's Account
/// ([back] when there is nothing to pop to), for a login that has one. The
/// rules and the words of a refusal are the API's.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key, this.back = Routes.settings});

  static const title = 'Change password';

  final String back;

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  bool _sending = false;
  String? _currentError;
  String? _newError;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_sending) return;
    setState(() {
      _currentError = _current.text.isEmpty
          ? 'Type your current password.'
          : null;
      _newError = _new.text.isEmpty ? 'Type a new password.' : null;
    });
    if (_currentError != null || _newError != null) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .changePassword(_current.text, _new.text);
      messenger.showSnackBar(const SnackBar(content: Text('Password changed')));
      // As for the WhatsApp number: the router reads the session again first.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && stillOpen(this)) {
        context.canPop() ? context.pop() : context.go(widget.back);
      }
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() {
        if (e is ApiError && e.code == 'invalid_password') {
          _newError = e.message;
        } else {
          _currentError = refusalMessage(e);
        }
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grey = HiCoachText.caption.copyWith(color: context.colors.grey);
    return SettingsPage(
      title: ChangePasswordScreen.title,
      line:
          'Your other phones and browsers have to sign in again with the '
          'new one.',
      back: widget.back,
      action: FilledButton(
        onPressed: _sending ? null : _save,
        child: const Text(ChangePasswordScreen.title),
      ),
      children: [
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HcTextField(
                label: 'Current password',
                controller: _current,
                enabled: !_sending,
                obscureText: true,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.password],
                errorText: _currentError,
                onChanged: (_) {
                  if (_currentError != null) {
                    setState(() => _currentError = null);
                  }
                },
              ),
              const SizedBox(height: HiCoachShape.space4),
              Text(
                'Forgot it? Sign out, then press "Forgot password?" under '
                'the email sign-in.',
                style: grey,
              ),
              const SizedBox(height: HiCoachShape.space16),
              HcTextField(
                label: 'New password',
                controller: _new,
                enabled: !_sending,
                obscureText: true,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                errorText: _newError,
                onChanged: (_) {
                  if (_newError != null) setState(() => _newError = null);
                },
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: HiCoachShape.space4),
              Text('8 characters or more.', style: grey),
            ],
          ),
        ),
      ],
    );
  }
}
