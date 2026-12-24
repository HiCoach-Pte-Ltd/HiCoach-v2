import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/models/json_fields.dart';

void main() {
  test('an answer the app cannot read gives the shared sentence', () {
    expect(readAnswer(() => 5), 5);
    expect(
      () => readAnswer(() => jsonString(const {}, 'id')),
      throwsA(
        isA<ApiError>()
            .having((e) => e.message, 'message', unreadableAnswer)
            .having((e) => e.code, 'code', 'unexpected_response'),
      ),
    );
  });

  test('no file types the old sentence for it', () {
    final typed = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (file.readAsStringSync().contains('the app does not understand'))
            file.path,
    ];
    expect(typed, isEmpty);
  });
}
