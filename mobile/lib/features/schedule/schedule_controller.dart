import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'schedule_models.dart';

/// The coach's four weeks (the API's default range). Dropped when the screen
/// is left; reload with `ref.invalidate`.
final scheduleProvider = FutureProvider.autoDispose<ScheduleData>((ref) async {
  final json = await ref.watch(apiClientProvider).get('/api/v1/coach/schedule');
  final data = ScheduleData.fromJson(json);
  if (ref.mounted) {
    ref.read(requestsWaitingProvider.notifier).set(data.requestsWaiting);
  }
  return data;
});

/// Everything waiting for the coach's answer, oldest first.
final requestsProvider = FutureProvider.autoDispose<List<CoachRequest>>((
  ref,
) async {
  final json = await ref.watch(apiClientProvider).get('/api/v1/coach/requests');
  return CoachRequest.listFromJson(json);
});

/// The paged lists behind the Completed and Cancelled filters.
enum LessonListKind {
  completed('completed'),
  cancelled('cancelled');

  const LessonListKind(this.wire);
  final String wire;
}

/// The pages loaded so far.
class LessonListState {
  const LessonListState({
    required this.page,
    this.moreFailed = false,
    this.loadingMore = false,
  });

  /// Every lesson loaded so far, with the next page number (null at the end).
  final LessonPage page;

  /// The last attempt to load the next page failed.
  final bool moreFailed;
  final bool loadingMore;

  LessonListState copyWith({
    LessonPage? page,
    bool? moreFailed,
    bool? loadingMore,
  }) => LessonListState(
    page: page ?? this.page,
    moreFailed: moreFailed ?? this.moreFailed,
    loadingMore: loadingMore ?? this.loadingMore,
  );
}

final lessonListProvider = AsyncNotifierProvider.autoDispose
    .family<LessonListController, LessonListState, LessonListKind>(
      LessonListController.new,
    );

class LessonListController extends AsyncNotifier<LessonListState> {
  LessonListController(this.kind);

  final LessonListKind kind;

  Future<LessonPage> _fetch(int page) async {
    final json = await ref
        .read(apiClientProvider)
        .get(
          '/api/v1/coach/lessons',
          query: {'list': kind.wire, 'page': '$page'},
        );
    return LessonPage.fromJson(json);
  }

  @override
  Future<LessonListState> build() async =>
      LessonListState(page: await _fetch(1));

  /// Adds the next page to the end of the list. A failure keeps what is
  /// shown and sets [LessonListState.moreFailed].
  Future<void> loadMore() async {
    final current = state.value;
    final next = current?.page.nextPage;
    if (current == null || next == null || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, moreFailed: false));
    try {
      final more = await _fetch(next);
      if (!ref.mounted) return;
      state = AsyncData(
        LessonListState(
          page: LessonPage(
            lessons: [...current.page.lessons, ...more.lessons],
            nextPage: more.nextPage,
          ),
        ),
      );
    } on Object {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(loadingMore: false, moreFailed: true));
    }
  }
}
