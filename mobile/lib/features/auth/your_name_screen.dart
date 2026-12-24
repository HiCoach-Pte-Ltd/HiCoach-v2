import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/sign_out_button.dart';
import 'whatsapp_number_screen.dart' show SignUpLogo;

/// "Your name": asked once of a login without a name, moved from the old app
/// (v1 findings, 9.14) or new with Google or Apple, right after signing in and
/// before the WhatsApp number.
/// The router moves on once it is saved. The server checks the name and says
/// why it refuses one.
class YourNameScreen extends ConsumerStatefulWidget {
  const YourNameScreen({super.key});

  @override
  ConsumerState<YourNameScreen> createState() => _YourNameScreenState();
}

class _YourNameScreenState extends ConsumerState<YourNameScreen> {
  final _name = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Type your name.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(sessionControllerProvider.notifier).saveName(_name.text);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) {
        setState(() => _error = unreadableAnswer);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => HcInnerPage(
    band: const HcPageBand(
      onBack: null,
      lead: SignUpLogo(),
      title: 'Your name',
      about:
          "HiCoach doesn't have your name yet. "
          'Coaches and students see it on lessons and in chat.',
    ),
    children: [
      HcTextField(
        label: 'Name',
        controller: _name,
        enabled: !_sending,
        keyboardType: TextInputType.name,
        autofillHints: const [AutofillHints.name],
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        maxLength: 80,
        errorText: _error,
        onSubmitted: (_) => _save(),
      ),
      const SizedBox(height: HiCoachShape.space24),
      FilledButton(
        onPressed: _sending ? null : _save,
        child: const Text('Continue'),
      ),
      const SizedBox(height: HiCoachShape.space12),
      SignOutButton(enabled: !_sending),
    ],
  );
}
