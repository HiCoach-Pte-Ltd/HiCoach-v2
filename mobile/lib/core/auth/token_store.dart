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
  const SecureTokenStore([this._key = 'hicoach_session_token']);

  final String _key;

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}
