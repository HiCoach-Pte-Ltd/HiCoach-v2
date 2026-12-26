import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/shows_answer.dart';
import 'lesson_details.dart';

/// One lesson of the coach, as the lesson details screen shows it. Dropped when
/// the screen is left, so every visit starts from the API. Reload with
/// `ref.invalidate(lessonDetailsProvider(id))`.
final lessonDetailsProvider = AsyncNotifierProvider.autoDispose
    .family<LessonController, LessonDetails, String>(LessonController.new);

class LessonController extends AsyncNotifier<LessonDetails>
    with ShowsAnswer<LessonDetails> {
  LessonController(this.id);

  final String id;

  @override
  Future<LessonDetails> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/lessons/$id');
    return LessonDetails.fromJson(json);
  }

  /// Shows [details] straight away: the API answered an action on this lesson
  /// with the lesson as it now stands.
  void replace(LessonDetails details) => showAnswer(details);
}
