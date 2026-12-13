import 'dart:async';

import 'package:hi_coach/core/push/push_phone.dart';

/// The phone's push service, faked: an Android phone whose Firebase starts,
/// with [currentToken], that has never asked about notifications unless
/// [asked]. Counts what the app asks of it.
class FakePushPhone implements PushPhone {
  FakePushPhone({
    this.currentToken = 'push-token-1',
    this.asked = false,
    this.notifications = false,
    this.allowsWhenAsked = true,
  });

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
  String get platform => 'android';

  @override
  Future<void> start() async => starts++;

  @override
  Future<PhonePermission> permission() async =>
      PhonePermission(asked: asked, notifications: notifications);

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
