import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/line_names.dart';

void main() {
  test('someone with no name yet is the student, never "New"', () {
    expect(firstNameOf('Lisa Moh'), 'Lisa');
    expect(firstNameOf('New student'), 'the student');
    expect(firstNameOf('Newton Tan'), 'Newton');
    expect(
      sentenceCase("${firstNameOf('New student')} sees this."),
      'The student sees this.',
    );
    expect(lineNames(['New student', 'Lisa Moh']), {
      'New student': 'the student',
      'Lisa Moh': 'Lisa',
    });
  });
}
