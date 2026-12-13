import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'firebase_push_phone.dart';

/// What the phone allows now.
class PhonePermission {
  const PhonePermission({
    required this.asked,
    required this.notifications,
    this.alarm = false,
  });

  /// False until the person has answered the phone's own question (an
  /// iPhone, or Android 13 and later). An older Android never asks.
  final bool asked;

  final bool notifications;

  /// Whether a coach's alarm can show: time-sensitive on an iPhone. Android's
  /// full-screen notice comes with slice 8's piece 8; until then it is false.
  final bool alarm;
}

/// The phone's push service, the one place the app reaches Firebase.
/// [FirebasePushPhone] is the real one; [NoPushPhone] stands in for the
/// browser build, a build without the Firebase settings, and tests.
abstract class PushPhone {
  /// "ios" or "android", as `POST /api/v1/devices` takes it.
  String get platform;

  /// Starts Firebase. Throws when it can't.
  Future<void> start();

  Future<PhonePermission> permission();

  /// Shows the phone's own question, and answers what it allows after.
  Future<PhonePermission> ask();

  /// The push token; null when the phone has none yet.
  Future<String?> token();

  /// A new token, when Firebase replaces the old one.
  Stream<String> get tokenChanges;

  /// Throws the token away on the phone; the next one is a new token.
  Future<void> deleteToken();
}

/// No push: [start] always fails, so nothing else is ever asked of it.
class NoPushPhone implements PushPhone {
  const NoPushPhone();

  @override
  String get platform => '';

  @override
  Future<void> start() async => throw UnsupportedError('No push on this build');

  @override
  Future<PhonePermission> permission() async =>
      const PhonePermission(asked: true, notifications: false);

  @override
  Future<PhonePermission> ask() => permission();

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenChanges => const Stream.empty();

  @override
  Future<void> deleteToken() async {}
}

/// The app's Firebase settings, set at build time with `--dart-define` (from
/// the Codemagic group `hicoach_app_config`, see codemagic.yaml). Built into
/// [FirebaseOptions] here, so no Firebase file is ever in the repo or the
/// build's folders.
class FirebaseSettings {
  const FirebaseSettings({
    this.projectId = '',
    this.senderId = '',
    this.androidApiKey = '',
    this.androidAppId = '',
    this.iosApiKey = '',
    this.iosAppId = '',
  });

  static const fromBuild = FirebaseSettings(
    projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
    senderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
    androidApiKey: String.fromEnvironment('FIREBASE_ANDROID_API_KEY'),
    androidAppId: String.fromEnvironment('FIREBASE_ANDROID_APP_ID'),
    iosApiKey: String.fromEnvironment('FIREBASE_IOS_API_KEY'),
    iosAppId: String.fromEnvironment('FIREBASE_IOS_APP_ID'),
  );

  final String projectId;
  final String senderId;
  final String androidApiKey;
  final String androidAppId;
  final String iosApiKey;
  final String iosAppId;

  bool get complete => [
    projectId,
    senderId,
    androidApiKey,
    androidAppId,
    iosApiKey,
    iosAppId,
  ].every((value) => value.isNotEmpty);

  /// The options for [platform]: null on anything but Android and iOS, or
  /// while any of the six values is missing.
  FirebaseOptions? optionsFor(TargetPlatform platform) {
    if (!complete) return null;
    return switch (platform) {
      TargetPlatform.android => FirebaseOptions(
        apiKey: androidApiKey,
        appId: androidAppId,
        messagingSenderId: senderId,
        projectId: projectId,
      ),
      TargetPlatform.iOS => FirebaseOptions(
        apiKey: iosApiKey,
        appId: iosAppId,
        messagingSenderId: senderId,
        projectId: projectId,
        iosBundleId: 'com.app.hiCoach',
      ),
      _ => null,
    };
  }
}

/// Firebase on a phone build that has all six settings; [NoPushPhone]
/// everywhere else (the browser build at coach.hicoach.app, and tests).
PushPhone pushPhoneFor({
  required bool web,
  required TargetPlatform platform,
  FirebaseSettings settings = FirebaseSettings.fromBuild,
}) {
  final options = web ? null : settings.optionsFor(platform);
  if (options == null) return const NoPushPhone();
  return FirebasePushPhone(
    options,
    platform: platform == TargetPlatform.iOS ? 'ios' : 'android',
  );
}

final pushPhoneProvider = Provider<PushPhone>(
  (ref) => pushPhoneFor(
    web: ref.watch(isWebProvider),
    platform: defaultTargetPlatform,
  ),
);
