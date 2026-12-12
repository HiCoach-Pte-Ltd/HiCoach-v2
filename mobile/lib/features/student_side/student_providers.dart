import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/models/json_fields.dart';
import 'booking_models.dart';
import 'student_models.dart';

// Each is dropped when its screen is left, so every visit starts from the API.
// None tries again by itself: the screen says what failed, with a button.

const _lessons = '/api/v1/student/lessons';

final studentHomeProvider = FutureProvider.autoDispose<StudentHome>(
  retry: (_, _) => null,
  (ref) async {
    final home = StudentHome.fromJson(
      await ref.watch(apiClientProvider).get('/api/v1/student/home'),
    );
    // Home carries the Messages tab's number too.
    ref.read(unreadMessagesProvider.notifier).set(home.unreadMessages);
    return home;
  },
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

final studentLessonProvider = AsyncNotifierProvider.autoDispose
    .family<StudentLessonController, StudentLesson, String>(
      StudentLessonController.new,
      retry: (_, _) => null,
    );

class StudentLessonController extends AsyncNotifier<StudentLesson> {
  StudentLessonController(this.id);

  final String id;

  String get _path => '$_lessons/$id';

  StudentLesson _read(Map<String, dynamic> json) =>
      StudentLesson.fromJson(json);

  StudentLesson _changed(Map<String, dynamic> json) =>
      StudentLesson.changed(json);

  @override
  Future<StudentLesson> build() async =>
      _read(await ref.watch(apiClientProvider).get(_path));

  /// Sends a change to the lesson (`/cancel`, `/move`, `/take_back`,
  /// `/requests/:id/accept`...) and shows its answer: the API's notice and the
  /// lesson as it now is. Home and Lessons are read again. Throws the API's
  /// refusal; the lesson stays as it was.
  Future<void> change(String path, {Map<String, dynamic>? body}) async {
    final json = await ref
        .read(apiClientProvider)
        .post('$_path/$path', body: body);
    final lesson = _changed(json);
    if (!ref.mounted) return;
    state = AsyncData(lesson);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider)
      ..invalidate(pastLessonsProvider);
  }
}

/// A weekly request's page, read and taken back like a lesson's.
final studentWeeklyRequestProvider = AsyncNotifierProvider.autoDispose
    .family<StudentLessonController, StudentLesson, String>(
      StudentWeeklyRequestController.new,
      retry: (_, _) => null,
    );

class StudentWeeklyRequestController extends StudentLessonController {
  StudentWeeklyRequestController(super.id);

  @override
  String get _path => '/api/v1/student/weekly_requests/$id';

  @override
  StudentLesson _read(Map<String, dynamic> json) =>
      StudentLesson.weeklyRequest(json);

  @override
  StudentLesson _changed(Map<String, dynamic> json) =>
      StudentLesson.weeklyRequestChanged(json);
}

/// A lesson the coach sent, by its link's code.
final lessonLinkProvider = AsyncNotifierProvider.autoDispose
    .family<LessonLinkController, LessonLinkPage, String>(
      LessonLinkController.new,
      retry: (_, _) => null,
    );

class LessonLinkController extends AsyncNotifier<LessonLinkPage> {
  LessonLinkController(this.code);

  final String code;

  String get _path => '/api/v1/student/lesson_links/$code';

  @override
  Future<LessonLinkPage> build() async =>
      LessonLinkPage.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Declines it and gives the API's notice. Sent twice, the API answers as
  /// the first time. Home and Lessons are read again. Throws the API's
  /// refusal; the link stays as it was.
  Future<String> decline() async {
    final json = await ref.read(apiClientProvider).post('$_path/decline');
    final notice = jsonString(json, 'notice');
    final page = LessonLinkPage.fromJson(jsonMap(json, 'lesson_link'));
    if (!ref.mounted) return notice;
    state = AsyncData(page);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider);
    return notice;
  }
}

/// A group class the family is in, by its id.
final groupClassProvider = AsyncNotifierProvider.autoDispose
    .family<GroupClassController, GroupClassPage, String>(
      GroupClassController.new,
      retry: (_, _) => null,
    );

class GroupClassController extends AsyncNotifier<GroupClassPage> {
  GroupClassController(this.id);

  final String id;

  String get _path => '/api/v1/student/group_classes/$id';

  @override
  Future<GroupClassPage> build() async =>
      GroupClassPage.fromJson(await ref.watch(apiClientProvider).get(_path));

  /// Cancels [learnerId]'s place, for [scope] (`this_class` or `every_week`).
  Future<({String notice, bool gone})> leave(String learnerId, String scope) =>
      _send('leave', {'learner_id': learnerId, 'scope': scope});

  /// Takes [learnerId] off the waiting list.
  Future<({String notice, bool gone})> stopWaiting(String learnerId) =>
      _send('stop_waiting', {'learner_id': learnerId});

  /// Sends a change and gives the API's notice; [gone] when this login can't
  /// read the class any more. Otherwise the page shows as it now reads. Sent
  /// twice, the API answers as the first time. Home and Lessons are read
  /// again. Throws the API's refusal; the page stays as it was.
  Future<({String notice, bool gone})> _send(
    String action,
    Map<String, dynamic> body,
  ) async {
    final json = await ref
        .read(apiClientProvider)
        .post('$_path/$action', body: body);
    final notice = jsonString(json, 'notice');
    final page = switch (jsonOptMap(json, 'group_class')) {
      final p? => GroupClassPage.fromJson(p),
      null => null,
    };
    if (!ref.mounted) return (notice: notice, gone: page == null);
    if (page != null) state = AsyncData(page);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider)
      ..invalidate(pastLessonsProvider);
    return (notice: notice, gone: page == null);
  }
}

/// The cancel sheet of lesson [id], for [scope] (null asks which first).
final cancelSheetProvider = FutureProvider.autoDispose
    .family<CancelSheet, ({String id, String? scope})>(
      retry: (_, _) => null,
      (ref, key) async => CancelSheet.fromJson(
        await ref
            .watch(apiClientProvider)
            .get('$_lessons/${key.id}/cancel', query: {'scope': ?key.scope}),
      ),
    );

/// The move sheet of lesson [id]: null [scope] asks what to move, and scope
/// `until` without [untilOn] asks until when.
final moveSheetProvider = FutureProvider.autoDispose
    .family<MoveSheet, ({String id, String? scope, String? untilOn})>(
      retry: (_, _) => null,
      (ref, key) async => MoveSheet.fromJson(
        await ref
            .watch(apiClientProvider)
            .get(
              '$_lessons/${key.id}/move',
              query: {'scope': ?key.scope, 'until_on': ?key.untilOn},
            ),
      ),
    );

/// Where booking coach [slug] is asked.
String bookingPath(String slug) => '/api/v1/student/coaches/$slug/booking';

/// The booking screen of coach [slug] at [minutes] (null: the API's 1 h).
final bookingScreenProvider = FutureProvider.autoDispose
    .family<BookingScreen, ({String slug, int? minutes})>(
      retry: (_, _) => null,
      (ref, key) async => BookingScreen.fromJson(
        await ref
            .watch(apiClientProvider)
            .get(
              bookingPath(key.slug),
              query: {'length': ?key.minutes?.toString()},
            ),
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
