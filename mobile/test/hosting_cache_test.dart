import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The coach app in a browser (coach.hicoach.app). Flutter's asset files keep
// the same names from one build to the next (assets/FontManifest.json, the icon
// fonts), so a browser that keeps them for an hour pairs new code with old
// fonts: on 9 Dec 2026 every Material Symbols icon showed as a box for an hour
// after the icons changed. Every file is checked with the server on each visit;
// an unchanged one comes back as "not modified" without being downloaded again.
void main() {
  final hosting =
      (jsonDecode(File('firebase.json').readAsStringSync())
              as Map<String, dynamic>)['hosting']
          as Map<String, dynamic>;
  final rules = (hosting['headers'] as List).cast<Map<String, dynamic>>();

  String? cacheControl(Map<String, dynamic> rule) => (rule['headers'] as List)
      .cast<Map<String, dynamic>>()
      .where((h) => h['key'] == 'Cache-Control')
      .map((h) => h['value'] as String)
      .firstOrNull;

  test('every file is checked again on each visit', () {
    final everything = rules.where((r) => r['source'] == '**');
    expect(everything, hasLength(1));
    expect(cacheControl(everything.single), 'no-cache');
  });

  // As hicoach.app answers: another site showing the app in a frame could have a
  // signed-in coach press its buttons unseen.
  test('no other site can show the app in a frame', () {
    final everything = rules.singleWhere((r) => r['source'] == '**');
    final headers = {
      for (final h in (everything['headers'] as List).cast<Map>())
        h['key']: h['value'],
    };
    expect(headers['X-Frame-Options'], 'DENY');
    expect(headers['X-Content-Type-Options'], 'nosniff');
  });

  test('no file is kept by the browser without checking', () {
    for (final rule in rules) {
      final value = cacheControl(rule);
      if (value == null) continue;
      expect(
        value,
        isNot(contains('max-age')),
        reason: '${rule['source']} would be kept for a while unchecked',
      );
      expect(
        value,
        isNot(contains('immutable')),
        reason: '${rule['source']} would be kept for good unchecked',
      );
    }
  });
}
