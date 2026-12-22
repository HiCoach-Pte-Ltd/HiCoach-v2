import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A plain close of what is on top, as a statement of its own. A button's
/// `onPressed: () => Navigator.of(context).pop()` is a tap, not an answer.
final _plainPop = RegExp(
  r'^(if \(.*mounted\) |return )?'
  r'(Navigator\.(of\(.*\)\.)?|navigator\.)(pop|maybePop)\b',
);

/// Where a function of the file or of a class begins: the lines in between
/// belong to it.
final _begins = RegExp(r'^(  )?[A-Za-z@].*');

/// The plain pops that come after an `await` in the same function.
List<String> plainPopsAfterAwait(String name, List<String> lines) {
  final found = <String>[];
  var waited = false;
  for (final (i, line) in lines.indexed) {
    if (_begins.hasMatch(line)) waited = false;
    if (waited && _plainPop.hasMatch(line.trim())) found.add('$name:${i + 1}');
    if (RegExp(r'\bawait\b').hasMatch(line)) waited = true;
  }
  return found;
}

void main() {
  // A sheet closed by hand while its answer was on its way: a plain pop then
  // closed the page under it.
  test('nothing in lib/ closes with a plain pop once an answer came', () {
    final found = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          ...plainPopsAfterAwait(f.path, f.readAsLinesSync()),
    ];
    expect(
      found,
      isEmpty,
      reason: 'use closeLessonSheet (lib/core/widgets/sheet_answers.dart)',
    );
  });

  test('the check sees a plain pop after an await, and only that', () {
    List<String> check(String source) =>
        plainPopsAfterAwait('a.dart', source.split('\n'));
    expect(
      check('''
  Future<void> _send() async {
    await call();
    if (mounted) Navigator.of(context).pop();
  }'''),
      ['a.dart:3'],
    );
    expect(
      check('''
  Future<void> _ask() async {
    final sure = await showDialog<bool>(
      builder: (_) => TextButton(
        onPressed: () => Navigator.of(context).pop(true),
      ),
    );
  }

  void _close() {
    Navigator.of(context).pop();
  }'''),
      isEmpty,
    );
  });
}
