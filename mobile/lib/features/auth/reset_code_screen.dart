import 'dart:async';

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

/// Forgotten password, step 2: the emailed code and a new password. Success
/// signs in like any other sign-in; the router then leaves this screen.
class ResetCodeScreen extends ConsumerStatefulWidget {
  const ResetCodeScreen({super.key, required this.email});

  final String email;

  @override
  ConsumerState<ResetCodeScreen> createState() => _ResetCodeScreenState();
}

class _ResetCodeScreenState extends ConsumerState<ResetCodeScreen> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _sending = false;
  String? _error;
  String? _note;

  /// The API makes at most one code a minute, so "Send a new code" waits 60
  /// seconds after each send, counting from the send that opened this screen.
  static const _resendWait = 60;
  int _resendIn = _resendWait;
  Timer? _resendTimer;

  @override
  void initState() {
    super.initState();
    _startResendWait();
  }

  void _startResendWait() {
    _resendTimer?.cancel();
    _resendIn = _resendWait;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _resendIn--);
      if (_resendIn <= 0) timer.cancel();
    });
  }

  String get _resendLabel {
    if (_resendIn <= 0) return 'Send a new code';
    final seconds = (_resendIn % 60).toString().padLeft(2, '0');
    return 'Send a new code in ${_resendIn ~/ 60}:$seconds';
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _canSave =>
      !_sending && _code.text.length == 6 && _password.text.isNotEmpty;

  SessionController get _session =>
      ref.read(sessionControllerProvider.notifier);

  Future<void> _save() async {
    if (!_canSave) return;
    await _run(
      () => _session.resetPassword(widget.email, _code.text, _password.text),
    );
  }

  Future<void> _sendNewCode() async {
    if (_sending || _resendIn > 0) return;
    final sent = await _run(() => _session.sendPasswordCode(widget.email));
    if (sent && mounted) {
      setState(() {
        _note = 'We sent a new code.';
        _startResendWait();
      });
    }
  }

  /// Runs [call] with the form disabled. Returns true when it worked; on an
  /// error shows its line. After a successful reset the router has already
  /// moved on and this screen is gone.
  Future<bool> _run(Future<void> Function() call) async {
    setState(() {
      _sending = true;
      _error = null;
      _note = null;
    });
    String? error;
    try {
      await call();
    } on ApiError catch (e) {
      // A code that didn't work is no use: clear it for the next one.
      if (e.code == 'invalid_code') _code.clear();
      error = switch (e.code) {
        // The API's own words: "That code didn't work. Ask for a new one.",
        // the password rule and "Too many tries. Try again in 15 minutes."
        'invalid_code' ||
        'invalid_password' ||
        'too_many_requests' ||
        'network_error' => e.message,
        _ => 'Something went wrong. Try again.',
      };
    } on Object {
      error = 'Something went wrong. Try again.';
    }
    if (!mounted) return false;
    setState(() {
      _sending = false;
      _error = error;
    });
    return error == null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
                Text(
                  'We sent a 6-digit code to ${widget.email}. '
                  'It works for 15 minutes.',
                  style: HiCoachText.bodyText.copyWith(color: c.ink),
                ),
                const SizedBox(height: HiCoachShape.space24),
                HcTextField(
                  label: 'Code',
                  controller: _code,
                  enabled: !_sending,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: HiCoachShape.space16),
                HcTextField(
                  label: 'New password',
                  controller: _password,
                  enabled: !_sending,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.newPassword],
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                ),
                if (_error != null || _note != null) ...[
                  const SizedBox(height: HiCoachShape.space12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error ?? _note!,
                      style: HiCoachText.label.copyWith(
                        color: _error != null ? c.danger : c.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: HiCoachShape.space24),
                FilledButton(
                  onPressed: _canSave ? _save : null,
                  child: const Text('Save and sign in'),
                ),
                const SizedBox(height: HiCoachShape.space12),
                TextButton(
                  onPressed: _sending || _resendIn > 0 ? null : _sendNewCode,
                  child: Text(_resendLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
