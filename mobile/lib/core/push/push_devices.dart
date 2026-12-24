import 'dart:async';

import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';
import 'push_phone.dart';

/// "2.0.0 (41)": the app's version and build number, as the build set them.
String get appVersion {
  final name = appBuildName ?? 'unknown';
  return appBuildNumber == null ? name : '$name ($appBuildNumber)';
}

/// What this phone allows ([PushDevices.read]): "ios" or "android", and
/// whether notifications and the coach's alarm can show.
typedef PhoneNotices = ({String platform, PhonePermission allows});

/// Set once a coach has been asked to allow full-screen notices on this
/// phone. Android clears it when the app is uninstalled.
final fullScreenAskedProvider = Provider<TokenStore>(
  (_) => const SecureTokenStore('hicoach_full_screen_asked'),
);

/// Tells the server which phone this sign-in uses, for push
/// (`POST /api/v1/devices`, docs/api/README.md): after signing in, when
/// Firebase changes the token and each time the app comes to the front
/// (AppFrame calls [PushDevices.signedIn] and [PushDevices.tell]). A send
/// that fails is silent and goes again next time. Nothing is sent while
/// signed out, or on a build without push. It only reads the session, so
/// signing out can call [PushDevices.forget].
final pushDevicesProvider = Provider<PushDevices>((ref) {
  final devices = PushDevices(ref);
  ref.onDispose(devices._dispose);
  return devices;
});

class PushDevices {
  PushDevices(this._ref);

  final Ref _ref;

  Future<bool>? _started;
  StreamSubscription<String>? _changes;

  /// The first Home has asked for notifications in this run of the app.
  bool _asked = false;

  /// Signing out: nothing more goes to the server until the next sign-in.
  bool _leaving = false;

  PushPhone get _phone => _ref.read(pushPhoneProvider);

  /// Starts Firebase once; false on a build without push, or when Firebase
  /// can't start.
  Future<bool> _start() => _started ??= () async {
    try {
      await _phone.start();
    } on Object {
      return false;
    }
    _changes = _phone.tokenChanges.listen(_send, onError: (Object _) {});
    return true;
  }();

  /// Starts Firebase, once, for whatever else reads pushes (PushOpening);
  /// false on a build without push.
  Future<bool> started() => _start();

  /// A sign-in has started (signing in, or the app opening signed in).
  void signedIn() {
    _leaving = false;
    tell();
  }

  /// Sends this phone's token and what it allows, when signed in.
  Future<void> tell() async {
    if (_ref.read(sessionControllerProvider) is! SignedIn) return;
    if (!await _start()) return;
    try {
      final token = await _phone.token();
      if (token != null) await _send(token);
    } on Object {
      // No token yet (an iPhone without its Apple token): next time.
    }
  }

  Future<void> _send(String token) async {
    if (_ref.read(sessionControllerProvider) is! SignedIn) return;
    try {
      final allows = await _phone.permission();
      if (_leaving) return; // Signing out began while the phone answered.
      await _ref
          .read(apiClientProvider)
          .post(
            '/api/v1/devices',
            body: {
              'token': token,
              'platform': _phone.platform,
              'allows_notifications': allows.notifications,
              'allows_alarm': allows.alarm,
              'app_version': appVersion,
            },
            asks: true,
          );
    } on Object {
      // Silent: it goes again the next time the app comes to the front.
    }
  }

  /// Whether the first Home should ask for notifications: push is running,
  /// this run hasn't asked, and the phone has never asked its own question.
  /// The phone keeps that answer, so it is once per install.
  Future<bool> shouldAsk() async {
    if (_asked || !await _start()) return false;
    try {
      if ((await _phone.permission()).asked) return false;
    } on Object {
      return false;
    }
    return _asked = true;
  }

  /// Shows the phone's own question, then tells the server the answer.
  Future<void> ask() async {
    try {
      await _phone.ask();
    } on Object {
      // The person can still turn them on in the phone's settings.
    }
    await tell();
  }

  /// Whether a coach's first Home should ask to allow full-screen notices
  /// (slice 8, piece 8): an Android phone (14 or later, as older ones allow
  /// them) that shows notifications but not full-screen ones, and has never
  /// been asked. Kept on the phone, so it is once per install.
  Future<bool> shouldAskFullScreen() async {
    if (!await _start() || _phone.platform != 'android') return false;
    final store = _ref.read(fullScreenAskedProvider);
    try {
      if (await store.read() != null) return false;
      if (!(await _phone.permission()).notifications) return false;
      if (await _phone.fullScreenAllowed()) return false;
      await store.write('asked');
    } on Object {
      return false;
    }
    return true;
  }

  /// Opens the phone's setting for full-screen notices. What the coach
  /// chose there reaches the server when the app comes back to the front
  /// (AppFrame calls [tell] then); it is also told once the plugin answers.
  Future<void> askFullScreen() async {
    try {
      await _phone.askFullScreen();
    } on Object {
      // The phone's settings can't be opened: the alarm shows as a heads-up.
    }
    await tell();
  }

  /// What this phone allows now, for the Notifications screen: the same
  /// reading [tell] sends the server. Null on a build without push (the
  /// browser, or a phone build without the Firebase settings).
  Future<PhoneNotices?> read() async {
    if (!await _start()) return null;
    return (platform: _phone.platform, allows: await _phone.permission());
  }

  /// Opens HiCoach's notification settings on the phone. What the person
  /// chose there is read again when the app comes back to the front.
  Future<void> openNotificationSettings() async {
    try {
      await _phone.openNotificationSettings();
    } on Object {
      // The phone's settings can't be opened: nothing more to do here.
    }
  }

  /// Takes HiCoach's notices off the phone, as they name people and lessons:
  /// for the next person, once a login has left.
  Future<void> clearNotices() async {
    try {
      await _phone.clearNotices();
    } on Object {
      // They stay, and a tap opens Home for anyone but their login.
    }
  }

  /// Signing out: removes this phone from the sign-in (best effort), then
  /// throws its token away. The whole of it gives up after [_wait], so a bad
  /// connection never holds signing out up for long; the server drops the
  /// phone with the sign-in anyway.
  Future<void> forget() async {
    _leaving = true;
    try {
      await _forget().timeout(_wait);
    } on Object {
      // Too slow or failed: signing out goes on.
    }
  }

  Future<void> _forget() async {
    if (!await _start()) return;
    String? token;
    try {
      token = await _phone.token();
    } on Object {
      // No token: nothing to remove.
    }
    if (token != null) {
      try {
        await _ref
            .read(apiClientProvider)
            .delete('/api/v1/devices', body: {'token': token});
      } on Object {
        // Offline or removed already: the server drops it with the sign-in.
      }
    }
    try {
      await _phone.deleteToken();
    } on Object {
      // Firebase replaces it on its own later.
    }
  }

  static const _wait = Duration(seconds: 8);

  void _dispose() => _changes?.cancel();
}
