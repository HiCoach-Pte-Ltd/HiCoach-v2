// Writes the entry files the pull request check runs the tests from:
//
//   flutter test --concurrency=4 $(dart tool/bundle_tests.dart)
//
// `flutter test` starts one test process per file, and each one compiles and
// warms up the whole app again. Here the test files share a few processes, so
// that happens a few times instead of once per file. The tests are the same
// ones, each under its own file's name, and plain `flutter test` still works.
//
// Files in one process share its state. A file that changes something no test
// can put back runs in a process of its own (see _leavesSomethingBehind).
import 'dart:io';

/// One for each of the runner's processors. The files that run alone are short
/// and come last, so that no processor is idle for long at the end.
const bundles = 4;

/// Fonts can't be unloaded, a real server needs a process where no screen test
/// has turned real connections off, and the app's first build
/// (attachRootWidget) needs one where nothing has been built yet.
final _leavesSomethingBehind = RegExp(
  r'FontLoader|loadAppFonts|HttpServer|attachRootWidget',
);

void main() {
  final code = {
    for (final file in Directory('test').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
  };
  final tests = code.keys.where((f) => f.endsWith('_test.dart')).toList()
    ..sort();
  final helpers = [
    for (final MapEntry(key: file, value: text) in code.entries)
      if (!file.endsWith('_test.dart') && text.contains(_leavesSomethingBehind))
        file.split('/').last,
  ];
  bool alone(String file) =>
      code[file]!.contains(_leavesSomethingBehind) ||
      helpers.any((helper) => code[file]!.contains("/$helper'"));

  // An annotation for a whole file (@Timeout, @TestOn, @Skip) has no effect on
  // an imported file.
  for (final file in tests) {
    if (RegExp(r'^@\w+', multiLine: true).hasMatch(code[file]!)) {
      stderr.writeln('$file: put the annotation on the tests, not the file.');
      exit(1);
    }
  }

  final out = Directory('build/all_tests');
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);
  void write(String name, List<String> files) {
    final path = '${out.path}/${name}_test.dart';
    File(path).writeAsStringSync(
      [
        "import 'package:flutter_test/flutter_test.dart';",
        for (final (i, file) in files.indexed) "import '../../$file' as t$i;",
        'void main() {',
        for (final (i, file) in files.indexed) "  group('$file', t$i.main);",
        '}',
        '',
      ].join('\n'),
    );
    stdout.writeln(path);
  }

  final apart = tests.where(alone).toList();
  final together = tests.where((file) => !alone(file)).toList();
  for (var i = 0; i < bundles; i++) {
    write('together_$i', [
      for (var n = i; n < together.length; n += bundles) together[n],
    ]);
  }
  for (final (i, file) in apart.indexed) {
    write('alone_$i', [file]);
  }
  stderr.writeln(
    '${together.length} test files in $bundles processes, '
    '${apart.length} in their own.',
  );
}
