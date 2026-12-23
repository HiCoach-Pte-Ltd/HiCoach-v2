import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FAULT ON PURPOSE: this must turn the check red', () => expect(1, 2));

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

  // Coach screens audit, finding 23: "computer’s" sat beside "Alex's card".
  // The app writes the straight apostrophe everywhere.
  test('the app uses one kind of apostrophe', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        expect(
          lines[i].contains('\u2019'),
          isFalse,
          reason: 'curly apostrophe at ${f.path}:${i + 1}',
        );
      }
    }
  });
}
