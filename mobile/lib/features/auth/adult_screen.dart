import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';

/// Someone new signed in with Google or Apple: they tick that they are 18 or
/// over before HiCoach makes the account (docs/requirements.md, "Sign-in").
/// Leaving this screen keeps nothing about them. Pops with `true` when Google
/// or Apple's sign-in itself was refused (it ran out): it has to start again
/// from Sign in.
class AdultScreen extends ConsumerStatefulWidget {
  const AdultScreen({super.key, required this.pending});

  final AdultNeeded pending;

  @override
  ConsumerState<AdultScreen> createState() => _AdultScreenState();
}

class _AdultScreenState extends ConsumerState<AdultScreen> {
  bool _adult = false;
  bool _sending = false;
  String? _error;

  Future<void> _make() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    String? error;
    try {
      await widget.pending.make();
    } on ApiError catch (e) {
      if (e.code == 'invalid_token') {
        if (mounted) context.pop(true);
        return;
      }
      error = e.code == 'network_error'
          ? e.message
          : 'Something went wrong. Try again.';
    } on Object {
      error = 'Something went wrong. Try again.';
    }
    // On success the router has already moved on and this screen is gone.
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.pop()),
        title: const Text('Make your account'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HiCoachShape.margin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Only people of 18 and over have their own sign-in.',
                style: HiCoachText.bodyText.copyWith(color: c.ink),
              ),
              const SizedBox(height: HiCoachShape.space12),
              CheckboxListTile(
                value: _adult,
                onChanged: _sending
                    ? null
                    : (on) => setState(() => _adult = on == true),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                activeColor: c.emerald700,
                title: Text(
                  "I'm 18 or over",
                  style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                ),
              ),
              if (_error case final error?) ...[
                const SizedBox(height: HiCoachShape.space12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: HiCoachText.label.copyWith(
                      color: c.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: HiCoachShape.space24),
              FilledButton(
                onPressed: _adult && !_sending ? _make : null,
                child: const Text('Make my account'),
              ),
              const SizedBox(height: HiCoachShape.space24),
              Text(
                'Under 18? A parent makes the account and adds you as their '
                'child.',
                style: HiCoachText.bodyText.copyWith(color: c.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
