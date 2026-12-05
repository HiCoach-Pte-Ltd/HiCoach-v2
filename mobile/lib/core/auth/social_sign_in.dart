import 'dart:io' show Platform;

import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Build-time settings for the two social providers
/// (`--dart-define=NAME=value`; see mobile/README.md).
const googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
const appleServiceId = String.fromEnvironment('APPLE_SERVICE_ID');
const appleRedirectUri = String.fromEnvironment('APPLE_REDIRECT_URI');

/// What Apple hands back: the token the API verifies, and the person's name
/// (Apple only sends it the first time).
class AppleSignInResult {
  const AppleSignInResult({required this.identityToken, this.name});

  final String identityToken;
  final String? name;
}

/// Google and Apple sign-in behind one small interface, so tests use fakes.
/// A method returns null when the person cancels.
abstract class SocialSignIn {
  /// False when this build has no Google client id.
  bool get googleConfigured;

  /// False when this build has no Apple service id.
  bool get appleConfigured;

  Future<String?> googleIdToken();

  Future<AppleSignInResult?> apple();
}

/// The real thing, using the google_sign_in and sign_in_with_apple plugins.
class PluginSocialSignIn implements SocialSignIn {
  bool _googleStarted = false;

  @override
  bool get googleConfigured => googleClientId.isNotEmpty;

  // Android has no native Apple sheet, so it needs the service id and a
  // redirect address for the web flow; iOS needs neither.
  @override
  bool get appleConfigured =>
      appleServiceId.isNotEmpty &&
      (Platform.isIOS || appleRedirectUri.isNotEmpty);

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
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        webAuthenticationOptions: Platform.isIOS
            ? null
            : WebAuthenticationOptions(
                clientId: appleServiceId,
                redirectUri: Uri.parse(appleRedirectUri),
              ),
      );
      final token = credential.identityToken;
      if (token == null) return null;
      final name = [
        credential.givenName,
        credential.familyName,
      ].whereType<String>().where((p) => p.isNotEmpty).join(' ');
      return AppleSignInResult(
        identityToken: token,
        name: name.isEmpty ? null : name,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    }
  }
}
