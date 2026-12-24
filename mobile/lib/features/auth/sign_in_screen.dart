import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../app/web_links.dart' show webHost;
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/auth/social_sign_in.dart' show SignInNotLoaded;
import '../../core/sharing/sharing.dart';
import '../../core/widgets/hicoach_logo.dart';
import '../../core/widgets/ink_band.dart';
import '../../core/widgets/pressable.dart';
import 'court_rally.dart';

/// Sign in or create an account: Google, Apple, or email for existing users.
/// Once signed in, the router moves the person on.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.linkWaits = false});

  /// A hicoach.app link was tapped, and its page opens after signing in.
  final bool linkWaits;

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

  @override
  void initState() {
    super.initState();
    if (ref.read(isWebProvider)) {
      ref.read(socialSignInProvider).prepareBrowser();
    }
  }

  /// Google's own button in the browser has answered; null when the answer
  /// can't be used.
  void _googleAnswered(String? idToken) {
    // Google's button is Google's to draw, so it can't be switched off while a
    // sign-in is being checked.
    if (!mounted || _busy) return;
    if (idToken == null) {
      setState(() => _message = "Google sign-in didn't work. Try again.");
    } else {
      _continueWith(_Provider.google, googleAnswer: idToken);
    }
  }

  Future<void> _continueWith(_Provider provider, {String? googleAnswer}) async {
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
    AdultNeeded? adultNeeded;
    try {
      if (provider == _Provider.google) {
        await session.signInWithGoogle(answer: googleAnswer);
      } else {
        await session.signInWithApple();
      }
    } on GooglePasswordNeeded catch (e) {
      passwordNeeded = e;
    } on EmailCodeNeeded catch (e) {
      codeNeeded = e;
    } on AdultNeeded catch (e) {
      adultNeeded = e;
    } on ApiError catch (e) {
      message = switch (e.code) {
        'provider_unavailable' =>
          "$name sign-in isn't available right now. Try again in a minute.",
        'invalid_token' => "$name sign-in didn't work. Try again.",
        // The server's own sentence, also for a refusal added after this app was built.
        _ => e.message,
      };
    } on SignInNotLoaded catch (e) {
      message = e.blocked
          ? SignInNotLoaded.sentence(name)
          : "$name's sign-in is still loading. Try again in a moment.";
    } on Object {
      // The plugin failed before reaching the API (no Google account on the
      // phone, no signal, the system sheet was unavailable, ...).
      message =
          "$name sign-in didn't work. Check your connection and try again.";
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
    } else if (adultNeeded != null) {
      final refused = await context.push<bool>(
        Routes.signInAdult,
        extra: adultNeeded,
      );
      if (refused == true && mounted) {
        setState(() => _message = "$name sign-in didn't work. Try again.");
      }
    }
  }

  /// The terms or the privacy policy, on hicoach.app.
  Future<void> _openPage(String path) async {
    var opened = false;
    try {
      opened = await ref.read(sharingProvider).open(Uri.https(webHost, path));
    } on Object {
      // Nothing on the phone opens the page.
    }
    if (!mounted) return;
    setState(
      () => _message = opened
          ? null
          : "Couldn't open the page. You can read it at $webHost$path.",
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
                                if (widget.linkWaits) ...[
                                  const SizedBox(height: HiCoachShape.space4),
                                  Text(
                                    'Your link opens once you sign in.',
                                    style: HiCoachText.bodyText.copyWith(
                                      color: c.paper,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: HiCoachShape.space4),
                                Text(
                                  'New student or coach? Start with Google or '
                                  'Apple.',
                                  style: HiCoachText.label.copyWith(
                                    color: c.greyOnDark,
                                  ),
                                ),
                                const SizedBox(height: HiCoachShape.space4),
                                // For the first three months after the move
                                // (docs/requirements.md, "Coach welcome screen").
                                Text(
                                  'Had the old HiCoach app? Sign in the same way '
                                  'as before.',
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
                                    style: _onInk(c),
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
                                _Terms(onOpen: _openPage),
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

  /// In the browser, Google and Apple each show only once this build has their
  /// id. Someone who joined with one that isn't there has no password to use,
  /// so they are told who to write to.
  List<Widget> _webOptions(BuildContext context, Widget? message) {
    final c = context.colors;
    final social = ref.watch(socialSignInProvider);
    final google = social.googleConfigured;
    final apple = social.appleConfigured;
    final here = [if (google) 'Google', if (apple) 'Apple'].join(' or ');
    final missing = [if (!google) 'Google', if (!apple) 'Apple'].join(' or ');
    final any = google || apple;
    final quiet = HiCoachText.label.copyWith(color: c.greyOnDark);
    // Google draws its button at most 400 wide; Apple's matches it.
    final width = math.min(
      400.0,
      MediaQuery.sizeOf(context).width - 2 * HiCoachShape.space20,
    );
    return [
      Text(
        any ? 'Sign in or create an account' : 'Sign in',
        style: HiCoachText.title2.copyWith(color: c.paper),
      ),
      const SizedBox(height: HiCoachShape.space4),
      if (any)
        Text('New student or coach? Start with $here.', style: quiet)
      else
        Text('Use the email and password you use for HiCoach.', style: quiet),
      if (missing.isNotEmpty) ...[
        const SizedBox(height: HiCoachShape.space4),
        Text(
          'Joined with $missing? Write to hello@hicoach.app to sign in here.',
          style: quiet,
        ),
      ],
      const SizedBox(height: HiCoachShape.space16),
      if (google)
        Center(
          child: social.googleBrowserButton(
            width: width,
            onAnswer: _googleAnswered,
          ),
        ),
      if (google && apple) const SizedBox(height: HiCoachShape.space12),
      if (apple)
        Center(
          child: SizedBox(
            width: width,
            child: OutlinedButton(
              onPressed: _busy ? null : () => _continueWith(_Provider.apple),
              style: _onInk(c),
              child: const Text('Continue with Apple'),
            ),
          ),
        ),
      if (any) ...[
        if (message != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          message,
        ],
        const SizedBox(height: HiCoachShape.space16),
        Text(
          'Already use an email and password?',
          textAlign: TextAlign.center,
          style: quiet,
        ),
        TextButton(
          onPressed: _busy ? null : () => context.push(Routes.signInEmail),
          style: TextButton.styleFrom(foregroundColor: c.emerald400),
          child: const Text('Sign in with email'),
        ),
      ] else ...[
        FilledButton(
          onPressed: () => context.push(Routes.signInEmail),
          child: const Text('Sign in with email'),
        ),
        if (message != null) ...[
          const SizedBox(height: HiCoachShape.space12),
          message,
        ],
      ],
      const SizedBox(height: HiCoachShape.space8),
      _Terms(onOpen: _openPage),
    ];
  }

  ButtonStyle _onInk(HiCoachColors c) => OutlinedButton.styleFrom(
    backgroundColor: c.ink2,
    foregroundColor: c.paper,
    disabledForegroundColor: c.greyOnDark,
    side: BorderSide(color: c.lineDark),
  );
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

/// "By continuing you agree to our terms and privacy policy.", word for word
/// (legal text), with the two pages as links. Each link is at least 44 by 44,
/// which is what keeps its line this tall.
class _Terms extends StatelessWidget {
  const _Terms({required this.onOpen});

  /// Opens a page of hicoach.app, by its path.
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final style = HiCoachText.caption.copyWith(
      color: context.colors.greyOnDark,
    );
    // Where the sentence wraps, its lines close up by the empty space above
    // the link's words, never over the words.
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    // A screen reader goes by where things start, and the links start above
    // the words beside them: the sentence's own order is given.
    Widget at(double order, Widget child) =>
        Semantics(sortKey: OrdinalSortKey(order), child: child);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: math.min(0, (lineHeight - _TermsLink.size) / 2),
        children: [
          at(
            0,
            Text(
              'By continuing you agree to our',
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
          at(1, _TermsLink('terms', onTap: () => onOpen('/terms'))),
          at(2, Text('and', style: style)),
          // The full stop stays with the last word when the line wraps.
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: at(
                  3,
                  _TermsLink(
                    'privacy policy',
                    endsSentence: true,
                    onTap: () => onOpen('/privacy'),
                  ),
                ),
              ),
              at(4, Text('.', style: style)),
            ],
          ),
        ],
      ),
    );
  }
}

class _TermsLink extends StatelessWidget {
  const _TermsLink(
    this.label, {
    required this.onTap,
    this.endsSentence = false,
  });

  /// The least width and height a link takes a tap in.
  static const size = 44.0;

  final String label;
  final VoidCallback onTap;

  /// Nothing but a full stop follows, so there is no space after it.
  final bool endsSentence;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      link: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        onDark: true,
        radius: BorderRadius.circular(HiCoachShape.radiusSm),
        builder: (context, pressed) => ConstrainedBox(
          constraints: const BoxConstraints(minWidth: size, minHeight: size),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: EdgeInsets.only(
                left: HiCoachShape.space4,
                right: endsSentence ? 0 : HiCoachShape.space4,
              ),
              child: Text(
                label,
                style: HiCoachText.caption.copyWith(
                  color: pressed ? c.paper : c.emerald400,
                  decoration: TextDecoration.underline,
                  decorationColor: pressed ? c.paper : c.emerald400,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
                  // Three whole lines of one size: with very large text or on a
                  // small phone they are drawn smaller, never broken inside
                  // a word ("Booked a / nd paid.").
                  child: Padding(
                    // Ends before the ball at rest, also on narrow phones.
                    padding: const EdgeInsets.only(right: HiCoachShape.space40),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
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
                            'Booked and paid.',
                            style: HiCoachText.displayLarge.copyWith(
                              color: c.paper,
                            ),
                          ),
                          Text(
                            'All in one place.',
                            style: HiCoachText.displayLarge.copyWith(
                              color: c.emerald400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: HiCoachShape.space12),
                Text(
                  'Find a coach and book. Or teach, and get paid for every '
                  'lesson.',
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
