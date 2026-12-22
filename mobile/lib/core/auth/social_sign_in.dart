import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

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
    });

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
}

/// The real thing, using the google_sign_in and sign_in_with_apple plugins.
class PluginSocialSignIn implements SocialSignIn {
  PluginSocialSignIn({
    this.platform,
    this.serviceId = appleServiceId,
    this.redirectUri = appleRedirectUri,
    AppleCredentialFetcher? appleCredential,
  }) : _appleCredential =
           appleCredential ?? SignInWithApple.getAppleIDCredential;

  /// Defaults to the running platform; tests set it.
  final TargetPlatform? platform;
  final String serviceId;
  final String redirectUri;
  final AppleCredentialFetcher _appleCredential;
  bool _googleStarted = false;

  TargetPlatform get _target => platform ?? defaultTargetPlatform;

  @override
  bool get googleConfigured => googleClientId.isNotEmpty;

  @override
  bool get appleConfigured => appleConfiguredFor(
    platform: _target,
    serviceId: serviceId,
    redirectUri: redirectUri,
  );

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
    final web = appleWebOptionsFor(
      platform: _target,
      serviceId: serviceId,
      redirectUri: redirectUri,
    );
    try {
      final credential = await _appleCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        webAuthenticationOptions: web,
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
        authorizationCode: credential.authorizationCode,
        redirectUri: web?.redirectUri.toString(),
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    }
  }
}
