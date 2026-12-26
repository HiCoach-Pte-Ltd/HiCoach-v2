import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where one small value is kept on the phone: the sign-in token, and the side
/// of the app used last. [SecureTokenStore] is the real one;
/// [InMemoryTokenStore] is for tests.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

class InMemoryTokenStore implements TokenStore {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async => _token = token;

  @override
  Future<void> clear() async => _token = null;
}

/// Keeps the value in the platform's secure storage (Keychain on iOS,
/// Keystore-backed storage on Android) so it survives app restarts.
class SecureTokenStore implements TokenStore {
  const SecureTokenStore([this._key = _signInKey, this._inBrowser = kIsWeb]);

  final String _key;
  final bool _inBrowser;

  static const _signInKey = 'hicoach_session_token';
  static const _storage = FlutterSecureStorage();

  /// The sign-in the phone's storage refused to keep. It lasts until the app is
  /// closed, so someone with a broken storage can still sign in. Only the
  /// sign-in: what the app does once per phone must not be taken as kept.
  static String? _refusedSignIn;

  bool get _isSignIn => _key == _signInKey;

  @override
  Future<String?> read() async {
    if (_isSignIn && _refusedSignIn != null) return _refusedSignIn;
    try {
      return await _storage.read(key: _key);
    } on Object {
      // A browser that blocks cookies has no storage at all, and every request
      // reads the sign-in first: nothing is kept, so they can still sign in. A
      // phone may only be locked, and must not take that for being signed out.
      if (_isSignIn && _inBrowser) return null;
      rethrow;
    }
  }

  @override
  Future<void> write(String token) async {
    try {
      await _storage.write(key: _key, value: token);
      if (_isSignIn) _refusedSignIn = null;
    } on Object {
      if (!_isSignIn) rethrow;
      _refusedSignIn = token;
    }
  }

  @override
  Future<void> clear() {
    if (_isSignIn) _refusedSignIn = null;
    return _storage.delete(key: _key);
  }
}
