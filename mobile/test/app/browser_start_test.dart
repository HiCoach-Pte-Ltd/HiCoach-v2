import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The page the browser shows before the app can draw (web/index.html). No test here runs a
/// browser: this holds what it needs to go away and to say when it can't go on.
void main() {
  final page = File('web/index.html').readAsStringSync();

  test(
    'the start in a browser is not blank, and leaves with the first frame',
    () {
      expect(page, contains('<div id="start">'));
      expect(page, contains('aria-label="Loading"'));
      expect(page, contains('addEventListener("flutter-first-frame"'));
    },
  );

  test('a weak signal has the same words as in the app', () {
    final waiting = File('lib/core/widgets/waiting.dart').readAsStringSync();
    const line = 'Still trying to reach HiCoach. Your signal may be weak.';
    expect(waiting.replaceAll(r'\n', ' '), contains(line));
    expect(page, contains(line));
  });

  test('a file that does not arrive is said, with a way to try again', () {
    expect(page, contains('addEventListener("error", failed, true)'));
    expect(page, contains('addEventListener("unhandledrejection", failed)'));
    expect(page, contains('>Try again</button>'));
    // The start is in the page before the script that can fail.
    expect(
      page.indexOf('addEventListener("error"'),
      lessThan(page.indexOf('src="flutter_bootstrap.js"')),
    );
  });

  test('nothing comes from Google that no word is written in, and the big file is asked for at once', () {
    // Flutter fetches Roboto from Google unless the app has a font of that name.
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('- family: Roboto'),
    );
    expect(
      page,
      contains('<link rel="preload" href="main.dart.js" as="script">'),
    );
    expect(
      page,
      contains('href="assets/FontManifest.json" as="fetch" crossorigin'),
    );
  });
}
