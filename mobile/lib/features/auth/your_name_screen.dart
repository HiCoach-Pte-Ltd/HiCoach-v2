import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/sign_out_button.dart';
import '../settings/rates_screen.dart' show SettingsPage;
import 'whatsapp_number_screen.dart' show SignUpLogo;

/// "Your name": asked once of a login without a name, moved from the old app
/// (v1 findings, 9.14) or new with Google or Apple, right after signing in and
/// before the WhatsApp number.
/// The router moves on once it is saved. The server checks the name and says
/// why it refuses one. With [edit], it is opened from Settings or the student's
/// Account to change the name, and goes back there ([back] when there is
/// nothing to pop to).
class YourNameScreen extends ConsumerStatefulWidget {
  const YourNameScreen({
    super.key,
    this.edit = false,
    this.back = Routes.settings,
  });

  final bool edit;
  final String back;

  @override
  ConsumerState<YourNameScreen> createState() => _YourNameScreenState();
}

class _YourNameScreenState extends ConsumerState<YourNameScreen> {
  final _name = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionControllerProvider);
    if (widget.edit && session is SignedIn) _name.text = session.user.name;
  }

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
    final messenger = ScaffoldMessenger.of(context);
    final edit = widget.edit;
    try {
      await ref.read(sessionControllerProvider.notifier).saveName(_name.text);
      if (!edit) return;
      messenger.showSnackBar(const SnackBar(content: Text('Name saved.')));
      // As the WhatsApp number's screen: the router reads the session again
      // first, or leaving can bring this screen back.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && stillOpen(this)) leaveSaved(context, widget.back);
    } on Object catch (e) {
      if (saidOnceClosed(this, messenger, e)) return;
      setState(() => _error = refusalMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.edit) {
      final session = ref.watch(sessionControllerProvider);
      final coach = session is SignedIn && session.side == Side.coach;
      return SettingsPage(
        title: 'Your name',
        line: coach
            ? 'Students see it on your booking page, on lessons and in chat. '
                  'The link to your booking page stays the same.'
            : 'Your coach sees it on your lessons and in chat.',
        back: widget.back,
        action: _button('Save'),
        children: [_box()],
      );
    }
    return HcInnerPage(
      band: const HcPageBand(
        onBack: null,
        lead: SignUpLogo(),
        title: 'Your name',
        about:
            "HiCoach doesn't have your name yet. "
            'Coaches and students see it on lessons and in chat.',
      ),
      children: [
        _box(),
        const SizedBox(height: HiCoachShape.space24),
        _button('Continue'),
        const SizedBox(height: HiCoachShape.space12),
        SignOutButton(enabled: !_sending),
      ],
    );
  }

  Widget _box() => HcTextField(
    label: 'Name',
    controller: _name,
    enabled: !_sending,
    keyboardType: TextInputType.name,
    autofillHints: const [AutofillHints.name],
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.done,
    maxLength: 80,
    errorText: _error,
    // Being put right: what Save said no longer holds.
    onChanged: (_) {
      if (_error != null) setState(() => _error = null);
    },
    onSubmitted: (_) => _save(),
  );

  Widget _button(String label) =>
      FilledButton(onPressed: _sending ? null : _save, child: Text(label));
}
