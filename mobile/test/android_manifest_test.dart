import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test('release builds may use the network', () {
    expect(
      manifest,
      contains('<uses-permission android:name="android.permission.INTERNET"/>'),
    );
    // Declared before <application>, i.e. at manifest level.
    expect(
      manifest.indexOf('android.permission.INTERNET'),
      lessThan(manifest.indexOf('<application')),
    );
  });

  test('Android 13 and later can be asked to show notifications', () {
    expect(
      manifest,
      contains(
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
      ),
    );
  });

  test('the iPhone app can get push, from the App Store push service', () {
    final entitlements = File('ios/Runner/Runner.entitlements')
        .readAsStringSync();
    expect(
      entitlements,
      matches(RegExp(r'<key>aps-environment</key>\s*<string>production<')),
    );
  });

  test('no Firebase config file is in the app', () {
    expect(File('android/app/google-services.json').existsSync(), isFalse);
    expect(File('ios/Runner/GoogleService-Info.plist').existsSync(), isFalse);
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, isNot(contains('google-services')));
  });

  test('Sign in with Apple callback activity is declared', () {
    expect(
      manifest,
      contains(
        'com.aboutyou.dart_packages.sign_in_with_apple.SignInWithAppleCallback',
      ),
    );
    expect(manifest, contains('android:scheme="signinwithapple"'));
  });

  test(
    'identity is not set in the manifest (applicationId stays in gradle)',
    () {
      expect(manifest, isNot(contains('package=')));
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('applicationId = "com.app.hiCoach"'));
    },
  );
}
