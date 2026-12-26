import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart' as google_web;
import 'package:web/web.dart' as web;

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import 'browser_sign_in_stub.dart' show AppleScript;
import 'social_sign_in.dart' show SignInNotLoaded, answersNonce, newNonce;

export 'browser_sign_in_stub.dart' show AppleScript;

const _appleUrl =
    'https://appleid.cdn-apple.com/appleauth/static/jsapi/appleid/1/en_US/appleid.auth.js';

AppleScript? _apple;

AppleScript appleScriptState() => _apple ?? AppleScript.loading;

/// Fetches Apple's script once; again only after it was blocked.
void loadAppleScript() {
  if (_apple == AppleScript.loading || _apple == AppleScript.ready) return;
  _apple = AppleScript.loading;
  final script = web.HTMLScriptElement()
    ..src = _appleUrl
    ..async = true
    ..onload = ((web.Event _) {
      // Some ad blockers put an empty script in its place, which loads.
      _apple = globalContext.has('AppleID')
          ? AppleScript.ready
          : AppleScript.blocked;
    }).toJS
    ..onerror = ((web.Event _) {
      _apple = AppleScript.blocked;
    }).toJS;
  web.document.head!.appendChild(script);
}

/// Google takes its settings once for each time the page is opened, so this is
/// the nonce of every Google sign-in until the page is opened again.
final _nonce = newNonce();
Future<void>? _started;

Widget googleButton({
  required String clientId,
  required double width,
  required ValueChanged<String?> onAnswer,
}) => _GoogleButton(clientId: clientId, width: width, onAnswer: onAnswer);

class _GoogleButton extends StatefulWidget {
  const _GoogleButton({
    required this.clientId,
    required this.width,
    required this.onAnswer,
  });

  final String clientId;
  final double width;
  final ValueChanged<String?> onAnswer;

  @override
  State<_GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<_GoogleButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _answers;
  Timer? _late;
  bool _ready = false;
  bool _overdue = false;

  @override
  void initState() {
    super.initState();
    _answers = GoogleSignIn.instance.authenticationEvents.listen((event) {
      if (event is! GoogleSignInAuthenticationEventSignIn) return;
      final token = event.user.authentication.idToken;
      widget.onAnswer(
        token != null && answersNonce(token, _nonce) ? token : null,
      );
    }, onError: (Object _) => widget.onAnswer(null));
    // Google's script never says that it was blocked: it just doesn't come.
    _late = Timer(const Duration(seconds: 8), () {
      if (!_ready) setState(() => _overdue = true);
    });
    (_started ??= GoogleSignIn.instance.initialize(
      clientId: widget.clientId,
      nonce: _nonce,
    )).then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _late?.cancel();
    _answers?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready && _overdue) {
      return Text(
        SignInNotLoaded.sentence('Google'),
        style: HiCoachText.label.copyWith(color: context.colors.greyOnDark),
      );
    }
    // Google's button is 40 high; the same room is kept while it loads.
    return SizedBox(
      width: widget.width,
      height: 44,
      child: _ready
          ? google_web.renderButton(
              configuration: google_web.GSIButtonConfiguration(
                // Left out, the plugin sends Google the word "null".
                type: google_web.GSIButtonType.standard,
                theme: google_web.GSIButtonTheme.outline,
                size: google_web.GSIButtonSize.large,
                text: google_web.GSIButtonText.continueWith,
                minimumWidth: widget.width,
                locale: 'en',
              ),
            )
          : null,
    );
  }
}
