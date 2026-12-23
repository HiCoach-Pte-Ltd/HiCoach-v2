import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/push/push_phone.dart';

/// The files a release build needs, which no other test reads.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('every build value the app reads is passed to both phone builds', () {
    final names = {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final m in RegExp(
            r"fromEnvironment\(\s*'([A-Z_]+)'",
          ).allMatches(f.readAsStringSync()))
            m.group(1)!,
    };
    expect(names, contains('API_BASE_URL'));
    // Only coach.hicoach.app is built with it (docs/deploy/cutover.md).
    const browserOnly = 'STUDENTS_ON_WEBSITE';
    expect(names.remove(browserOnly), isTrue);
    final yaml = read('../codemagic.yaml');
    for (final build in ['flutter build appbundle', 'flutter build ipa']) {
      final from = yaml.indexOf(build);
      final command = yaml.substring(from, yaml.indexOf('\n\n', from));
      for (final name in names) {
        expect(command, contains('--dart-define=$name='), reason: build);
      }
      expect(command, isNot(contains(browserOnly)), reason: build);
    }
  });

  test('a build stops early and names the value it misses', () async {
    final yaml = read('../codemagic.yaml');
    final from = yaml.indexOf('- name: Check app settings are present');
    final step = yaml.substring(from, yaml.indexOf('- name:', from + 1));
    final script = step
        .substring(step.indexOf('script: |') + 'script: |'.length)
        .replaceAll('\n          ', '\n');
    const all = {
      'API_BASE_URL': 'https://api.example.invalid',
      'GOOGLE_CLIENT_ID': 'web',
      'GOOGLE_IOS_CLIENT_ID': 'ios',
      'GOOGLE_REVERSED_CLIENT_ID': 'soi',
      'CM_KEYSTORE_PATH': '/key.jks',
      'CM_KEYSTORE_PASSWORD': 'a',
      'CM_KEY_ALIAS': 'upload',
      'CM_KEY_PASSWORD': 'b',
      'GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS': '{}',
    };
    Future<ProcessResult> run(Map<String, String> changes) => Process.run(
      'sh',
      ['-c', script],
      environment: {'PATH': Platform.environment['PATH']!, ...all, ...changes},
      includeParentEnvironment: false,
    );

    final whole = await run({});
    expect(whole.exitCode, 0, reason: '${whole.stderr}');
    expect(whole.stdout, contains('https://api.example.invalid'));
    expect(whole.stderr, contains('FIREBASE_IOS_APP_ID'));
    expect(whole.stderr, isNot(contains('no Google sign-in')));

    for (final name in all.keys.where((name) => name != 'GOOGLE_CLIENT_ID')) {
      final result = await run({name: ''});
      expect(result.exitCode, 1, reason: name);
      expect(result.stderr, contains(name));
    }
    expect((await run({'API_BASE_URL': 'http://x'})).exitCode, 1);

    final noGoogle = await run({
      'GOOGLE_CLIENT_ID': '',
      'GOOGLE_IOS_CLIENT_ID': '',
      'GOOGLE_REVERSED_CLIENT_ID': '',
    });
    expect(noGoogle.exitCode, 0);
    expect(noGoogle.stderr, contains('no Google sign-in'));
  });

  test(
    "Apple's privacy file is in the app and says why it uses UserDefaults",
    () {
      expect(
        read('ios/Runner.xcodeproj/project.pbxproj'),
        contains('/* PrivacyInfo.xcprivacy in Resources */,'),
      );
      expect(read('ios/Runner/AppDelegate.swift'), contains('UserDefaults'));
      final privacy = read('ios/Runner/PrivacyInfo.xcprivacy');
      expect(privacy, contains('NSPrivacyAccessedAPICategoryUserDefaults'));
      expect(privacy, contains('<string>CA92.1</string>'));
    },
  );

  test(
    'a push without a channel shows in one of the app\'s own on Android',
    () {
      expect(
        read('android/app/src/main/AndroidManifest.xml'),
        contains('android:value="${androidChannelId(noticeChannels.last)}"'),
      );
    },
  );

  test("an iPhone drops the old app's number and reminders at the start", () {
    final start = read('ios/Runner/AppDelegate.swift');
    expect(start, contains('.removeAllPendingNotificationRequests()'));
    expect(start, contains('applicationIconBadgeNumber = 0'));
    // Both hold only while HiCoach makes neither itself.
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      expect(
        f.readAsStringSync(),
        isNot(matches('zonedSchedule|periodicallyShow|badgeNumber')),
        reason: f.path,
      );
    }
    expect(
      read('../backend/app/services/push/fcm.rb'),
      isNot(contains('badge')),
    );
  });

  test("an Android backup or a new phone never gets the app's sign-in", () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('@xml/data_extraction_rules'));
    final rules = read(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    );
    for (final way in ['cloud-backup', 'device-transfer']) {
      final part = rules.split('<$way>').last.split('</$way>').first;
      expect(part, contains('<exclude domain="sharedpref" />'), reason: way);
      expect(part, isNot(contains('<include')), reason: way);
    }
  });
}
