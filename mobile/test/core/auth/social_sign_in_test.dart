import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/browser_sign_in_stub.dart' show AppleScript;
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
          appleCredential:
              ({
                required scopes,
                webAuthenticationOptions,
                nonce,
                state,
              }) async {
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
        appleCredential:
            ({required scopes, webAuthenticationOptions, nonce, state}) async {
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
        appleCredential:
            ({required scopes, webAuthenticationOptions, nonce, state}) async =>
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

  group('Apple in the browser', () {
    String token(Object? nonce) =>
        'e30.${base64Url.encode(utf8.encode(jsonEncode({'nonce': nonce})))}.s';

    /// Apple's answer to what the page sent, as [answer] makes it.
    PluginSocialSignIn page({
      AuthorizationCredentialAppleID Function(String nonce, String state)?
      answer,
      AppleScript script = AppleScript.ready,
      void Function(WebAuthenticationOptions?, String?, String?)? seen,
      Object? fails,
    }) => PluginSocialSignIn(
      // An iPhone's browser is still a browser.
      platform: TargetPlatform.iOS,
      web: true,
      serviceId: _id,
      redirectUri: _uri,
      appleScript: () => script,
      appleCredential:
          ({required scopes, webAuthenticationOptions, nonce, state}) async {
            seen?.call(webAuthenticationOptions, nonce, state);
            if (fails != null) throw fails;
            return answer!(nonce!, state!);
          },
    );

    AuthorizationCredentialAppleID says(String token, String? state) =>
        AuthorizationCredentialAppleID(
          userIdentifier: null,
          givenName: null,
          familyName: null,
          authorizationCode: 'code',
          email: null,
          identityToken: token,
          state: state,
        );

    test('the answer comes back to this page and to nothing else', () async {
      WebAuthenticationOptions? options;
      final sent = <String?>[];
      final social = page(
        answer: (nonce, state) => says(token(nonce), state),
        seen: (o, nonce, state) {
          options = o;
          sent.addAll([nonce, state]);
        },
      );
      final result = await social.apple();
      await social.apple();
      expect(options?.clientId, _id);
      expect(options?.redirectUri, Uri.base.resolve('/'));
      expect(result?.redirectUri, '${Uri.base.resolve('/')}');
      expect(sent.toSet(), hasLength(4), reason: 'new ones for each press');
    });

    test('an answer made for another sign-in is refused', () async {
      for (final answer in [
        (String nonce, String state) => says(token('another'), state),
        (String nonce, String state) => says(token(null), state),
        (String nonce, String state) => says('not a token', state),
        (String nonce, String state) => says(token(nonce), 'another'),
        (String nonce, String state) => says(token(nonce), null),
      ]) {
        await expectLater(page(answer: answer).apple(), throwsFormatException);
      }
    });

    test('closing the window says nothing, another failure does', () async {
      SignInWithAppleCredentialsException fails(String word) =>
          SignInWithAppleCredentialsException(
            message: 'Authentication failed with $word',
          );
      expect(await page(fails: fails('popup_closed_by_user')).apple(), isNull);
      final blocked = fails('popup_blocked_by_browser');
      await expectLater(page(fails: blocked).apple(), throwsA(blocked));
    });

    test("nothing opens until Apple's script is there", () async {
      for (final script in [AppleScript.loading, AppleScript.blocked]) {
        await expectLater(
          page(script: script).apple(),
          throwsA(
            isA<SignInNotLoaded>().having(
              (e) => e.blocked,
              'blocked',
              script == AppleScript.blocked,
            ),
          ),
        );
      }
    });

    test('needs only the service id, on any device', () {
      PluginSocialSignIn make(String id) => PluginSocialSignIn(
        platform: TargetPlatform.linux,
        web: true,
        serviceId: id,
        redirectUri: '',
      );
      expect(make(_id).appleConfigured, isTrue);
      expect(make('').appleConfigured, isFalse);
    });
  });
}
