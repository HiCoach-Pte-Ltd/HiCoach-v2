import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/api/api_client.dart';
import '../../core/api/shows_answer.dart';
import '../../core/app_in_view.dart';
import '../../core/auth/session_controller.dart';
import '../../core/calendar/phone_calendar_sync.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/json_fields.dart';
import '../../core/offline/last_loaded.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import 'account_models.dart';
import 'booking_models.dart';
import 'card_models.dart';
import 'find_coach_models.dart';
import 'follows_others.dart';
import 'holiday_models.dart';
import 'package_models.dart';
import 'payments_models.dart';
import 'review_models.dart';
import 'student_models.dart';

// Each is dropped when its screen is left, so every visit starts from the API.
// None tries again by itself: the screen says what failed, with a button.

const _lessons = '/api/v1/student/lessons';

/// Home. With no signal it is the copy kept on the phone, as the coach's Home
/// is (core/offline/last_loaded.dart), and a fresh one is tried for every 2
/// minutes.
final studentHomeProvider = FutureProvider.autoDispose<StudentHome>(
  retry: (_, _) => null,
  (ref) async {
    final api = ref.watch(apiClientProvider);
    final now = ref.read(clockProvider)();
    final json = await loadOrLastKept(
      ref,
      store: ref.read(lastStudentHomeStoreProvider),
      since: studentHomeOfflineSinceProvider,
      load: () => api.get('/api/v1/student/home'),
      now: now,
    );
    if (!ref.mounted) return StudentHome.fromJson(json);
    final since = ref.read(studentHomeOfflineSinceProvider);
    final home = StudentHome.fromJson(
      json,
      anotherDay:
          since != null &&
          SgFormat.day(SgFormat.toSingapore(since)) !=
              SgFormat.day(SgFormat.toSingapore(now)),
    );
    if (since != null) {
      // Coming back from the background reads Home by itself.
      final again = Timer(const Duration(minutes: 2), () {
        if (appInView) ref.invalidateSelf();
      });
      ref.onDispose(again.cancel);
      return home;
    }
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

class StudentLessonController extends AsyncNotifier<StudentLesson>
    with ShowsAnswer<StudentLesson> {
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
  /// refusal; the lesson stays as it was ([readAgain] says how it stands
  /// after one). [put] sends a PUT (adding files to a disagreement). Answers
  /// the notice.
  Future<String?> change(
    String path, {
    Map<String, dynamic>? body,
    bool put = false,
  }) {
    final sent = _send(path, body: body, put: put);
    changing = sent.then((_) {}, onError: (_) {});
    return sent;
  }

  /// Done when the last [change] is answered, whatever the answer. A read sent
  /// before then can land after it and show the lesson as it was.
  Future<void>? changing;

  Future<String?> _send(
    String path, {
    required Map<String, dynamic>? body,
    required bool put,
  }) async {
    final api = ref.read(apiClientProvider);
    final json = put
        ? await api.put('$_path/$path', body: body)
        : await api.post('$_path/$path', body: body);
    final lesson = _changed(json);
    if (ref.mounted) _show(lesson);
    return lesson.notice;
  }

  /// The lesson as it stands after a change that wasn't answered, or was
  /// refused: a lost answer may have been a yes. Null when it can't be read;
  /// the page then keeps what it had.
  Future<StudentLesson?> readAgain() async {
    try {
      final lesson = _read(await ref.read(apiClientProvider).get(_path));
      if (ref.mounted) _show(lesson);
      return lesson;
    } on Object {
      return null;
    }
  }

  void _show(StudentLesson lesson) {
    showAnswer(lesson);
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

class LessonLinkController extends AsyncNotifier<LessonLinkPage>
    with ReadsQuietly, ShowsAnswer<LessonLinkPage> {
  LessonLinkController(this.code);

  final String code;

  String get _path => '/api/v1/student/lesson_links/$code';

  @override
  Future<LessonLinkPage> build() {
    ref.watch(apiClientProvider);
    return _read();
  }

  Future<LessonLinkPage> _read() async =>
      LessonLinkPage.fromJson(await ref.read(apiClientProvider).get(_path));

  /// The link as it stands now ([readQuietly]).
  Future<({LessonLinkPage before, LessonLinkPage now})?> follow() =>
      readQuietly(_read);

  /// Declines it and gives the API's notice. Sent twice, the API answers as
  /// the first time. Home and Lessons are read again. Throws the API's
  /// refusal; the link stays as it was. [shown] is the question's own.
  Future<String> decline(String? shown) =>
      _answer('decline', {'shown': ?shown});

  /// Accepts it with what `accept` asked for ([body]) and gives the API's
  /// notice; the link then reads as booked, or as taken when the time went
  /// meanwhile. As [decline] otherwise.
  Future<String> accept(Map<String, Object> body) => _answer('accept', body);

  /// Saves the place picked from the suggestions with the coach's distance
  /// charge; the link reads again with its new price.
  Future<void> place(String ticket, String session) async {
    final json = await ref
        .read(apiClientProvider)
        .post('$_path/place', body: {'ticket': ticket, 'session': session});
    final page = LessonLinkPage.fromJson(jsonMap(json, 'lesson_link'));
    if (ref.mounted) showAnswer(page);
  }

  Future<String> _answer(String action, [Map<String, Object>? body]) async {
    final json = await ref
        .read(apiClientProvider)
        .post('$_path/$action', body: body);
    final notice = jsonString(json, 'notice');
    final page = LessonLinkPage.fromJson(jsonMap(json, 'lesson_link'));
    if (!ref.mounted) return notice;
    showAnswer(page);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider);
    return notice;
  }
}

/// A group class, by its id for one the family is in, or by its link's code.
/// `week` ("2026-12-30") is another week of a weekly class the family has a
/// place in, as its link says.
typedef ClassKey = ({String id, String? week});

final groupClassProvider = AsyncNotifierProvider.autoDispose
    .family<GroupClassController, GroupClassPage, ClassKey>(
      GroupClassController.new,
      retry: (_, _) => null,
    );

/// What a change of a class answers: the API's notice, if any, and the class as
/// it [now] reads, null once this login can't read it any more.
typedef ClassAnswer = ({String? notice, GroupClassPage? now});

class GroupClassController extends AsyncNotifier<GroupClassPage>
    with ShowsAnswer<GroupClassPage> {
  GroupClassController(this.key);

  final ClassKey key;

  static const _classes = '/api/v1/student/group_classes';

  /// The class shown, by its own id: only the family's own class has a place
  /// to give up.
  String get _path => '$_classes/${state.requireValue.id}';

  @override
  Future<GroupClassPage> build() async => GroupClassPage.fromJson(
    await ref
        .watch(apiClientProvider)
        .get('$_classes/${key.id}', query: {'week': ?key.week}),
  );

  /// Cancels [learnerId]'s place, for [scope] (`this_class` or `every_week`),
  /// at [shownCost], what the class said that costs.
  Future<ClassAnswer> leave(
    String learnerId,
    String scope,
    String? shownCost,
  ) => _send('$_path/leave', {
    'learner_id': learnerId,
    'scope': scope,
    'shown_cost': ?shownCost,
  });

  /// Takes [learnerId] off the waiting list.
  Future<ClassAnswer> stopWaiting(String learnerId) =>
      _send('$_path/stop_waiting', {'learner_id': learnerId});

  /// Changes [learnerId], in line, to the other [way] of waiting. [shown]
  /// came with it.
  Future<ClassAnswer> changeWay(
    String apiPath,
    String learnerId,
    String way,
    String? shown,
  ) => _send(apiPath, {'learner_id': learnerId, 'way': way, 'shown': ?shown});

  /// Reports at [apiPath] that the coach didn't show up for [learnerId]'s
  /// place, or takes the report back. Or reports weather there, which
  /// stopped play at [stoppedAt]; null before the class.
  Future<ClassAnswer> answerNoShow(
    String apiPath,
    String learnerId, {
    String? stoppedAt,
  }) => _send(apiPath, {'learner_id': learnerId, 'stopped_at': ?stoppedAt});

  /// Sends what the family writes about one of its places to [path], or with
  /// [put] adds files to it.
  Future<ClassAnswer> disagree(
    String path,
    Map<String, dynamic> body, {
    bool put = false,
  }) => _send(path, body, put: put);

  /// Joins the class or its waiting list at the step's [apiPath], for who
  /// [body] names.
  Future<ClassAnswer> join(String apiPath, Map<String, dynamic> body) =>
      _send(apiPath, body);

  /// Sends a change and gives the API's notice, if any, and the class as it
  /// now reads, which the page shows. Sent twice, the API answers as the
  /// first time. Home and Lessons are read again, also when the class turns out
  /// to have changed or the answer was lost. Throws the API's refusal; the page
  /// stays as it was.
  Future<ClassAnswer> _send(
    String path,
    Map<String, dynamic> body, {
    bool put = false,
  }) async {
    final api = ref.read(apiClientProvider);
    final Map<String, dynamic> json;
    try {
      json = put
          ? await api.put(path, body: body)
          : await api.post(path, body: body);
    } on ApiError catch (e) {
      if ((e.status == 409 || answerLost(e)) && ref.mounted) _readLists();
      rethrow;
    }
    final notice = jsonOptString(json, 'notice');
    final now = switch (jsonOptMap(json, 'group_class')) {
      final p? => GroupClassPage.fromJson(p),
      null => null,
    };
    if (!ref.mounted) return (notice: notice, now: now);
    if (now != null) showAnswer(now);
    _readLists();
    return (notice: notice, now: now);
  }

  void _readLists() => ref
    ..invalidate(studentHomeProvider)
    ..invalidate(comingUpProvider)
    ..invalidate(pastLessonsProvider);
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

/// Reporting weather on lesson [id]: the address its `report_weather.api_path`
/// names. Read here; reported through [StudentLessonController.change], so
/// the lesson's page shows the answer.
String weatherPath(String id) => '$_lessons/$id/weather';

final weatherScreenProvider = FutureProvider.autoDispose
    .family<WeatherScreen, String>(
      retry: (_, _) => null,
      (ref, id) async => WeatherScreen.fromJson(
        await ref.watch(apiClientProvider).get(weatherPath(id)),
      ),
    );

/// Reporting that the coach of lesson [id] didn't show up: the address its
/// `report_no_show.api_path` names. Read here; reported through
/// [StudentLessonController.change], so the lesson's page shows the answer.
String noShowPath(String id) => '$_lessons/$id/no_show';

final noShowScreenProvider = FutureProvider.autoDispose
    .family<LessonReportScreen, String>(
      retry: (_, _) => null,
      (ref, id) async => LessonReportScreen.fromJson(
        await ref.watch(apiClientProvider).get(noShowPath(id)),
      ),
    );

/// The same for one learner's place in class [id]: the address its
/// `report_no_show` names. Reported through
/// [GroupClassController.answerNoShow].
String classNoShowPath(String id) =>
    '/api/v1/student/group_classes/$id/no_show';

final classNoShowScreenProvider = FutureProvider.autoDispose
    .family<LessonReportScreen, ({String id, String learnerId})>(
      retry: (_, _) => null,
      (ref, key) async => LessonReportScreen.fromJson(
        await ref
            .watch(apiClientProvider)
            .get(classNoShowPath(key.id), query: {'learner_id': key.learnerId}),
      ),
    );

/// Reporting weather on class [id] for one learner's place: the address its
/// `report_weather` names.
String classWeatherPath(String id) =>
    '/api/v1/student/group_classes/$id/weather';

final classWeatherScreenProvider = FutureProvider.autoDispose
    .family<WeatherScreen, ({String id, String learnerId})>(
      retry: (_, _) => null,
      (ref, key) async => WeatherScreen.fromJson(
        await ref
            .watch(apiClientProvider)
            .get(
              classWeatherPath(key.id),
              query: {'learner_id': key.learnerId},
            ),
      ),
    );

/// Reporting a problem with lesson [id] (a disagreement), and adding files to
/// what was sent: the address its `report_disagreement.api_path` and
/// `add_disagreement_files.api_path` name. Read here; sent through
/// [StudentLessonController.change], so the lesson's page shows the answer.
/// With [placeId], the same for the family's place in class [id]
/// (`report_disagreement` there), sent through [GroupClassController.disagree].
String disagreementPath(String id, {String? placeId}) => placeId == null
    ? '$_lessons/$id/disagreement'
    : '/api/v1/student/group_classes/$id/disagreements/$placeId';

final disagreementScreenProvider = FutureProvider.autoDispose
    .family<DisagreementScreen, String>(
      retry: (_, _) => null,
      (ref, path) async => DisagreementScreen.fromJson(
        await ref.watch(apiClientProvider).get(path),
      ),
    );

/// Another time for skipped week [id]: read, and asked for with a POST.
String skippedWeekPath(String id) => '/api/v1/student/skipped_weeks/$id';

final skippedWeekProvider = FutureProvider.autoDispose
    .family<SkippedWeekScreen, String>(
      retry: (_, _) => null,
      (ref, id) async => SkippedWeekScreen.fromJson(
        await ref.watch(apiClientProvider).get(skippedWeekPath(id)),
      ),
    );

/// Where booking coach [slug] is asked.
String bookingPath(String slug) => '/api/v1/student/coaches/$slug/booking';

/// The booking screen of coach [slug] at [minutes] (null: the API's 1 h).
/// wanted: starts the person couldn't have, joined with commas, which the
/// suggested ones are near.
final bookingScreenProvider = FutureProvider.autoDispose
    .family<BookingScreen, ({String slug, int? minutes, String? wanted})>(
      retry: (_, _) => null,
      (ref, key) async {
        final hearts = ref.read(favouriteHeartsProvider);
        final screen = BookingScreen.fromJson(
          await ref
              .watch(apiClientProvider)
              .get(
                bookingPath(key.slug),
                query: {
                  'length': ?key.minutes?.toString(),
                  'wanted[]': ?key.wanted?.split(','),
                },
              ),
        );
        if (ref.mounted) {
          ref.read(favouriteHeartsProvider.notifier).read({
            key.slug: ?screen.coachHeart,
          }, before: hearts);
        }
        return screen;
      },
    );

/// Rating coach [slug]: the login's own review of them, read, saved and
/// deleted at one address (there is no review id).
String reviewPath(String slug) => '/api/v1/student/coaches/$slug/review';

final reviewScreenProvider = AsyncNotifierProvider.autoDispose
    .family<ReviewController, ReviewScreen, String>(
      ReviewController.new,
      retry: (_, _) => null,
    );

/// The rate screen. Saving and deleting answer with the API's notice and the
/// screen as it now reads; Home, the lessons, the booking screens and the
/// coach's reviews are read again, so "Rate Daniel" and the rating are right.
/// Each throws the API's refusal, and the screen stays as it was.
class ReviewController extends AsyncNotifier<ReviewScreen>
    with ShowsAnswer<ReviewScreen> {
  ReviewController(this.slug);

  final String slug;

  @override
  Future<ReviewScreen> build() async => ReviewScreen.fromJson(
    await ref.watch(apiClientProvider).get(reviewPath(slug)),
  );

  /// [stars] is null until one is picked: the API says what to pick. Sent
  /// twice, the API keeps one review. Only what is in [changed] (`stars`,
  /// `words`, `anonymous`) is changed: the rest may be newer on the server.
  Future<String> save(
    int? stars,
    String words, {
    required bool anonymous,
    required List<String> changed,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .put(
          reviewPath(slug),
          body: {
            'stars': stars,
            'words': words,
            'anonymous': anonymous,
            'changed': changed,
          },
        );
    return _answer(json).notice;
  }

  /// [gone] once the coach's screens are gone (their account switched off):
  /// the review is deleted all the same.
  Future<({String notice, bool gone})> delete() async =>
      _answer(await ref.read(apiClientProvider).delete(reviewPath(slug)));

  ({String notice, bool gone}) _answer(Map<String, dynamic> json) {
    final notice = jsonString(json, 'notice');
    final screen = switch (jsonOptMap(json, 'screen')) {
      final s? => ReviewScreen.fromJson(s),
      null => null,
    };
    if (!ref.mounted) return (notice: notice, gone: screen == null);
    if (screen != null) showAnswer(screen);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(studentLessonProvider)
      ..invalidate(bookingScreenProvider)
      ..invalidate(coachReviewsProvider);
    return (notice: notice, gone: screen == null);
  }
}

/// Every review of coach [slug] that shows, 20 at a time.
final coachReviewsProvider = AsyncNotifierProvider.autoDispose
    .family<CoachReviewsController, ReviewsPage, String>(
      CoachReviewsController.new,
      retry: (_, _) => null,
    );

class CoachReviewsController extends AsyncNotifier<ReviewsPage> {
  CoachReviewsController(this.slug);

  final String slug;

  /// Read again, the list keeps as many reviews as were shown.
  @override
  Future<ReviewsPage> build() async {
    final shown = state.value?.reviews.length ?? 0;
    var list = await _page(1);
    while (list.reviews.length < shown) {
      final next = list.nextPage;
      if (next == null) break;
      list = list.followedBy(await _page(next));
    }
    return list;
  }

  /// "Older reviews": adds the next 20 to the ones shown.
  Future<void> showMore() async {
    final next = state.value?.nextPage;
    if (next == null) return;
    final older = await _page(next);
    final shown = ref.mounted ? state.value : null;
    // Read again from the start meanwhile: this page may not follow on.
    if (shown == null || shown.nextPage != next) return;
    state = AsyncData(shown.followedBy(older));
  }

  Future<ReviewsPage> _page(int page) async => ReviewsPage.fromJson(
    await ref
        .read(apiClientProvider)
        .get('/api/v1/student/coaches/$slug/reviews', query: {'page': '$page'}),
  );
}

/// Find a coach with these filters (slice 11, piece 8), 20 coaches at a time.
final findCoachProvider = AsyncNotifierProvider.autoDispose
    .family<FindCoachController, FindCoachPage, FindCoachQuery>(
      FindCoachController.new,
      retry: (_, _) => null,
    );

class FindCoachController extends AsyncNotifier<FindCoachPage> {
  FindCoachController(this.query);

  final FindCoachQuery query;

  /// Read again, the list keeps as many coaches as were shown.
  @override
  Future<FindCoachPage> build() async {
    final shown = state.value?.coaches.length ?? 0;
    var list = await _page(1);
    while (list.coaches.length < shown) {
      final next = list.nextPage;
      if (next == null) break;
      list = list.followedBy(await _page(next));
    }
    return list;
  }

  /// "Show more coaches": adds the next 20 under the ones shown.
  Future<void> showMore() async {
    final next = state.value?.nextPage;
    if (next == null) return;
    final more = await _page(next);
    final shown = ref.mounted ? state.value : null;
    // Read again from the start meanwhile: this page may not follow on.
    if (shown == null || shown.nextPage != next) return;
    state = AsyncData(shown.followedBy(more));
  }

  Future<FindCoachPage> _page(int page) async {
    final hearts = ref.read(favouriteHeartsProvider);
    final list = FindCoachPage.fromJson(
      await ref
          .read(apiClientProvider)
          .get('/api/v1/student/explore', query: query.toQuery(page)),
    );
    if (ref.mounted) {
      ref.read(favouriteHeartsProvider.notifier).read({
        for (final card in [...list.favourites, ...list.coaches])
          card.slug: ?card.heart,
      }, before: hearts);
    }
    return list;
  }
}

/// The heart's state as the server last answered it, by coach address, for
/// the rest of the sign-in: every heart of that coach (on Find a coach, in
/// "Your favourites", on the booking screen) shows the same answer.
final favouriteHeartsProvider =
    NotifierProvider<FavouriteHearts, Map<String, ({bool on, String label})>>(
      FavouriteHearts.new,
    );

class FavouriteHearts extends Notifier<Map<String, ({bool on, String label})>> {
  @override
  Map<String, ({bool on, String label})> build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return const {};
  }

  /// The hearts a screen was read with, for a coach taken out on hicoach.app
  /// since. One pressed after [before], when that read began, stays as its own
  /// answer said.
  void read(
    Map<String, ({bool on, String label})> hearts, {
    required Map<String, ({bool on, String label})> before,
  }) {
    state = {
      for (final MapEntry(key: slug, value: heart) in state.entries)
        slug: heart == before[slug] ? hearts[slug] ?? heart : heart,
    };
  }

  /// Keeps coach [slug] ([on]) or takes them out, and shows what the server
  /// answers. Sent twice, the server answers the same. Throws its refusal;
  /// the heart stays as it was.
  Future<void> set(String slug, {required bool on}) async {
    final api = ref.read(apiClientProvider);
    final path = '/api/v1/student/coaches/$slug/favourite';
    final json = on ? await api.put(path) : await api.delete(path);
    if (!ref.mounted) return;
    state = {
      ...state,
      slug: (
        on: jsonBool(json, 'favourite'),
        label: jsonString(json, 'heart_label'),
      ),
    };
  }
}

/// The reports sent to HiCoach in this sign-in, by the address they were
/// posted to, each with the line that stands in place of its button: the
/// booking screen and all reviews then agree without being read again.
final sentReportsProvider = NotifierProvider<SentReports, Map<String, String>>(
  SentReports.new,
);

class SentReports extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    // A new sign-in starts from nothing.
    ref.watch(sessionControllerProvider);
    return const {};
  }

  /// Sends [reason] to [path] and answers the server's line for it. Sent
  /// twice, the server keeps the first. Throws its refusal.
  Future<String> send(String path, String reason) async {
    final json = await ref
        .read(apiClientProvider)
        .post(path, body: {'reason': reason});
    final reported = jsonString(json, 'reported_line');
    if (ref.mounted) state = {...state, path: reported};
    return jsonString(json, 'line');
  }
}

final pastLessonsProvider =
    AsyncNotifierProvider.autoDispose<PastLessonsController, PastLessons>(
      PastLessonsController.new,
      retry: (_, _) => null,
    );

class PastLessonsController extends AsyncNotifier<PastLessons> {
  /// Read again, the list keeps as many lessons as were shown, so someone
  /// further down stays where they were.
  @override
  Future<PastLessons> build() async {
    final shown = state.value?.count ?? 0;
    var list = await _page(1);
    while (list.count < shown) {
      final next = list.nextPage;
      if (next == null) break;
      list = list.followedBy(await _page(next));
    }
    return list;
  }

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

/// "Payments" in a year; null is the newest with something in it.
final studentPaymentsProvider = FutureProvider.autoDispose
    .family<StudentPayments, int?>(
      retry: (_, _) => null,
      (ref, year) async => StudentPayments.fromJson(
        await ref
            .watch(apiClientProvider)
            .get('/api/v1/student/payments', query: {'year': ?year}),
      ),
    );

/// The Account tab. A new WhatsApp number reads it again, so its row shows
/// the number as the server now writes it. Signing out doesn't: the sign-in
/// is gone, and the request would only be refused.
final studentAccountProvider = FutureProvider.autoDispose<StudentAccount>(
  retry: (_, _) => null,
  (ref) async {
    ref.listen(
      sessionControllerProvider.select(
        (s) => s is SignedIn
            ? (name: s.user.name, number: s.user.whatsappNumber)
            : null,
      ),
      (_, details) {
        if (details != null) ref.invalidateSelf();
      },
    );
    return StudentAccount.fromJson(
      await ref.watch(apiClientProvider).get('/api/v1/student/account'),
    );
  },
);

const _children = '/api/v1/student/children';

final childrenProvider =
    AsyncNotifierProvider.autoDispose<ChildrenController, ChildrenScreen>(
      ChildrenController.new,
      retry: (_, _) => null,
    );

/// "Your children". Each change answers with the API's notice and the whole
/// screen, shown as it comes; the Account tab's line is read again. Each
/// throws the API's refusal, and the screen stays as it was.
class ChildrenController extends AsyncNotifier<ChildrenScreen>
    with ShowsAnswer<ChildrenScreen> {
  @override
  Future<ChildrenScreen> build() async => ChildrenScreen.fromJson(
    await ref.watch(apiClientProvider).get(_children),
  );

  Future<String> add(String name, int? birthYear) => _change(
    (api) => api.post(_children, body: {'name': name, 'birth_year': birthYear}),
  );

  /// Sends only what was changed on [child]'s card: the rest may be newer on
  /// the server, changed on another phone or by the other parent.
  Future<String> change(ChildEntry child, String name, int? birthYear) =>
      _change(
        (api) => api.patch(
          '$_children/${child.id}',
          body: {
            // What the card showed: changed since by the other parent, it is
            // refused, with what it is now.
            if (name != child.name) ...{'name': name, 'shown_name': child.name},
            if (birthYear != child.birthYear) ...{
              'birth_year': birthYear,
              'shown_birth_year': '${child.birthYear ?? ''}',
            },
          },
        ),
      );

  Future<String> remove(String id) =>
      _change((api) => api.delete('$_children/$id'));

  Future<String> removeParent(String id, String parentId) =>
      _change((api) => api.delete('$_children/$id/parents/$parentId'));

  /// "Add another parent": the link, or the one still open. It has no
  /// notice; the child shows the link.
  Future<void> addParent(String id) =>
      _change((api) => api.post('$_children/$id/parent_link'));

  /// Reads the screen and the Account tab's line again after a refusal about
  /// a child: the other parent may have changed something meanwhile. True
  /// when the child is known to be off the list.
  Future<bool> goneAfterReading(String id) async {
    ref
      ..invalidateSelf()
      ..invalidate(studentAccountProvider);
    try {
      return !(await future).children.any((child) => child.id == id);
    } on Object {
      return false;
    }
  }

  Future<String> _change(
    Future<Map<String, dynamic>> Function(ApiClient api) send,
  ) async {
    final json = await send(ref.read(apiClientProvider));
    final screen = ChildrenScreen.fromJson(jsonMap(json, 'screen'));
    // A parent link's answer has none.
    final notice = json.containsKey('notice') ? jsonString(json, 'notice') : '';
    if (!ref.mounted) return notice;
    showAnswer(screen);
    ref.invalidate(studentAccountProvider);
    return notice;
  }
}

final studentPackagesProvider =
    AsyncNotifierProvider.autoDispose<
      StudentPackagesController,
      StudentPackages
    >(StudentPackagesController.new, retry: (_, _) => null);

/// "Your packages". Switching a package's auto-renew answers with the API's
/// notice and the whole screen, shown as it comes; Home is read again, as its
/// coach card links here only while there is a switch. Throws the API's
/// refusal, and the screen stays as it was.
class StudentPackagesController extends AsyncNotifier<StudentPackages>
    with ReadsQuietly, ShowsAnswer<StudentPackages> {
  @override
  Future<StudentPackages> build() {
    ref.watch(apiClientProvider);
    return _read();
  }

  Future<StudentPackages> _read() async => StudentPackages.fromJson(
    await ref.read(apiClientProvider).get('/api/v1/student/packages'),
  );

  /// Posts the package's `api_path`, with the price its button named when it
  /// buys the next package ([PackageEntry.shownCents]). `renewed`: it had
  /// renewed since the screen was read, and the notice says what that took.
  Future<({String notice, bool renewed})> send(
    String apiPath, {
    int? shownCents,
    String? shown,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .post(apiPath, body: {'shown_cents': ?shownCents, 'shown': ?shown});
    final answer = (
      notice: jsonString(json, 'notice'),
      renewed: json.containsKey('renewed') && jsonBool(json, 'renewed'),
    );
    final screen = StudentPackages.fromJson(jsonMap(json, 'screen'));
    if (!ref.mounted) return answer;
    showAnswer(screen);
    ref.invalidate(studentHomeProvider);
    return answer;
  }

  /// The packages as they stand now ([readQuietly]).
  Future<({StudentPackages before, StudentPackages now})?> follow() =>
      readQuietly(_read);

  /// The packages as they stand after an answer that was lost. Null while the
  /// server still can't be reached.
  Future<StudentPackages?> readAgain() async {
    try {
      final screen = await _read();
      if (!ref.mounted) return screen;
      showAnswer(screen);
      ref.invalidate(studentHomeProvider);
      return screen;
    } on Object {
      return null;
    }
  }
}

/// The address the Account tab's Google Calendar row names (`api_path`).
const calendarPath = '/api/v1/student/calendar';

/// "Google Calendar", read with the result the screen was opened with
/// (`?calendar=connected`), which the server puts in words.
final studentCalendarProvider = AsyncNotifierProvider.autoDispose
    .family<StudentCalendarController, StudentCalendar, String?>(
      StudentCalendarController.new,
      retry: (_, _) => null,
    );

class StudentCalendarController extends AsyncNotifier<StudentCalendar>
    with ShowsAnswer<StudentCalendar> {
  StudentCalendarController(this.result);

  final String? result;

  @override
  Future<StudentCalendar> build() async => StudentCalendar.fromJson(
    await ref
        .watch(apiClientProvider)
        .get(calendarPath, query: {'calendar': ?result}),
  );

  /// Google's page where the person allows HiCoach. The phone app says so,
  /// and Google's return then opens it again at this screen; the browser
  /// build comes back in the same tab. `finishes`: this app takes the last
  /// step itself (FinishGoogleScreen). Throws ApiError (`503 calendar_off`)
  /// while connecting is switched off.
  Future<Uri> connectUrl() async {
    final json = await ref
        .read(apiClientProvider)
        .post(
          '$calendarPath/connect',
          body: {
            if (!ref.read(isWebProvider)) 'from': 'phone',
            'finishes': true,
          },
          asks: true,
        );
    return Uri.parse(jsonString(json, 'url'));
  }

  /// Disconnects and gives the API's notice, and whether lessons may still be
  /// in the calendar; the screen shows as answered
  /// and the Account line is read again. Sent twice, the API answers the
  /// same.
  Future<({String notice, bool left})> disconnect() async {
    final json = await ref.read(apiClientProvider).delete(calendarPath);
    final screen = StudentCalendar.fromJson(jsonMap(json, 'screen'));
    final said = (
      notice: jsonString(json, 'notice'),
      left: json['lessons_left'] == true,
    );
    if (!ref.mounted) return said;
    showAnswer(screen);
    ref.invalidate(studentAccountProvider);
    return said;
  }

  /// Turns Apple Calendar on, on this iPhone ([PhoneCalendarSync.turnOn]),
  /// [replace] taking it over from Google Calendar or another iPhone.
  Future<String?> useApple({required bool replace}) => _thenReload(
    () => ref.read(phoneCalendarSyncProvider).turnOn(replace: replace),
  );

  /// Turns Apple Calendar off and takes the HiCoach calendar off this iPhone.
  Future<void> turnOffApple() =>
      _thenReload(() => ref.read(phoneCalendarSyncProvider).turnOff());

  /// Runs [step], then reads the screen again whatever happened, so it shows
  /// what the server now says, and the Account line with it. A failed read
  /// shows as the screen's failed state and is thrown on.
  Future<T> _thenReload<T>(Future<T> Function() step) async {
    try {
      return await step();
    } finally {
      try {
        final json = await ref
            .read(apiClientProvider)
            .get(calendarPath, query: {'calendar': ?result});
        if (ref.mounted) showAnswer(StudentCalendar.fromJson(json));
      } catch (e, stack) {
        if (ref.mounted) state = AsyncError(e, stack);
        rethrow;
      } finally {
        if (ref.mounted) ref.invalidate(studentAccountProvider);
      }
    }
  }
}

/// The address the Account tab's Holidays row names (`api_path`).
const holidaysPath = '/api/v1/student/holidays';

final myHolidaysProvider =
    AsyncNotifierProvider.autoDispose<MyHolidaysController, MyHolidays>(
      MyHolidaysController.new,
      retry: (_, _) => null,
    );

/// "Holidays". The previews change nothing. Each change answers with the
/// API's notice and the whole screen, shown as it comes; the Account line,
/// Home and Lessons are read again, since lessons may be cancelled or back
/// on. Each throws the API's refusal, and the screen stays as it was.
class MyHolidaysController extends AsyncNotifier<MyHolidays>
    with ShowsAnswer<MyHolidays> {
  @override
  Future<MyHolidays> build() async =>
      MyHolidays.fromJson(await ref.watch(apiClientProvider).get(holidaysPath));

  /// What a holiday from [from] to [to] would do. A day not picked yet is
  /// sent empty, and the server says what to pick. [learnerIds] only when
  /// the form asks who is away.
  Future<MyHolidayReview> preview(
    DateTime? from,
    DateTime? to,
    List<String>? learnerIds,
  ) => _review('$holidaysPath/preview', {
    ..._dates(from, to),
    'learner_ids[]': ?learnerIds,
  });

  /// What new dates for holiday [id] would do.
  Future<MyHolidayReview> changePreview(
    String id,
    DateTime? from,
    DateTime? to,
  ) => _review('$holidaysPath/$id/change_preview', _dates(from, to));

  /// What removing holiday [id] would do: the change preview with no dates.
  Future<MyHolidayReview> removePreview(String id) =>
      _review('$holidaysPath/$id/change_preview', const {});

  static Map<String, Object> _dates(DateTime? from, DateTime? to) => {
    'starts_on': from == null ? '' : isoDate(from),
    'ends_on': to == null ? '' : isoDate(to),
  };

  /// Sets the holiday [review] was for, with what it says to send.
  Future<String> set(MyHolidayReview review) => _change(
    (api) => api.post(
      holidaysPath,
      body: {
        'starts_on': review.startsOn,
        'ends_on': review.endsOn,
        'learner_ids': review.learnerIds,
        'shown': ?review.shown,
      },
    ),
  );

  Future<String> change(String id, MyHolidayReview review) => _change(
    (api) => api.patch(
      '$holidaysPath/$id',
      body: {
        'starts_on': review.startsOn,
        'ends_on': review.endsOn,
        ...review.seen,
        'shown': ?review.shown,
      },
    ),
  );

  Future<String> remove(String id, MyHolidayReview review) => _change(
    (api) => api.delete(
      '$holidaysPath/$id',
      body: {...review.seen, 'shown': ?review.shown},
    ),
  );

  Future<MyHolidayReview> _review(
    String path,
    Map<String, Object> query,
  ) async => MyHolidayReview.fromJson(
    await ref.read(apiClientProvider).get(path, query: query),
  );

  Future<String> _change(
    Future<Map<String, dynamic>> Function(ApiClient api) send,
  ) async {
    final Map<String, dynamic> json;
    try {
      json = await send(ref.read(apiClientProvider));
    } on ApiError catch (e) {
      // The refusal says the dates there are now: so does the list.
      if (e.code == 'holiday_changed' && ref.mounted) ref.invalidateSelf();
      rethrow;
    }
    final screen = MyHolidays.fromJson(jsonMap(json, 'screen'));
    final notice = jsonString(json, 'notice');
    if (!ref.mounted) return notice;
    showAnswer(screen);
    ref
      ..invalidate(studentAccountProvider)
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider)
      ..invalidate(pastLessonsProvider);
    return notice;
  }
}

/// The address the Account tab's "Your card" row names (`api_path`).
const cardPath = '/api/v1/student/card';

/// "Your card" (piece A5): the saved card and what is owed.
final cardScreenProvider =
    AsyncNotifierProvider.autoDispose<CardScreenController, CardScreen>(
      CardScreenController.new,
      retry: (_, _) => null,
    );

class CardScreenController extends AsyncNotifier<CardScreen>
    with ReadsQuietly, ShowsAnswer<CardScreen> {
  @override
  Future<CardScreen> build() {
    _api = ref.watch(apiClientProvider);
    return _read();
  }

  Future<CardScreen> _read() async =>
      CardScreen.fromJson(await _api.get(cardPath));

  /// The card and what is owed as they stand now ([readQuietly]).
  Future<({CardScreen before, CardScreen now})?> follow() => readQuietly(_read);

  /// Kept, so [save] still reaches the server when the screen was left while
  /// Airwallex's was open.
  late ApiClient _api;

  /// What Airwallex's card screen needs to save a card. Nothing is saved
  /// until [save]. Null when the server found a card added before whose
  /// answer was lost: it is saved now, and the screen shows it.
  Future<CardSession?> setup() async {
    final json = await ref
        .read(apiClientProvider)
        .post('$cardPath/setup', asks: true);
    if (jsonOptMap(json, 'session') case final session?) {
      return CardSession.fromJson(session);
    }
    _show(CardScreen.fromJson(jsonMap(json, 'screen')));
    return null;
  }

  /// Airwallex's screen finished: the server checks the card with Airwallex
  /// and keeps it, paying what is owed with it. Sent twice, it answers the
  /// same. Throws the API's refusal; the screen stays as it was.
  /// [shownCents] is the screen's own: owing anything else, nothing is paid.
  /// Answers what was paid with the card ("S$80 paid. Thank you."), or why
  /// what is owed wasn't; both null when nothing was, and from a server that
  /// doesn't say.
  Future<({String? paid, String? notPaid})> save(
    String intentId, {
    int? shownCents,
  }) async {
    final json = await _api.post(
      cardPath,
      body: {'intent_id': intentId, 'shown_cents': ?shownCents},
    );
    _show(CardScreen.fromJson(json));
    String? said(String key) =>
        json.containsKey(key) ? jsonOptString(json, key) : null;
    return (paid: said('notice'), notPaid: said('not_paid'));
  }

  /// "Pay S$80 now": everything owed is tried on the saved card, while it is
  /// still the [shownCents] of the screen.
  Future<PayAnswer> pay({int? shownCents}) async {
    final json = await ref
        .read(apiClientProvider)
        .post('$cardPath/pay', body: {'shown_cents': ?shownCents});
    final screen = CardScreen.fromJson(jsonMap(json, 'screen'));
    _show(screen);
    return (
      notice: jsonOptString(json, 'notice'),
      approve: switch (jsonOptMap(json, 'approve')) {
        final a? => ApproveLink.fromJson(a),
        null => null,
      },
      screen: screen,
    );
  }

  /// The screen as the server answered it; the Account row's line and
  /// what Home and Lessons say about an unpaid lesson are read again.
  void _show(CardScreen screen) {
    if (!ref.mounted) return;
    showAnswer(screen);
    ref
      ..invalidate(studentAccountProvider)
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider);
  }
}

/// "Approve your payment", by its address in the API
/// (`/api/v1/student/payments/lessons/<id>`).
final paymentScreenProvider = AsyncNotifierProvider.autoDispose
    .family<PaymentScreenController, PaymentScreen, String>(
      PaymentScreenController.new,
      retry: (_, _) => null,
    );

class PaymentScreenController extends AsyncNotifier<PaymentScreen>
    with ReadsQuietly {
  PaymentScreenController(this.path);

  final String path;

  @override
  Future<PaymentScreen> build() {
    _api = ref.watch(apiClientProvider);
    return _read();
  }

  Future<PaymentScreen> _read() async =>
      PaymentScreen.fromJson(await _api.get(path));

  /// The payment as it stands now ([readQuietly]).
  Future<({PaymentScreen before, PaymentScreen now})?> follow() =>
      readQuietly(_read);

  /// Kept, so [finish] still reaches the server when the screen was left while
  /// Airwallex's was open.
  late ApiClient _api;

  /// What Airwallex's card screen needs for the payment. Sent again, the
  /// server lets the first go: the newest is used. Refused when the amount is
  /// no longer the [shownCents] of the screen.
  Future<CardSession> setup({int? shownCents}) async => CardSession.fromJson(
    jsonMap(
      await ref
          .read(apiClientProvider)
          .post('$path/setup', body: {'shown_cents': ?shownCents}, asks: true),
      'session',
    ),
  );

  /// Airwallex's screen finished: the server asks Airwallex whether the
  /// amount is held (`{done: true}`). Sent twice, it answers the same. What
  /// showed the payment is read again, an open lesson's page among them.
  /// Returns what it says was held or paid (`notice`), and the approval screen
  /// of the next lesson or place that waits for the bank (`next`), null when
  /// this was the last. Throws the API's refusal.
  Future<({String? notice, String? next})> finish(String intentId) async {
    final json = await _api.post(path, body: {'intent_id': intentId});
    // `next` is sent only when there is one.
    final next = switch (json.containsKey('next')
        ? jsonOptMap(json, 'next')
        : null) {
      final n? => paymentRouteFor(jsonString(n, 'api_path')),
      null => null,
    };
    final answer = (
      notice: json.containsKey('notice') ? jsonOptString(json, 'notice') : null,
      next: next,
    );
    if (!ref.mounted) return answer;
    ref
      ..invalidate(studentLessonProvider)
      ..invalidate(cardScreenProvider)
      ..invalidate(studentAccountProvider)
      ..invalidate(studentHomeProvider)
      ..invalidate(comingUpProvider);
    return answer;
  }
}

/// The packages coach [slug] has on offer, from their booking screen's "Buy a
/// package".
final coachPackagesProvider = FutureProvider.autoDispose
    .family<CoachPackages, String>(
      retry: (_, _) => null,
      (ref, slug) async => CoachPackages.fromJson(
        await ref
            .watch(apiClientProvider)
            .get('/api/v1/student/coaches/$slug/packages'),
      ),
    );

/// A package the coach sent, by its link's code.
final packageLinkProvider = AsyncNotifierProvider.autoDispose
    .family<PackageLinkController, PackageLinkPage, String>(
      PackageLinkController.new,
      retry: (_, _) => null,
    );

class PackageLinkController extends AsyncNotifier<PackageLinkPage>
    with ReadsQuietly, ShowsAnswer<PackageLinkPage> {
  PackageLinkController(this.code);

  final String code;

  /// The promo code the price was last asked for with. It goes with every
  /// read after that and with Pay, so the price shown is the price paid.
  String _promo = '';

  Future<PackageLinkPage> _read() async => PackageLinkPage.fromJson(
    await ref
        .read(apiClientProvider)
        .get(
          '/api/v1/student/package_links/$code',
          query: {if (_promo.isNotEmpty) 'promo_code': _promo},
        ),
  );

  @override
  Future<PackageLinkPage> build() async {
    _api = ref.watch(apiClientProvider);
    final page = await _read();
    _latest ??= page.buy?.had.latest;
    return page;
  }

  /// Their newest purchase of the package as the page was opened. Reading it
  /// again leaves this, as nothing on the page may tell them of one made
  /// since: then Pay asks first.
  String? _latest;

  /// Kept, so [finishApproval] still reaches the server when the page was left
  /// while Airwallex's screen was open.
  late ApiClient _api;

  /// The link as it stands now, with the code typed so far ([readQuietly]).
  Future<({PackageLinkPage before, PackageLinkPage now})?> follow() =>
      readQuietly(_read);

  /// Reads the link again with [promo] typed: the API says what the code
  /// takes off or why it can't be used. An answer about a code that has
  /// since been typed over is dropped. Throws when the read fails; the link
  /// stays as it was.
  Future<void> price(String promo) async {
    _promo = promo;
    final page = await _read();
    if (ref.mounted && promo == _promo) showAnswer(page);
  }

  /// What Pay sends, and the bank's approval after it.
  Map<String, Object> _choice(
    bool autoRenew,
    PackageShown shown,
    PackageHad had,
  ) => {
    'auto_renew': autoRenew,
    if (_promo.isNotEmpty) 'promo_code': _promo,
    'shown_cents': ?shown.cents,
    'shown': ?shown.credit,
    'shown_card': ?shown.card,
    'have_minutes': ?had.minutes,
    'latest_purchase': ?(had.minutes == null ? _latest : had.latest),
  };

  /// Buys it at the link's [apiPath], renewing automatically as [autoRenew]
  /// says, and gives the API's notice; the link then reads as bought.
  /// [shown] is the price the pressed button was drawn with, how long the
  /// page said the credit lasts and the card it named: the API charges
  /// nothing when one has changed since. [had] is the page's, or that of [PackageAnother] with a yes.
  /// Sent twice, the API answers as the first time. Home and
  /// "Your packages" are read again. Throws the API's refusal; the link
  /// stays as it was.
  Future<String> buy(
    String apiPath, {
    required bool autoRenew,
    required PackageShown shown,
    required PackageHad had,
  }) async {
    try {
      return _bought(
        await ref
            .read(apiClientProvider)
            .post(apiPath, body: _choice(autoRenew, shown, had)),
      );
    } on ApiError catch (e) {
      // The question tells them of it.
      if (e.details['another'] case {'latest_purchase': final String latest}) {
        _latest = latest;
      }
      rethrow;
    }
  }

  /// What Airwallex's card screen needs for the bank's approval, with the same
  /// choices as [buy]; or the notice, when there was nothing left to approve
  /// and the package is bought. Sent again, the server lets the first go: the
  /// newest is used.
  Future<({CardSession? session, String? notice})> startApproval(
    PackageApproval step, {
    required bool autoRenew,
    required PackageShown shown,
    required PackageHad had,
  }) async {
    final json = await ref
        .read(apiClientProvider)
        .post(step.setupPath, body: _choice(autoRenew, shown, had));
    return json.containsKey('session')
        ? (
            session: CardSession.fromJson(jsonMap(json, 'session')),
            notice: null,
          )
        : (session: null, notice: _bought(json));
  }

  /// Airwallex's screen finished: the server asks Airwallex what happened,
  /// takes the money and gives the credit. The notice, as [buy].
  Future<String> finishApproval(PackageApproval step, String intentId) async =>
      _bought(await _api.post(step.payPath, body: {'intent_id': intentId}));

  /// How the link stands after an answer that was lost: bought, it was a yes.
  /// Null while the server still can't be reached.
  Future<PackageLinkPage?> readAgain() async {
    try {
      final page = await _read();
      if (!ref.mounted) return page;
      showAnswer(page);
      if (page.bookButton != null) {
        ref
          ..invalidate(studentHomeProvider)
          ..invalidate(studentPackagesProvider);
      }
      return page;
    } on Object {
      return null;
    }
  }

  /// The package bought, as the API answers it.
  String _bought(Map<String, dynamic> json) {
    final notice = jsonString(json, 'notice');
    final page = PackageLinkPage.fromJson(jsonMap(json, 'package_link'));
    if (!ref.mounted) return notice;
    showAnswer(page);
    ref
      ..invalidate(studentHomeProvider)
      ..invalidate(studentPackagesProvider);
    return notice;
  }
}
