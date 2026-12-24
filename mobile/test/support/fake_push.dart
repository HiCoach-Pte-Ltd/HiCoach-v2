import 'dart:async';

import 'package:hi_coach/core/push/push_phone.dart';

/// The phone's push service, faked: an Android phone (or [platform]) whose
/// Firebase starts, with [currentToken], that has never asked about
/// notifications unless [asked], started by a tap on [openedBy] when given.
/// Counts what the app asks of it; [arrive] and [tap] are pushes coming in.
/// It allows full-screen notices unless [fullScreen] is false.
class FakePushPhone implements PushPhone {
  FakePushPhone({
    this.currentToken = 'push-token-1',
    this.asked = false,
    this.notifications = false,
    this.allowsWhenAsked = true,
    this.platform = 'android',
    this.openedBy,
    this.fullScreen = true,
    this.allowsFullScreenWhenAsked = true,
  });

  /// Whether Android lets the app show full-screen notices: always below
  /// Android 14; set false for a phone on 14 or later that hasn't allowed it.
  bool fullScreen;

  /// What the person picks in the phone's full-screen setting.
  final bool allowsFullScreenWhenAsked;

  /// How many times the app opened the phone's full-screen setting.
  int fullScreenAsks = 0;

  @override
  Future<bool> fullScreenAllowed() async => fullScreen;

  @override
  Future<void> askFullScreen() async {
    fullScreenAsks++;
    fullScreen = allowsFullScreenWhenAsked;
  }

  /// How many times the app opened the phone's notification settings.
  int settingsOpens = 0;

  @override
  Future<void> openNotificationSettings() async => settingsOpens++;

  /// How many times the app took its notices off the phone.
  int cleared = 0;

  @override
  Future<void> clearNotices() async => cleared++;

  @override
  final String platform;

  /// The notice whose tap started the app.
  PushNotice? openedBy;

  /// How many times the app asked which notice started it.
  int openingReads = 0;

  /// The channels made, each time the app made them.
  final channelsMade = <List<NoticeChannel>>[];

  final _arrivals = StreamController<PushNotice>.broadcast();
  final _taps = StreamController<PushNotice>.broadcast();

  /// A push while the app is in front.
  void arrive(PushNotice notice) => _arrivals.add(notice);

  /// A tap on a notice while the app was in the background.
  void tap(PushNotice notice) => _taps.add(notice);

  @override
  Stream<PushNotice> get arrivals => _arrivals.stream;

  @override
  Stream<PushNotice> get taps => _taps.stream;

  @override
  Future<PushNotice?> opening() async {
    openingReads++;
    return openedBy;
  }

  @override
  Future<void> makeChannels(List<NoticeChannel> channels) async =>
      channelsMade.add(channels);

  String? currentToken;
  bool asked;
  bool notifications;

  /// What the person answers to the phone's own question.
  final bool allowsWhenAsked;

  int starts = 0;
  int asks = 0;
  int deletes = 0;

  /// Firebase never answers when asked to delete the token (a bad
  /// connection).
  bool stuck = false;

  final _changes = StreamController<String>.broadcast();

  @override
  Future<void> start() async => starts++;

  /// The phone can't say what it allows (a plugin error).
  bool permissionFails = false;

  /// While set, the phone says what it allows only once this completes.
  Completer<void>? permissionWaits;

  @override
  Future<PhonePermission> permission() async {
    if (permissionFails) throw StateError('no answer');
    await permissionWaits?.future;
    return _allows;
  }

  PhonePermission get _allows => PhonePermission(
    asked: asked,
    notifications: notifications,
    alarm: notifications && fullScreen,
  );

  @override
  Future<PhonePermission> ask() async {
    asks++;
    asked = true;
    notifications = allowsWhenAsked;
    return permission();
  }

  @override
  Future<String?> token() async => currentToken;

  @override
  Stream<String> get tokenChanges => _changes.stream;

  /// Firebase replaces the token.
  void changeToken(String token) {
    currentToken = token;
    _changes.add(token);
  }

  @override
  Future<void> deleteToken() async {
    deletes++;
    if (stuck) return Completer<void>().future;
    currentToken = 'push-token-after-delete';
  }
}
