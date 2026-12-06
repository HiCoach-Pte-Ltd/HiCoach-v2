import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/auth/token_store.dart';

void main() {
  test('in-memory store reads, writes and clears', () async {
    final s = InMemoryTokenStore();
    expect(await s.read(), isNull);
    await s.write('abc');
    expect(await s.read(), 'abc');
    await s.clear();
    expect(await s.read(), isNull);
  });
}
