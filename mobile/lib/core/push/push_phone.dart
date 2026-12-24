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

  /// Whether a coach's alarm can show: notifications on, and time-sensitive
  /// notices allowed on an iPhone, or full-screen notices allowed on Android
  /// (always below Android 14).
  final bool alarm;
}

/// One push, as the server sends it (`Push::Fcm`'s `data`, docs/api/README.md,
/// "What a push carries"). The words are the server's and the phone shows
/// them itself; the app reads only these, and [body] for the screen it opens
/// to show while offline (the daily briefing).
class PushNotice {
  const PushNotice({
    required this.kind,
    required this.address,
    this.alarm = false,
    this.channel = 'other',
    this.login,
    this.body,
    this.id,
  });

  /// Null when the push has no address: nothing to open. [body] is the
  /// notice's own when [data] has none: an Android alarm carries it in
  /// `data` (and so in its own notice's payload, [localNoticeFor]), every
  /// other push in its `notification`.
  static PushNotice? fromData(Map<String, dynamic> data, {String? body}) {
    final address = data['address'];
    if (address is! String || address.isEmpty) return null;
    final kind = data['kind'];
    final channel = data['channel'];
    final login = data['user'];
    final words = data['body'];
    final id = data['notice'];
    return PushNotice(
      kind: kind is String ? kind : '',
      address: address,
      alarm: data['alarm'] == 'true',
      channel: channel is String ? channel : 'other',
      login: login is String && login.isNotEmpty ? login : null,
      body: words is String && words.isNotEmpty ? words : body,
      id: id is String && id.isNotEmpty ? id : null,
    );
  }

  /// The notice's kind ("booking_requested").
  final String kind;

  /// What it opens: a screen of the app's router (`/schedule?show=requests`,
  /// `/my/lessons/<id>`) or a whole address of a hicoach.app page.
  final String address;

  final bool alarm;

  /// One of [noticeChannels]' ids.
  final String channel;

  /// The id of the login it was sent to.
  final String? login;

  /// What the notice said ("Tomorrow: 2 lessons, the first at 7:30 am").
  final String? body;

  /// Its id in the list of notices, which a tap marks read. Null for a chat
  /// message, a reminder and the briefing, which aren't in the list.
  final String? id;
}

/// A notice the app shows itself on Android: an alarm push comes data-only
/// (`Push::Fcm`), so the phone shows nothing until the app's background
/// handler shows this, full-screen over the lock screen.
class LocalNotice {
  const LocalNotice({
    required this.title,
    required this.body,
    required this.channel,
    required this.fullScreen,
    required this.data,
  });

  final String title;
  final String body;

  /// One of [noticeChannels]' ids.
  final String channel;

  /// Opens the app over the lock screen, as the phone's own alarm does (a
  /// heads-up notice when the phone is in use, or without the permission).
  final bool fullScreen;

  /// The push's `data`, handed back when the notice is tapped, for
  /// [PushNotice.fromData].
  final Map<String, String> data;
}

/// What a push that reaches the app in the background becomes on Android
/// (slice 8, piece 8): a notice of the app's own when the push is data-only
/// and says what to show, full-screen when the server made it an alarm. Null
/// when the phone shows the push itself ([shownByPhone]: it came with a
/// notification) or it carries nothing to show. In front no notice shows at
/// all: `PushOpening` reads again what the push is about.
LocalNotice? localNoticeFor(
  Map<String, dynamic> data, {
  required bool shownByPhone,
}) {
  if (shownByPhone) return null;
  final title = data['title'];
  final body = data['body'];
  if (title is! String || title.isEmpty || body is! String) return null;
  if (PushNotice.fromData(data) == null) return null;
  final channel = data['channel'];
  final alarm = data['alarm'] == 'true';
  return LocalNotice(
    title: title,
    body: body,
    channel: noticeChannels.any((c) => c.id == channel)
        ? channel as String
        : alarm
        ? 'requests'
        : 'other',
    fullScreen: alarm,
    data: {
      for (final key in const [
        'kind',
        'address',
        'alarm',
        'channel',
        'user',
        'notice',
      ])
        if (data[key] is String) key: data[key] as String,
      // The daily briefing shows its words while its list can't load. They
      // name no one ("Tomorrow: 2 lessons, the first at 7:30 am"); other
      // notices' words stay out of the payload.
      if (data['kind'] == 'briefing') 'body': body,
    },
  );
}

/// An Android notice channel: a kind of notice the person can quiet on its
/// own in the phone's settings.
typedef NoticeChannel = ({String id, String name, bool loud});

/// What Android knows [channel] by. The old app had the same app id, and
/// Android keeps the sound and place of a channel for ever, also one that app
/// made: under a plain "requests" of its own, a coach's alarm could stay
/// silent. The server sends the same (`Push::Fcm`), and the manifest names
/// the one for a push without any.
String androidChannelId(NoticeChannel channel) => 'hicoach_${channel.id}';

/// Android's notice channels, the ones the server names for each push
/// (`Push::Words::CHANNELS`). Each plays the phone's notification sound, so
/// silent mode silences it; [NoticeChannel.loud] ones also show over the
/// screen in use.
const noticeChannels = <NoticeChannel>[
  (id: 'requests', name: 'Requests and alarms', loud: true),
  (id: 'reminders', name: 'Reminders', loud: true),
  (id: 'messages', name: 'Messages', loud: true),
  (id: 'other', name: 'Other', loud: false),
];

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

  /// Pushes that come while the app is in front. The phone shows no notice
  /// for them.
  Stream<PushNotice> get arrivals;

  /// Taps on a notice while the app was in the background.
  Stream<PushNotice> get taps;

  /// The notice whose tap started the app from closed; null when it started
  /// any other way.
  Future<PushNotice?> opening();

  /// Makes Android's notice channels. Making one again changes nothing.
  Future<void> makeChannels(List<NoticeChannel> channels);

  /// Whether Android lets the app show a notice full-screen over the lock
  /// screen: always below Android 14; from 14 only once the person allows
  /// it in the phone's settings. False on an iPhone, which has none.
  Future<bool> fullScreenAllowed();

  /// Opens the phone's setting for full-screen notices (Android 14 and
  /// later). It only opens the page: what the person chose is read again,
  /// and told to the server, when the app comes back to the front
  /// (AppFrame calls `PushDevices.tell` then).
  Future<void> askFullScreen();

  /// Opens HiCoach's notification settings in the phone's settings (where
  /// an iPhone also allows time-sensitive notices). Like [askFullScreen], it
  /// only opens the page; the Notifications screen reads again when the app
  /// comes back to the front.
  Future<void> openNotificationSettings();

  /// Takes HiCoach's notices off the phone's own list of them.
  Future<void> clearNotices();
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

  @override
  Stream<PushNotice> get arrivals => const Stream.empty();

  @override
  Stream<PushNotice> get taps => const Stream.empty();

  @override
  Future<PushNotice?> opening() async => null;

  @override
  Future<void> makeChannels(List<NoticeChannel> channels) async {}

  @override
  Future<bool> fullScreenAllowed() async => false;

  @override
  Future<void> askFullScreen() async {}

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<void> clearNotices() async {}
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
