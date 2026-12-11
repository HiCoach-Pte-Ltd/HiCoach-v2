import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/token_store.dart';

void main() {
  test('secure store reads, writes and clears', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final s = SecureTokenStore();
    expect(await s.read(), isNull);
    await s.write('abc');
    expect(await s.read(), 'abc');
    // The side used last is kept apart from the token.
    expect(await const SecureTokenStore('hicoach_last_side').read(), isNull);
    await s.clear();
    expect(await s.read(), isNull);
  });
}
