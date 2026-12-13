import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'push_phone.dart';

/// Firebase Cloud Messaging. The token is never logged or shown.
class FirebasePushPhone implements PushPhone {
  FirebasePushPhone(this._options, {required this.platform});

  final FirebaseOptions _options;

  @override
  final String platform;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  @override
  Future<void> start() => Firebase.initializeApp(options: _options);

  @override
  Future<PhonePermission> permission() async =>
      _read(await _messaging.getNotificationSettings());

  @override
  Future<PhonePermission> ask() async =>
      _read(await _messaging.requestPermission());

  PhonePermission _read(NotificationSettings settings) {
    final status = settings.authorizationStatus;
    final notifications =
        status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;
    return PhonePermission(
      asked: status != AuthorizationStatus.notDetermined,
      notifications: notifications,
      // Android reports notSupported here.
      alarm:
          notifications &&
          settings.timeSensitive == AppleNotificationSetting.enabled,
    );
  }

  // shortcut: the registration token, which firebase_messaging 17 marks
  // deprecated in favour of the Firebase Installation ID (register() and
  // onRegistered). The server's sender (slice 8, piece 3) sends to this token
  // with the HTTP v1 API; move both together if Firebase drops the token.

  @override
  // ignore: deprecated_member_use
  Future<String?> token() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenChanges => _messaging.onTokenRefresh;

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();
}
