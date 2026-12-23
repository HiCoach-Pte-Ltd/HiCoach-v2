import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/token_store.dart';

void main() {
  // First: setMockInitialValues below takes the channel's place for good.
  test('a phone that refuses to keep the sign-in still has it until the app closes', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    var refuses = true;
    String? kept;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            if (call.method == 'write') {
              if (refuses) throw PlatformException(code: 'refused');
              kept = (call.arguments as Map)['value'] as String;
            }
            if (call.method == 'delete') kept = null;
            return call.method == 'read' ? kept : null;
          },
        );
    const s = SecureTokenStore();
    await s.write('abc');
    expect(await s.read(), 'abc');
    await s.clear();
    expect(await s.read(), isNull);

    // Anything else says so: "asked once" must not be taken as kept.
    await expectLater(
      const SecureTokenStore('hicoach_last_side').write('coach'),
      throwsA(isA<PlatformException>()),
    );

    await s.write('abc');
    refuses = false;
    await s.write('def');
    expect([await s.read(), kept], ['def', 'def']);
  });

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
