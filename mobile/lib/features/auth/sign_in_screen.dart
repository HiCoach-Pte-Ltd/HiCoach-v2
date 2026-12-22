import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
import '../../core/widgets/ink_band.dart';
import 'court_rally.dart';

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
    EmailCodeNeeded? codeNeeded;
    try {
      if (provider == _Provider.google) {
        await session.signInWithGoogle();
      } else {
        await session.signInWithApple();
      }
    } on GooglePasswordNeeded catch (e) {
      passwordNeeded = e;
    } on EmailCodeNeeded catch (e) {
      codeNeeded = e;
    } on ApiError catch (e) {
      message = switch (e.code) {
        // The second and third come from asking for an emailed code.
        'sign_in_another_way' ||
        'too_many_tries' ||
        'sign_in_again' ||
        'account_switched_off' => e.message,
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
    } else if (codeNeeded != null) {
      // Comes back with the API's words when the sign-in has to start again.
      final startAgain = await context.push<String>(
        Routes.signInCode,
        extra: codeNeeded,
      );
      if (startAgain != null && mounted) {
        setState(() => _message = startAgain);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // In the browser, Google and Apple sign-in are not set up yet: existing
    // coaches sign in with email until they are.
    final web = ref.watch(isWebProvider);
    // Why the last session ended, when the API said so (the account has been
    // closed or switched off), until a sign-in here fails.
    final session = ref.watch(sessionControllerProvider);
    final message = switch ((_message, session)) {
      (final error?, _) => _Message(error, color: c.danger),
      (_, SignedOut(:final notice?)) => _Message(notice, color: c.ink),
      _ => null,
    };
    // All Ink: the welcome is one dark area, ready for the looping coach
    // video behind the top half.
    return Scaffold(
      backgroundColor: c.ink,
      // At large text the two halves are taller than a small phone: the
      // whole screen scrolls, and the hero takes what is left otherwise.
      body: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                children: [
                  Expanded(
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: lightStatusBar,
                      child: _Hero(),
                    ),
                  ),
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
                            ? _webOptions(context, message)
                            : [
                                Text(
                                  'Sign in or create an account',
                                  style: HiCoachText.title2.copyWith(
                                    color: c.paper,
                                  ),
                                ),
                                const SizedBox(height: HiCoachShape.space4),
                                Text(
                                  'New to HiCoach? Start with Google or Apple.',
                                  style: HiCoachText.label.copyWith(
                                    color: c.greyOnDark,
                                  ),
                                ),
                                const SizedBox(height: HiCoachShape.space16),
                                FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _continueWith(_Provider.google),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: c.paper,
                                    foregroundColor: c.ink,
                                    disabledBackgroundColor: c.ink2,
                                    disabledForegroundColor: c.greyOnDark,
                                  ),
                                  child: const Text('Continue with Google'),
                                ),
                                if (_showApple) ...[
                                  const SizedBox(height: HiCoachShape.space12),
                                  OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _continueWith(_Provider.apple),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: c.ink2,
                                      foregroundColor: c.paper,
                                      disabledForegroundColor: c.greyOnDark,
                                      side: BorderSide(color: c.lineDark),
                                    ),
                                    child: const Text('Continue with Apple'),
                                  ),
                                ],
                                if (message != null) ...[
                                  const SizedBox(height: HiCoachShape.space12),
                                  message,
                                ],
                                const SizedBox(height: HiCoachShape.space16),
                                Text(
                                  'Already use an email and password?',
                                  textAlign: TextAlign.center,
                                  style: HiCoachText.label.copyWith(
                                    color: c.greyOnDark,
                                  ),
                                ),
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => context.push(Routes.signInEmail),
                                  style: TextButton.styleFrom(
                                    foregroundColor: c.emerald400,
                                  ),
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
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _webOptions(BuildContext context, Widget? message) {
    final c = context.colors;
    return [
      Text('Sign in', style: HiCoachText.title2.copyWith(color: c.paper)),
      const SizedBox(height: HiCoachShape.space4),
      Text(
        'Use the email and password you use for HiCoach. Google and Apple '
        'sign-in are coming to the browser.',
        style: HiCoachText.label.copyWith(color: c.greyOnDark),
      ),
      const SizedBox(height: HiCoachShape.space16),
      FilledButton(
        onPressed: () => context.push(Routes.signInEmail),
        child: const Text('Sign in with email'),
      ),
      if (message != null) ...[
        const SizedBox(height: HiCoachShape.space12),
        message,
      ],
      const SizedBox(height: HiCoachShape.space8),
      const _Terms(),
    ];
  }
}

/// What went wrong, in Danger, or why the last session ended, in Ink. On
/// Paper: both are too dark to read on Ink.
class _Message extends StatelessWidget {
  const _Message(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space12),
      decoration: BoxDecoration(
        color: c.paper,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: HiCoachText.label.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _Terms extends StatelessWidget {
  const _Terms();

  @override
  Widget build(BuildContext context) => Text(
    'By continuing you agree to our terms and privacy policy.',
    textAlign: TextAlign.center,
    style: HiCoachText.caption.copyWith(color: context.colors.greyOnDark),
  );
}

/// The top half: the lockup, then what HiCoach does for a coach's business,
/// over a court with a ball that plays one rally and then rests
/// (docs/requirements.md, "Coach welcome screen").
class _Hero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        const HcCourtRally(),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              HiCoachShape.space24,
              HiCoachShape.space32,
              HiCoachShape.space24,
              HiCoachShape.space8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const HiCoachLockup(reversed: true, wordmarkSize: 26),
                // The rally plays in the space between.
                const Spacer(),
                const SizedBox(height: HiCoachShape.space40),
                Semantics(
                  header: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your lessons.',
                        style: HiCoachText.displayLarge.copyWith(
                          color: c.paper,
                        ),
                      ),
                      Text(
                        'Your business.',
                        style: HiCoachText.displayLarge.copyWith(
                          color: c.paper,
                        ),
                      ),
                      Text(
                        'Full control.',
                        style: HiCoachText.displayLarge.copyWith(
                          color: c.emerald400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: HiCoachShape.space12),
                Text(
                  'Book more lessons, get paid for every one, and '
                  'grow what you earn.',
                  style: HiCoachText.bodyText.copyWith(color: c.greyOnDark),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
