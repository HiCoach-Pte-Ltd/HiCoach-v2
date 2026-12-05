import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no dead-end empty-state copy is left in lib/', () {
    const gone = [
      'No lessons this week',
      'No lessons this day',
      'No requests waiting',
      'No completed lessons yet',
      'No lessons today',
      'No cancelled lessons',
      'Earned so far',
      'more booked',
    ];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final text = f.readAsStringSync();
      for (final s in gone) {
        expect(text.contains(s), isFalse, reason: '"$s" is still in ${f.path}');
      }
    }
  });
}
