import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_phone.dart';

/// Firebase Cloud Messaging. The token is never logged or shown.
class FirebasePushPhone implements PushPhone {
  FirebasePushPhone(this._options, {required this.platform});

  final FirebaseOptions _options;

  @override
  final String platform;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  @override
  Future<void> start() async {
    await Firebase.initializeApp(options: _options);
    // With the app in front the app loads again what a push is about, and
    // the phone shows no notice. This is iOS's default, set here so it
    // stays so; Android shows none in front anyway.
    if (platform == 'ios') {
      try {
        await _messaging.setForegroundNotificationPresentationOptions(
          alert: false,
          badge: false,
          sound: false,
        );
      } on Object {
        // Firebase started; iOS's default is the same.
      }
    }
  }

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

  @override
  Stream<PushNotice> get arrivals => _notices(FirebaseMessaging.onMessage);

  @override
  Stream<PushNotice> get taps => _notices(FirebaseMessaging.onMessageOpenedApp);

  @override
  Future<PushNotice?> opening() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : PushNotice.fromData(message.data);
  }

  Stream<PushNotice> _notices(Stream<RemoteMessage> messages) => messages
      .map((m) => PushNotice.fromData(m.data))
      .where((n) => n != null)
      .cast<PushNotice>();

  /// flutter_local_notifications only makes the channels here: it is never
  /// initialised, so it shows nothing and asks nothing on either phone.
  @override
  Future<void> makeChannels(List<NoticeChannel> channels) async {
    final android = FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    for (final channel in channels) {
      // The phone's own notification sound (no sound named), so silent mode
      // silences it.
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          channel.id,
          channel.name,
          importance: channel.loud
              ? Importance.high
              : Importance.defaultImportance,
        ),
      );
    }
  }
}
