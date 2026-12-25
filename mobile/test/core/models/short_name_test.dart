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

  test('a comma after the first word is left out', () {
    expect(['Tan, Wei Ming', 'Mrs Lee, Hui Min'].map(shortName), [
      'Tan',
      'Mrs Lee',
    ]);
  });

  test('an emoji in front of a name is passed over', () {
    expect(['👧🏽 Mia', '🎾 Coach Ben', '🎾', '陈伟明'].map(shortName), [
      'Mia',
      'Coach Ben',
      '🎾',
      '陈伟明',
    ]);
  });

  test('an initial is a whole letter or a whole emoji, never half of one', () {
    expect(
      [
        'lisa',
        '👧🏽 Mia',
        '(Mum) Jo',
        '陈伟明',
        'மீனா',
        '👨‍👩‍👧',
        '🇸🇬',
        '',
      ].map(initialOf),
      ['L', 'M', 'M', '陈', 'மீ', '👨‍👩‍👧', '🇸🇬', ''],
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
