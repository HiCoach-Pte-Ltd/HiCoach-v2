import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_error.dart';
import 'package:hi_coach/core/models/json_fields.dart';

/// Files that still type the old sentence. Take one off once it says
/// [unreadableAnswer]; add none.
const _left = {
  'briefing/briefing_screen.dart',
  'chat/new_chat_screen.dart',
  'insights/stats_screen.dart',
  'lesson/disagreement_files.dart',
  'lesson/lesson_screen.dart',
  'lesson/reschedule_screen.dart',
  'lesson/student_no_show.dart',
  'lesson/weather_sheet.dart',
  'links/new_lesson_screen.dart',
  'packages/packages_screen.dart',
  'packages/send_package_form.dart',
  'schedule/requests_alarm.dart',
  'schedule/schedule_controller.dart',
  'settings/promo_codes_screen.dart',
  'settings/rates_screen.dart',
  'student_holiday/student_holiday_controller.dart',
  'students/student_card.dart',
  'students/student_screen.dart',
};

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

  test('no other file types a sentence of its own for it', () {
    final typed = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (file.readAsStringSync().contains('the app does not understand'))
            file.path.replaceFirst('lib/features/', ''),
    ];
    expect(typed.where((path) => !_left.contains(path)), isEmpty);
  });
}
