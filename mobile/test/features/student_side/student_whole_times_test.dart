import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../../support/student_screens.dart';
import '../../support/word_split.dart';
import '../home/large_text_test.dart' show testAt;
import '../students/students_screen_test.dart' show loadAppFonts;

void main() {
  for (final (width, scale) in const [
    (320.0, 1.0),
    (360.0, 1.3),
    (390.0, 1.0),
    (320.0, 2.0),
    (390.0, 2.0),
  ]) {
    for (final (name, route) in studentScreens) {
      testAt(
        '$name keeps each time by its am or pm',
        Size(width, 14000),
        scale,
        (t) async {
          await t.runAsync(loadAppFonts);
          await openStudent(t, studentApp(), route);
          expect(splitTimes(t), isEmpty);
        },
      );
    }
  }
}
