import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/models/line_names.dart';
import 'package:hi_coach/core/models/short_name.dart';

void main() {
  test('a first name, or a title with the name after it', () {
    expect(
      [
        'Lisa Moh',
        ' Tom ',
        'Mrs Lee Hui Min',
        'mr. Ong',
        'Mdm  Goh',
        'Mr',
        'Drew Tan',
        '',
      ].map(shortName),
      ['Lisa', 'Tom', 'Mrs Lee', 'mr. Ong', 'Mdm Goh', 'Mr', 'Drew', ''],
    );
  });

  test('two people with the same title are told apart', () {
    expect(lineNames(['Mrs Lee Hui Min', 'Mrs Goh', 'Mrs Lee Ai Ling']), {
      'Mrs Lee Hui Min': 'Mrs Lee Hui Min',
      'Mrs Goh': 'Mrs Goh',
      'Mrs Lee Ai Ling': 'Mrs Lee Ai Ling',
    });
  });
}
