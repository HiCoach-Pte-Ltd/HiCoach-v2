import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/push_opening.dart' show readAfterLostAnswer;
import '../../core/api/api_error.dart';
import 'lesson_controller.dart';
import 'lesson_details.dart';

/// The lessons whose record is on its way: a second tap then does nothing.
final _sending = <String>{};

/// Records that the student didn't show up, or takes it back ([undo]). It
/// happens at once, with no question first: nobody is told, no money moves,
/// and it can be undone. [student] is who pays, by first name.
Future<void> changeStudentNoShow(
  BuildContext context, {
  required String lessonId,
  required String student,
  bool undo = false,
}) async {
  if (!_sending.add(lessonId)) return;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context);
  final api = container.read(apiClientProvider);
  final path = '/api/v1/coach/lessons/$lessonId/student_no_show';
  String message;
  try {
    final json = undo ? await api.delete(path) : await api.post(path);
    final details = LessonDetails.fromJson(json);
    container.read(lessonDetailsProvider(lessonId).notifier).replace(details);
    message = undo
        ? 'Undone. The no-show is no longer recorded.'
        : "Recorded. $student isn't told.";
  } on ApiError catch (e) {
    if (e.status == 401) return;
    message = e.message;
    // Refused: the lesson as it now stands comes from the API.
    container.invalidate(lessonDetailsProvider(lessonId));
  } on FormatException {
    message = unreadableAnswer;
    readAfterLostAnswer(container);
  } finally {
    _sending.remove(lessonId);
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
