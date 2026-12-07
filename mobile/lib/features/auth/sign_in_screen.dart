import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/hicoach_logo.dart';

/// Sign in or create an account: Google, Apple, or email for existing users.
/// Once signed in, the router moves the person on.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

enum _Provider { google, apple }

class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool _busy = false;
  String? _message;

  // iOS always offers Apple (a tap says if the build lacks it); Android only
  // when this build has the web sign-in settings; no other platform has it.
  bool get _showApple => switch (defaultTargetPlatform) {
    TargetPlatform.iOS => true,
    TargetPlatform.android => ref.watch(socialSignInProvider).appleConfigured,
    _ => false,
  };

  Future<void> _continueWith(_Provider provider) async {
    final social = ref.read(socialSignInProvider);
    final name = provider == _Provider.google ? 'Google' : 'Apple';
    final configured = provider == _Provider.google
        ? social.googleConfigured
        : social.appleConfigured;
    if (!configured) {
      setState(
        () => _message = "$name sign-in isn't set up in this build yet.",
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final session = ref.read(sessionControllerProvider.notifier);
    String? message;
    GooglePasswordNeeded? passwordNeeded;
    try {
      if (provider == _Provider.google) {
        await session.signInWithGoogle();
      } else {
        await session.signInWithApple();
      }
    } on GooglePasswordNeeded catch (e) {
      passwordNeeded = e;
    } on ApiError catch (e) {
      message = switch (e.code) {
        'sign_in_another_way' => e.message,
        'provider_unavailable' =>
          "$name sign-in isn't available right now. Try again in a minute.",
        'invalid_token' => "$name sign-in didn't work. Try again.",
        'network_error' => e.message,
        _ => 'Something went wrong. Try again.',
      };
    } on Object {
      // The plugin failed before reaching the API (no Google account on the
      // phone, the system sheet was unavailable, ...).
      message = "$name sign-in didn't work. Try again.";
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
    if (passwordNeeded != null) {
      final googleRefused = await context.push<bool>(
        Routes.signInGooglePassword,
        extra: passwordNeeded,
      );
      if (googleRefused == true && mounted) {
        setState(() => _message = "$name sign-in didn't work. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // In the browser, Google and Apple sign-in are not set up yet: existing
    // coaches sign in with email until they are.
    final web = ref.watch(isWebProvider);
    return Scaffold(
      backgroundColor: c.paper,
      body: Column(
        children: [
          Expanded(child: _Hero()),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                HiCoachShape.space20,
                HiCoachShape.space24,
                HiCoachShape.space20,
                HiCoachShape.space16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: web
                    ? _webOptions(context)
                    : [
                        Text(
                          'Sign in or create an account',
                          style: HiCoachText.title2,
                        ),
                        const SizedBox(height: HiCoachShape.space4),
                        Text(
                          'New to HiCoach? Start with Google or Apple.',
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                        const SizedBox(height: HiCoachShape.space16),
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _continueWith(_Provider.google),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: c.paper,
                          ),
                          child: const Text('Continue with Google'),
                        ),
                        if (_showApple) ...[
                          const SizedBox(height: HiCoachShape.space12),
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _continueWith(_Provider.apple),
                            style: FilledButton.styleFrom(
                              backgroundColor: c.ink,
                              foregroundColor: c.paper,
                              disabledBackgroundColor: c.paper2,
                              disabledForegroundColor: c.grey,
                            ),
                            child: const Text('Continue with Apple'),
                          ),
                        ],
                        if (_message != null) ...[
                          const SizedBox(height: HiCoachShape.space12),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _message!,
                              textAlign: TextAlign.center,
                              style: HiCoachText.label.copyWith(
                                color: c.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: HiCoachShape.space16),
                        Text(
                          'Already use an email and password?',
                          textAlign: TextAlign.center,
                          style: HiCoachText.label.copyWith(color: c.grey),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => context.push(Routes.signInEmail),
                          child: const Text('Sign in with email'),
                        ),
                        const SizedBox(height: HiCoachShape.space8),
                        const _Terms(),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _webOptions(BuildContext context) {
    final c = context.colors;
    return [
      Text('Sign in', style: HiCoachText.title2),
      const SizedBox(height: HiCoachShape.space4),
      Text(
        'Use the email and password you use for HiCoach. Google and Apple '
        'sign-in are coming to the browser.',
        style: HiCoachText.label.copyWith(color: c.grey),
      ),
      const SizedBox(height: HiCoachShape.space16),
      FilledButton(
        onPressed: () => context.push(Routes.signInEmail),
        child: const Text('Sign in with email'),
      ),
      const SizedBox(height: HiCoachShape.space8),
      const _Terms(),
    ];
  }
}

class _Terms extends StatelessWidget {
  const _Terms();

  @override
  Widget build(BuildContext context) => Text(
    'By continuing you agree to our terms and privacy policy.',
    textAlign: TextAlign.center,
    style: HiCoachText.caption.copyWith(color: context.colors.grey),
  );
}

/// The Ink top half: lockup, tagline and what the app is for.
class _Hero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space24,
        HiCoachShape.space24,
        HiCoachShape.space24,
        HiCoachShape.space24,
      ),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(HiCoachShape.radiusLg),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: HiCoachShape.space24),
              const HiCoachLockup(reversed: true, wordmarkSize: 26),
              const SizedBox(height: HiCoachShape.space40),
              Text(
                'Coach more.',
                style: HiCoachText.displayLarge.copyWith(color: c.paper),
              ),
              Text(
                'Chase less.',
                style: HiCoachText.displayLarge.copyWith(color: c.emerald400),
              ),
              const SizedBox(height: HiCoachShape.space12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Text(
                  'Your lessons, students and payments in one place.',
                  style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
