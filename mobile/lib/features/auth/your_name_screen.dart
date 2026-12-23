import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/sign_out_button.dart';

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
        setState(
          () =>
              _error = 'The server sent something the app does not understand.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        // Fills the screen, and scrolls when large text needs more.
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(HiCoachShape.margin),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: box.maxHeight - 2 * HiCoachShape.margin,
              ),
              child: IntrinsicHeight(child: _form(context)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: HiCoachShape.space8),
        const Align(alignment: Alignment.centerLeft, child: HiCoachLockup()),
        const SizedBox(height: HiCoachShape.space32),
        Semantics(
          header: true,
          child: Text(
            'Your name',
            style: HiCoachText.title1.copyWith(color: c.ink),
          ),
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(
          "HiCoach doesn't have your name yet. "
          'Coaches and students see it on lessons and in chat.',
          style: HiCoachText.bodyText.copyWith(color: c.grey),
        ),
        const SizedBox(height: HiCoachShape.space24),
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
        // With the keyboard up the Spacer has nothing left.
        const SizedBox(height: HiCoachShape.space24),
        const Spacer(),
        FilledButton(
          onPressed: _sending ? null : _save,
          child: const Text('Continue'),
        ),
        const SizedBox(height: HiCoachShape.space12),
        SignOutButton(enabled: !_sending),
        const SizedBox(height: HiCoachShape.space16),
      ],
    );
  }
}
