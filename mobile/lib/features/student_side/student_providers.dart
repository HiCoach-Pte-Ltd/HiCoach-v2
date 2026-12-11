import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/models/json_fields.dart';
import 'student_models.dart';

// Each is dropped when its screen is left, so every visit starts from the API.
// None tries again by itself: the screen says what failed, with a button.

const _lessons = '/api/v1/student/lessons';

final studentHomeProvider = FutureProvider.autoDispose<StudentHome>(
  retry: (_, _) => null,
  (ref) async => StudentHome.fromJson(
    await ref.watch(apiClientProvider).get('/api/v1/student/home'),
  ),
);

/// Everything still to come, earliest first.
final comingUpProvider = FutureProvider.autoDispose<List<AgendaCard>>(
  retry: (_, _) => null,
  (ref) async => jsonList(
    await ref.watch(apiClientProvider).get(_lessons),
    'lessons',
    AgendaCard.fromJson,
  ),
);

final studentLessonProvider = FutureProvider.autoDispose
    .family<StudentLesson, String>(
      retry: (_, _) => null,
      (ref, id) async => StudentLesson.fromJson(
        await ref.watch(apiClientProvider).get('$_lessons/$id'),
      ),
    );

final pastLessonsProvider =
    AsyncNotifierProvider.autoDispose<PastLessonsController, PastLessons>(
      PastLessonsController.new,
      retry: (_, _) => null,
    );

class PastLessonsController extends AsyncNotifier<PastLessons> {
  @override
  Future<PastLessons> build() => _page(1);

  /// Adds the next 20 to the ones shown.
  Future<void> showMore() async {
    final next = state.value?.nextPage;
    if (next == null) return;
    final older = await _page(next);
    final shown = ref.mounted ? state.value : null;
    // Read again from the start meanwhile (pulled down): this page may not
    // follow on any more.
    if (shown == null || shown.nextPage != next) return;
    state = AsyncData(shown.followedBy(older));
  }

  Future<PastLessons> _page(int page) async => PastLessons.fromJson(
    await ref
        .read(apiClientProvider)
        .get('$_lessons/history', query: {'page': '$page'}),
  );
}
