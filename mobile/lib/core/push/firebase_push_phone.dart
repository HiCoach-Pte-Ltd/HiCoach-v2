import 'dart:async';
import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_phone.dart';

/// The notice icon: the mark alone, as Firebase's own notices use (the
/// manifest names it too, which keeps it in a shrunk release build).
const _icon = 'ic_notice';

/// Asks Android whether full-screen notices are allowed (MainActivity.kt):
/// flutter_local_notifications 22 can only open the setting, not read it.
const _alarmChannel = MethodChannel('com.app.hiCoach/alarm');

/// A push that reaches the phone while the app is in the background or
/// closed, on Android (registered in [FirebasePushPhone.start]). Firebase
/// runs it on an isolate of its own. A data-only push (the server's alarms,
/// `Push::Fcm`) is shown here as the app's own notice, full-screen over the
/// lock screen; a push with a notification the phone has shown already.
@pragma('vm:entry-point')
Future<void> showPushInBackground(RemoteMessage message) async {
  final notice = localNoticeFor(
    message.data,
    shownByPhone: message.notification != null,
  );
  if (notice == null) return;
  // This isolate didn't run main(): the plugins' Dart halves register here.
  DartPluginRegistrant.ensureInitialized();
  await showLocalNotice(
    notice,
    messageId: message.messageId,
    show: (id, details) async {
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(_icon),
        ),
      );
      await plugin.show(
        id: id,
        title: notice.title,
        body: notice.body,
        notificationDetails: NotificationDetails(android: details),
        payload: jsonEncode(notice.data),
      );
    },
  );
}

/// Shows [notice] through [show], as [androidDetailsFor] says. If that
/// fails, it tries once more as a plain notice in the same channel, with
/// the same words and no full-screen: an alarm that can't ring still shows.
/// Nothing is logged: the push carries the login's id, and Firebase's token
/// is never in reach here.
Future<void> showLocalNotice(
  LocalNotice notice, {
  required String? messageId,
  required Future<void> Function(int id, AndroidNotificationDetails details)
  show,
  DateTime Function() now = DateTime.now,
}) async {
  final id = localNoticeId(notice.data['notice'] ?? messageId, now());
  try {
    await show(id, androidDetailsFor(notice));
  } on Object {
    try {
      await show(id, androidDetailsFor(notice, plain: true));
    } on Object {
      // Nothing more the phone can be asked; the next reminder comes anyway.
    }
  }
}

/// The notice's id: the same for the same notice of the list, or else for the
/// same Firebase message, so one that comes twice shows once (a stable hash
/// of its id, FNV-1a, folded to 31 bits). Without an id, the time, so each
/// alarm is a notice of its own, as each ordinary push is.
int localNoticeId(String? messageId, DateTime now) {
  if (messageId == null || messageId.isEmpty) {
    return now.millisecondsSinceEpoch.remainder(1 << 31);
  }
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(messageId)) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// How Android shows [notice]: in its channel, made as the app makes it
/// (`makeChannels`) when it isn't there yet, with the phone's notification
/// sound (no sound named, never the alarm sound), so silent mode silences
/// it. An alarm is full-screen unless [plain] (the fallback when that can't
/// be shown). It has no category: "alarm", "reminder" and "event" are let
/// through Do Not Disturb by its exceptions, and the alarm never overrides
/// the phone's sound settings (Decided, 11 Dec 2026).
AndroidNotificationDetails androidDetailsFor(
  LocalNotice notice, {
  bool plain = false,
}) {
  final channel = _channelOf(notice);
  final loud = channel.loud || notice.fullScreen;
  return AndroidNotificationDetails(
    androidChannelId(channel),
    channel.name,
    importance: loud ? Importance.high : Importance.defaultImportance,
    priority: loud ? Priority.high : Priority.defaultPriority,
    fullScreenIntent: notice.fullScreen && !plain,
  );
}

NoticeChannel _channelOf(LocalNotice notice) => noticeChannels.firstWhere(
  (c) => c.id == notice.channel,
  orElse: () => noticeChannels.last,
);

/// The push a tapped notice of the app's own was made from.
PushNotice? noticeFromPayload(String? payload) {
  if (payload == null) return null;
  try {
    final data = jsonDecode(payload);
    return data is Map<String, dynamic> ? PushNotice.fromData(data) : null;
  } on FormatException {
    return null;
  }
}

PushNotice? _noticeOf(RemoteMessage m) =>
    PushNotice.fromData(m.data, body: m.notification?.body);

/// Firebase Cloud Messaging. The token is never logged or shown.
class FirebasePushPhone implements PushPhone {
  FirebasePushPhone(this._options, {required this.platform});

  final FirebaseOptions _options;

  @override
  final String platform;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  bool get _android => platform == 'android';

  /// Taps on a notice: Firebase's own, and on Android the app's own alarms
  /// (a tap, or the full-screen notice opening the app while it runs).
  final _taps = StreamController<PushNotice>.broadcast();

  AndroidFlutterLocalNotificationsPlugin? get _local =>
      FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  @override
  Future<void> start() async {
    await Firebase.initializeApp(options: _options);
    FirebaseMessaging.onMessageOpenedApp.listen(
      (m) => _tapped(_noticeOf(m)),
      onError: (Object _) {},
    );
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
    if (_android) {
      // Only on Android: on an iPhone the plugin would take Firebase's
      // place in handling notices.
      try {
        FirebaseMessaging.onBackgroundMessage(showPushInBackground);
        await _local?.initialize(
          settings: const AndroidInitializationSettings(_icon),
          onDidReceiveNotificationResponse: (r) =>
              _tapped(noticeFromPayload(r.payload)),
        );
      } on Object {
        // Alarms can't show until the next start; the rest still come.
      }
    }
  }

  void _tapped(PushNotice? notice) {
    if (notice != null) _taps.add(notice);
  }

  @override
  Future<PhonePermission> permission() async =>
      _read(await _messaging.getNotificationSettings());

  @override
  Future<PhonePermission> ask() async =>
      _read(await _messaging.requestPermission());

  Future<PhonePermission> _read(NotificationSettings settings) async {
    final status = settings.authorizationStatus;
    final notifications =
        status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;
    return PhonePermission(
      asked: status != AuthorizationStatus.notDetermined,
      notifications: notifications,
      alarm:
          notifications &&
          (_android
              ? await fullScreenAllowed()
              // Android reports notSupported here.
              : settings.timeSensitive == AppleNotificationSetting.enabled),
    );
  }

  @override
  Future<bool> fullScreenAllowed() async {
    if (!_android) return false;
    try {
      return await _alarmChannel.invokeMethod<bool>('canUseFullScreenIntent') ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> askFullScreen() async {
    await _local?.requestFullScreenIntentPermission();
  }

  /// flutter_local_notifications opens the page on both phones. On an iPhone
  /// it needs no initialising for this, so it still leaves notices to
  /// Firebase.
  @override
  Future<void> openNotificationSettings() async {
    if (_android) {
      await _local?.openAppNotificationSettings();
    } else {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.openAppNotificationSettings();
    }
  }

  /// The app's own notices and the ones Firebase showed. It needs no
  /// initialising either.
  @override
  Future<void> clearNotices() => FlutterLocalNotificationsPlugin().cancelAll();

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
  Stream<PushNotice> get arrivals => FirebaseMessaging.onMessage
      .map(_noticeOf)
      .where((n) => n != null)
      .cast<PushNotice>();

  @override
  Stream<PushNotice> get taps => _taps.stream;

  /// Firebase's notice whose tap started the app, or on Android the app's
  /// own alarm: tapped, or opened full-screen over the lock screen.
  @override
  Future<PushNotice?> opening() async {
    final message = await _messaging.getInitialMessage();
    if (message != null) return _noticeOf(message);
    if (!_android) return null;
    final launch = await _local?.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    return noticeFromPayload(launch.notificationResponse?.payload);
  }

  /// Makes the channels, which the alarms the app shows itself use too
  /// ([showPushInBackground]).
  @override
  Future<void> makeChannels(List<NoticeChannel> channels) async {
    final android = _local;
    if (android == null) return;
    for (final channel in channels) {
      // The phone's own notification sound (no sound named), so silent mode
      // silences it.
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          androidChannelId(channel),
          channel.name,
          importance: channel.loud
              ? Importance.high
              : Importance.defaultImportance,
        ),
      );
    }
  }
}
