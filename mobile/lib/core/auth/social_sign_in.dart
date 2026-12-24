import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Widget;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'browser_sign_in_stub.dart'
    if (dart.library.js_interop) 'browser_sign_in_web.dart';

/// Build-time settings for the two social providers
/// (`--dart-define=NAME=value`; see mobile/README.md).
const googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
const appleServiceId = String.fromEnvironment('APPLE_SERVICE_ID');

/// Android only: the backend callback Apple's web sign-in returns to
/// (`https://<api host>/api/v1/sessions/apple/callback`).
const appleRedirectUri = String.fromEnvironment('APPLE_REDIRECT_URI');

/// Whether Apple sign-in can run on [platform] with these settings.
/// iOS needs the service id (as before); Android also needs the redirect URI
/// (it uses Apple's web sign-in); nothing else supports it.
bool appleConfiguredFor({
  required TargetPlatform platform,
  required String serviceId,
  required String redirectUri,
}) => switch (platform) {
  TargetPlatform.iOS => serviceId.isNotEmpty,
  TargetPlatform.android => serviceId.isNotEmpty && redirectUri.isNotEmpty,
  _ => false,
};

/// Web sign-in options: Android only (iOS uses the native sheet, which takes none).
WebAuthenticationOptions? appleWebOptionsFor({
  required TargetPlatform platform,
  required String serviceId,
  required String redirectUri,
}) => platform == TargetPlatform.android
    ? WebAuthenticationOptions(
        clientId: serviceId,
        redirectUri: Uri.parse(redirectUri),
      )
    : null;

/// The call to the plugin, replaceable in tests.
typedef AppleCredentialFetcher =
    Future<AuthorizationCredentialAppleID> Function({
      required List<AppleIDAuthorizationScopes> scopes,
      WebAuthenticationOptions? webAuthenticationOptions,
      String? nonce,
      String? state,
    });

/// A word nobody can guess, sent along with a sign-in in the browser. Google
/// and Apple write it into their answer, so an answer made for someone else's
/// sign-in is told apart ([answersNonce]).
String newNonce() {
  final random = Random.secure();
  return base64Url.encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
}

/// Whether [idToken] was made for the sign-in that sent [nonce]. Who made the
/// token is the server's to check, not this.
bool answersNonce(String idToken, String nonce) {
  final parts = idToken.split('.');
  if (parts.length != 3) return false;
  try {
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return claims is Map && claims['nonce'] == nonce;
  } on FormatException {
    return false;
  }
}

/// Google's or Apple's part of the sign-in page isn't there: still on its way,
/// or [blocked] (an ad blocker, or no connection).
class SignInNotLoaded implements Exception {
  const SignInNotLoaded({required this.blocked});

  final bool blocked;

  /// What the page says for "Google" or "Apple", as hicoach.app says it.
  static String sentence(String name) =>
      "Signing in with $name didn't load. Check your connection, or turn off "
      'your ad blocker for this page, then open it again.';
}

/// What Apple hands back: the token the API verifies, the person's name (Apple
/// only sends it the first time), and the one-time code the API can trade for
/// what ends the sign-in at Apple when the account closes, with the return
/// address it was asked for with (none on an iPhone).
class AppleSignInResult {
  const AppleSignInResult({
    required this.identityToken,
    this.name,
    this.authorizationCode,
    this.redirectUri,
  });

  final String identityToken;
  final String? name;
  final String? authorizationCode;
  final String? redirectUri;
}

/// Google and Apple sign-in behind one small interface, so tests use fakes.
/// A method returns null when the person cancels.
abstract class SocialSignIn {
  /// False when this build has no Google client id.
  bool get googleConfigured;

  /// False when this build lacks the Apple settings for this platform.
  bool get appleConfigured;

  Future<String?> googleIdToken();

  Future<AppleSignInResult?> apple();

  /// Browser only: fetches Apple's script, so that a press can open Apple's
  /// window at once. A browser stops one that comes later.
  void prepareBrowser();

  /// Browser only: Google's own button, the one way Google lets a page sign
  /// someone in. [onAnswer] gets the ID token, or null for an answer that
  /// isn't this page's, or that failed.
  Widget googleBrowserButton({
    required double width,
    required ValueChanged<String?> onAnswer,
  });
}

/// The real thing, using the google_sign_in and sign_in_with_apple plugins.
class PluginSocialSignIn implements SocialSignIn {
  PluginSocialSignIn({
    this.platform,
    this.serviceId = appleServiceId,
    this.redirectUri = appleRedirectUri,
    this.web = kIsWeb,
    AppleCredentialFetcher? appleCredential,
    AppleScript Function()? appleScript,
  }) : _appleScript = appleScript ?? appleScriptState,
       _appleCredential =
           appleCredential ?? SignInWithApple.getAppleIDCredential;

  /// Defaults to the running platform; tests set it.
  final TargetPlatform? platform;
  final String serviceId;
  final String redirectUri;

  /// The browser build, whatever phone or computer it is on.
  final bool web;
  final AppleCredentialFetcher _appleCredential;
  final AppleScript Function() _appleScript;
  bool _googleStarted = false;

  TargetPlatform get _target => platform ?? defaultTargetPlatform;

  @override
  bool get googleConfigured => googleClientId.isNotEmpty;

  @override
  bool get appleConfigured => web
      ? serviceId.isNotEmpty
      : appleConfiguredFor(
          platform: _target,
          serviceId: serviceId,
          redirectUri: redirectUri,
        );

  @override
  void prepareBrowser() {
    if (web && appleConfigured) loadAppleScript();
  }

  @override
  Widget googleBrowserButton({
    required double width,
    required ValueChanged<String?> onAnswer,
  }) =>
      googleButton(clientId: googleClientId, width: width, onAnswer: onAnswer);

  @override
  Future<String?> googleIdToken() async {
    final google = GoogleSignIn.instance;
    if (!_googleStarted) {
      // The same (server) client id on every platform, so the ID token's
      // audience is the one the API expects.
      await google.initialize(serverClientId: googleClientId);
      _googleStarted = true;
    }
    try {
      final account = await google.authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  @override
  Future<AppleSignInResult?> apple() async {
    final WebAuthenticationOptions? options;
    String? nonce, state;
    if (web) {
      final script = _appleScript();
      if (script != AppleScript.ready) {
        throw SignInNotLoaded(blocked: script == AppleScript.blocked);
      }
      nonce = newNonce();
      state = newNonce();
      // Apple's window hands its answer to this page only, and refuses an
      // address that isn't registered with it (docs/deploy/joshua-steps.md, X).
      options = WebAuthenticationOptions(
        clientId: serviceId,
        redirectUri: Uri.base.resolve('/'),
      );
    } else {
      options = appleWebOptionsFor(
        platform: _target,
        serviceId: serviceId,
        redirectUri: redirectUri,
      );
    }
    try {
      final credential = await _appleCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        webAuthenticationOptions: options,
        nonce: nonce,
        state: state,
      );
      final token = credential.identityToken;
      if (token == null) return null;
      if (nonce != null &&
          (credential.state != state || !answersNonce(token, nonce))) {
        throw const FormatException("Apple's answer isn't for this sign-in");
      }
      final name = [
        credential.givenName,
        credential.familyName,
      ].whereType<String>().where((p) => p.isNotEmpty).join(' ');
      return AppleSignInResult(
        identityToken: token,
        name: name.isEmpty ? null : name,
        authorizationCode: credential.authorizationCode,
        redirectUri: options?.redirectUri.toString(),
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    } on SignInWithAppleCredentialsException catch (e) {
      // How the browser says it: Apple's own word, at the end of a sentence.
      if (_closed.any(e.message.endsWith)) return null;
      rethrow;
    }
  }

  static const _closed = ['popup_closed_by_user', 'user_cancelled_authorize'];
}
