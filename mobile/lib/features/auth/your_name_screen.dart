import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/left_early.dart';
import '../../core/widgets/page_band.dart';
import '../../core/widgets/sign_out_button.dart';
import '../settings/rates_screen.dart' show SettingsPage;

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
    final c = context.colors;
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
        _box(),
        // With the keyboard up the Spacer has nothing left.
        const SizedBox(height: HiCoachShape.space24),
        const Spacer(),
        _button('Continue'),
        const SizedBox(height: HiCoachShape.space12),
        SignOutButton(enabled: !_sending),
        const SizedBox(height: HiCoachShape.space16),
      ],
    );
  }
}
