import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/social_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

const _id = 'com.example.service';
const _uri = 'https://api.example.com/api/v1/sessions/apple/callback';

bool _configured(TargetPlatform p, {String id = _id, String uri = _uri}) =>
    appleConfiguredFor(platform: p, serviceId: id, redirectUri: uri);

AuthorizationCredentialAppleID _credential() =>
    const AuthorizationCredentialAppleID(
      userIdentifier: 'u',
      givenName: 'Mei',
      familyName: 'Tan',
      authorizationCode: 'code',
      email: null,
      identityToken: 'idt',
      state: null,
    );

void main() {
  group('appleConfiguredFor', () {
    test('iOS needs only the service id', () {
      expect(_configured(TargetPlatform.iOS, uri: ''), isTrue);
      expect(_configured(TargetPlatform.iOS, id: ''), isFalse);
    });

    test('Android needs the service id and the redirect uri', () {
      expect(_configured(TargetPlatform.android), isTrue);
      expect(_configured(TargetPlatform.android, uri: ''), isFalse);
      expect(_configured(TargetPlatform.android, id: ''), isFalse);
    });

    test('other platforms never have it', () {
      for (final p in [
        TargetPlatform.macOS,
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.fuchsia,
      ]) {
        expect(_configured(p), isFalse, reason: '$p');
      }
    });
  });

  group('PluginSocialSignIn.apple', () {
    test(
      'Android passes web options with the service id and redirect',
      () async {
        WebAuthenticationOptions? seen;
        final social = PluginSocialSignIn(
          platform: TargetPlatform.android,
          serviceId: _id,
          redirectUri: _uri,
          appleCredential: ({required scopes, webAuthenticationOptions}) async {
            seen = webAuthenticationOptions;
            return _credential();
          },
        );
        final result = await social.apple();
        expect(seen?.clientId, _id);
        expect(seen?.redirectUri, Uri.parse(_uri));
        expect(result?.identityToken, 'idt');
        expect(result?.name, 'Mei Tan');
        expect(result?.authorizationCode, 'code');
        expect(result?.redirectUri, _uri);
      },
    );

    test('iOS passes no web options', () async {
      var called = false;
      WebAuthenticationOptions? seen;
      final social = PluginSocialSignIn(
        platform: TargetPlatform.iOS,
        serviceId: _id,
        redirectUri: _uri,
        appleCredential: ({required scopes, webAuthenticationOptions}) async {
          called = true;
          seen = webAuthenticationOptions;
          return _credential();
        },
      );
      final result = await social.apple();
      expect(called, isTrue);
      expect(seen, isNull);
      expect(result?.authorizationCode, 'code');
      expect(result?.redirectUri, isNull);
    });

    test('cancelling returns null', () async {
      final social = PluginSocialSignIn(
        platform: TargetPlatform.android,
        serviceId: _id,
        redirectUri: _uri,
        appleCredential: ({required scopes, webAuthenticationOptions}) async =>
            throw const SignInWithAppleAuthorizationException(
              code: AuthorizationErrorCode.canceled,
              message: 'cancelled',
            ),
      );
      expect(await social.apple(), isNull);
    });

    test('appleConfigured follows the platform and settings', () {
      PluginSocialSignIn make(TargetPlatform p, String uri) =>
          PluginSocialSignIn(platform: p, serviceId: _id, redirectUri: uri);
      expect(make(TargetPlatform.android, _uri).appleConfigured, isTrue);
      expect(make(TargetPlatform.android, '').appleConfigured, isFalse);
      expect(make(TargetPlatform.iOS, '').appleConfigured, isTrue);
      expect(make(TargetPlatform.linux, _uri).appleConfigured, isFalse);
    });
  });
}
