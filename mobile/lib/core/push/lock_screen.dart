import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/install_referrer.dart' show isAndroidProvider;

/// The phone's lock screen, as the coach's alarm meets it (slice 8, piece
/// 8). On Android the alarm can open the app over the lock screen
/// (MainActivity.kt); there the app shows only the alarm until the coach
/// unlocks. [AndroidLockScreen] asks the phone; [NoLockScreen] stands in for
/// the iPhone, the browser and tests.
abstract class LockScreen {
  /// Whether the phone is locked now. The app can be on the screen while it
  /// is only when the alarm opened it over the lock screen.
  Future<bool> locked();

  /// Asks the phone to unlock (its PIN, pattern or fingerprint); true once
  /// it is unlocked, false when the coach cancels or it can't.
  Future<bool> unlock();
}

class NoLockScreen implements LockScreen {
  const NoLockScreen();

  @override
  Future<bool> locked() async => false;

  @override
  Future<bool> unlock() async => true;
}

class AndroidLockScreen implements LockScreen {
  const AndroidLockScreen();

  static const _channel = MethodChannel('com.app.hiCoach/alarm');

  @override
  Future<bool> locked() async {
    try {
      return await _channel.invokeMethod<bool>('isKeyguardLocked') ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> unlock() async {
    try {
      return await _channel.invokeMethod<bool>('unlock') ?? false;
    } on Object {
      return false;
    }
  }
}

final lockScreenProvider = Provider<LockScreen>(
  (ref) => ref.watch(isAndroidProvider)
      ? const AndroidLockScreen()
      : const NoLockScreen(),
);

/// Whether the app is on the screen over the lock screen: read when the app
/// starts and each time it comes to the front (LockScreenCover). While it
/// is, the app shows only the alarm; Snooze and Close work as they are, and
/// anything else asks the phone to unlock first ([OverLockScreen.unlock]).
final overLockScreenProvider = NotifierProvider<OverLockScreen, bool>(
  OverLockScreen.new,
);

class OverLockScreen extends Notifier<bool> {
  @override
  bool build() => false;

  /// Reads the phone again.
  Future<void> check() async {
    final locked = await ref.read(lockScreenProvider).locked();
    if (ref.mounted) state = locked;
  }

  /// True when the app can go on: it isn't over the lock screen, or the
  /// coach has just unlocked. False when they cancelled: nothing happens.
  Future<bool> unlock() async {
    if (!state) return true;
    final unlocked = await ref.read(lockScreenProvider).unlock();
    if (unlocked && ref.mounted) state = false;
    return unlocked;
  }
}
