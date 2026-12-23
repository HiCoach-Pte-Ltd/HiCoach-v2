import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hc_text_field.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/sign_out_button.dart';
import '../../core/widgets/whole_text.dart';

/// "+65 9123 4567" for a Singapore number; others as the API keeps them.
String whatsappNumberLabel(String number) {
  final sg = RegExp(r'^\+65(\d{4})(\d{4})$').firstMatch(number);
  return sg == null ? number : '+65 ${sg[1]} ${sg[2]}';
}

/// The person's WhatsApp number (spec, "Chat, 8 Dec 2026"). It is part of
/// signing up: a login without one sees this screen before anything else, and
/// the router moves on once it is saved. With [edit], it is opened from
/// Settings or the student's Account to change the number, and goes back
/// there ([back] when there is nothing to pop to).
///
/// Who sees the number is said for the side the person is on; someone new
/// hasn't said yet, so theirs covers both.
class WhatsappNumberScreen extends ConsumerStatefulWidget {
  const WhatsappNumberScreen({
    super.key,
    this.edit = false,
    this.back = Routes.settings,
  });

  final bool edit;
  final String back;

  @override
  ConsumerState<WhatsappNumberScreen> createState() =>
      _WhatsappNumberScreenState();
}

class _WhatsappNumberScreenState extends ConsumerState<WhatsappNumberScreen> {
  final _number = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionControllerProvider);
    final saved = session is SignedIn ? session.user.whatsappNumber : null;
    if (saved != null) _number.text = whatsappNumberLabel(saved);
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _leave() => context.canPop() ? context.pop() : context.go(widget.back);

  Future<void> _save() async {
    if (_number.text.trim().isEmpty) {
      setState(() => _error = 'Type your WhatsApp number.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .saveWhatsappNumber(_number.text);
      if (!mounted || !widget.edit) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('WhatsApp number saved')),
      );
      // Saving changes the session, which the router reads again. Leaving
      // before it has can bring this screen back (seen from Account).
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) _leave();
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
    final session = ref.watch(sessionControllerProvider);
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
              child: IntrinsicHeight(child: _form(context, session)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, SessionState session) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.edit)
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: 'Back',
              onPressed: _leave,
              icon: Icon(Symbols.chevron_left_rounded, color: c.ink),
            ),
          )
        else ...[
          const SizedBox(height: HiCoachShape.space8),
          const Align(alignment: Alignment.centerLeft, child: HiCoachLockup()),
        ],
        const SizedBox(height: HiCoachShape.space32),
        Semantics(
          header: true,
          child: HcWholeWords(
            'Your WhatsApp number',
            style: HiCoachText.title1.copyWith(color: c.ink),
            width: MediaQuery.sizeOf(context).width - 2 * HiCoachShape.margin,
          ),
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(switch (session is SignedIn ? session.side : null) {
          Side.coach =>
            'Your students use it to reach you, and to send you '
                'photos and videos on WhatsApp. Only students with a '
                "lesson or a chat with you can see it. It isn't on "
                'your booking page.',
          Side.student =>
            'Your coach uses it to reach you about your lessons, and '
                'to send photos and videos on WhatsApp. Only coaches '
                'you have a lesson or a chat with, and HiCoach, can '
                'see it.',
          null =>
            'Coaches and students use it to reach each other about '
                'lessons, and to send photos and videos on WhatsApp. '
                'Only people you have a lesson or a chat with, and '
                'HiCoach, can see it.',
        }, style: HiCoachText.bodyText.copyWith(color: c.grey)),
        const SizedBox(height: HiCoachShape.space24),
        HcTextField(
          label: 'WhatsApp number',
          controller: _number,
          enabled: !_sending,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          textInputAction: TextInputAction.done,
          maxLength: 30,
          errorText: _error,
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: HiCoachShape.space8),
        Text(
          'For a number outside Singapore, start with the country '
          'code, like +60.',
          style: HiCoachText.caption.copyWith(color: c.grey),
        ),
        const Spacer(),
        FilledButton(
          onPressed: _sending ? null : _save,
          child: Text(widget.edit ? 'Save' : 'Continue'),
        ),
        if (!widget.edit) ...[
          const SizedBox(height: HiCoachShape.space12),
          SignOutButton(enabled: !_sending),
        ],
        const SizedBox(height: HiCoachShape.space16),
      ],
    );
  }
}
