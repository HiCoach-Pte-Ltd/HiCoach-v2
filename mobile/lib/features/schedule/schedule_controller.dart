import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/format/sg_format.dart';
import '../../core/models/json_fields.dart';
import '../../core/offline/last_loaded.dart';
import '../home/home_controller.dart';
import '../lesson/lesson_controller.dart';
import '../lesson/student_report.dart';
import '../links/group_class_controller.dart';
import '../links/late_cancel.dart';
import '../rain/rain_notice.dart';
import 'schedule_models.dart';

/// The coach's four weeks (the API's default range). Dropped when the screen
/// is left; reload with `ref.invalidate`.
///
/// With no signal it shows the copy kept from the last load, read-only
/// (docs/requirements.md, "No signal"), and tries again every 2 minutes.
final scheduleProvider = FutureProvider.autoDispose<ScheduleData>((ref) async {
  final api = ref.watch(apiClientProvider);
  final json = await loadOrLastKept(
    ref,
    store: ref.read(lastScheduleStoreProvider),
    since: scheduleOfflineSinceProvider,
    load: () => api.get('/api/v1/coach/schedule'),
    now: ref.read(clockProvider)(),
  );
  final data = ScheduleData.fromJson(json);
  if (ref.mounted && ref.read(scheduleOfflineSinceProvider) != null) {
    final again = Timer(const Duration(minutes: 2), ref.invalidateSelf);
    ref.onDispose(again.cancel);
    return data;
  }
  if (ref.mounted) {
    ref.read(requestsWaitingProvider.notifier).set(data.requestsWaiting);
  }
  return data;
});

/// Everything waiting for the coach's answer, oldest first.
final requestsProvider =
    AsyncNotifierProvider.autoDispose<ScheduleController, List<CoachRequest>>(
      ScheduleController.new,
    );

/// The mark that comes with the requests and changes with each new notice for
/// the login (docs/api/README.md, `news_mark`): how the app in a browser, which
/// has no push, knows that something happened. RequestsAlarm looks at it once a
/// minute. Null when the server sends none.
final coachNewsProvider =
    NotifierProvider<CoachNews, ({String? screens, String? latest})>(
      CoachNews.new,
    );

/// `screens` is the mark the open screens were last read with, `latest` the
/// newest one. They are kept apart because Requests is also read on its own,
/// by pulling it down or with another count, and the rest is then still old.
/// `readLessonsAgain` starts this afresh, as it reads them all: the next mark
/// is then the screens' own, so a push isn't followed by a second read.
class CoachNews extends Notifier<({String? screens, String? latest})> {
  @override
  ({String? screens, String? latest}) build() => (screens: null, latest: null);

  void came(String? mark) =>
      state = (screens: state.screens ?? mark, latest: mark);

  /// Whether there is news the open screens don't have yet.
  bool get waiting =>
      state.screens != null &&
      state.latest != null &&
      state.screens != state.latest;

  void screensRead() => state = (screens: state.latest, latest: state.latest);
}

/// Waits until the open screens have read [lessonId] again after an answer, so
/// "Lesson moved." isn't said over the old time. 5 seconds at most: a read that
/// is slow or fails must not keep what happened from the coach.
Future<void> lessonReadAgain(
  ProviderContainer container,
  String lessonId,
) async {
  final page = lessonDetailsProvider(lessonId);
  try {
    await Future.wait<Object?>([
      if (container.read(scheduleProvider.exists))
        container.read(scheduleProvider.future),
      if (container.read(homeControllerProvider.exists))
        container.read(homeControllerProvider.future),
      if (container.read(page.exists)) container.read(page.future),
    ]).timeout(const Duration(seconds: 5));
  } on Object {
    // The screen says itself that it couldn't be read.
  }
}

/// How an accept or decline ended: [message] is what to tell the coach. On a
/// failure ([ok] false) it is the API's own message, and the list was read
/// again.
class AnswerResult {
  const AnswerResult.done(this.message) : ok = true;
  const AnswerResult.failed(this.message) : ok = false;

  final bool ok;
  final String message;
}

class ScheduleController extends AsyncNotifier<List<CoachRequest>> {
  @override
  Future<List<CoachRequest>> build() async {
    // Home and Schedule bring their own count. When it isn't this list's, the
    // list is old: read it again, so Requests never shows "All caught up"
    // beside a badge that says 1.
    ref.listen(requestsWaitingProvider, (_, count) {
      final list = state.value;
      if (list == null || state.isLoading || count == list.length) return;
      ref.invalidateSelf();
    });
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/requests');
    final requests = CoachRequest.listFromJson(json);
    // Newer than the rest: a backend from before them sends none.
    final snoozed = json.containsKey('snoozed_until')
        ? jsonOptInstant(json, 'snoozed_until')
        : null;
    final mark = json.containsKey('news_mark')
        ? jsonOptString(json, 'news_mark')
        : null;
    final rain = RainNotice.listFromJson(json);
    if (ref.mounted) {
      ref.read(requestsSnoozeProvider.notifier).set(snoozed);
      ref.read(rainNoticesProvider.notifier).set(rain);
      ref.read(coachNewsProvider.notifier).came(mark);
      // The badges and Home's row count this list, so one taken back or
      // arriving between two reads of Home or Schedule changes them too.
      ref.read(requestsWaitingProvider.notifier).set(requests.length);
    }
    return requests;
  }

  /// Accepts or declines [request]. On success the list is replaced with the
  /// answer's, the Schedule tab badge takes the answer's count, and the
  /// schedule and Home are read again (an accepted lesson appears in them). When
  /// it is refused all three are read again: the student may have taken it back.
  /// [startsAt]: the time picked, for a reschedule request offering several.
  Future<AnswerResult> answer(
    CoachRequest request, {
    required bool accept,
    OfferedTime? startsAt,
  }) async {
    final folder = switch (request.kind) {
      CoachRequestKind.booking => 'bookings',
      CoachRequestKind.series => 'series',
      CoachRequestKind.reschedule => 'reschedule_requests',
      CoachRequestKind.report => null,
      // Answered in words, on its lesson (DisagreementSection).
      CoachRequestKind.disagreement => null,
      CoachRequestKind.lateClassCancel => null,
    };
    if (request.classCancel != null) {
      return _answerLateCancel(request, counts: accept);
    }
    if (folder == null) return _answerReport(request, agree: accept);
    final verb = accept ? 'accept' : 'decline';
    try {
      final json = await ref
          .read(apiClientProvider)
          .post(
            '/api/v1/coach/$folder/${request.id}/$verb',
            body: accept && startsAt != null
                ? {'starts_at': startsAt.startsAtWire}
                : null,
          );
      final result = RequestAnswer.fromJson(json);
      if (ref.mounted) {
        state = AsyncData(result.requests);
        ref.read(requestsWaitingProvider.notifier).set(result.requestsWaiting);
        ref
          ..invalidate(scheduleProvider)
          ..invalidate(homeControllerProvider)
          // Answered on its lesson's page, or over it in the alarm.
          ..invalidate(lessonDetailsProvider(request.lesson.id));
      }
      return AnswerResult.done(_said(request, accept, result));
    } on ApiError catch (e) {
      if (ref.mounted) {
        ref
          ..invalidateSelf()
          ..invalidate(scheduleProvider)
          ..invalidate(homeControllerProvider)
          ..invalidate(lessonDetailsProvider(request.lesson.id));
      }
      return AnswerResult.failed(e.message);
    } on FormatException {
      if (ref.mounted) ref.invalidateSelf();
      return const AnswerResult.failed(
        'The server sent something the app does not understand.',
      );
    }
  }

  /// Agrees to a student's report or says no. The answer is the lesson, not the
  /// list, so the report is taken off the list here.
  Future<AnswerResult> _answerReport(
    CoachRequest request, {
    required bool agree,
  }) async {
    final lessonId = request.lesson.id;
    try {
      final said = await answerStudentReport(
        ref.read(apiClientProvider),
        request.report!.kind,
        lessonId,
        agree: agree,
      );
      if (ref.mounted) {
        final left = [
          for (final r in state.value ?? const <CoachRequest>[])
            if (r.id != request.id) r,
        ];
        state = AsyncData(left);
        ref.read(requestsWaitingProvider.notifier).set(left.length);
        ref
          ..invalidate(scheduleProvider)
          ..invalidate(homeControllerProvider)
          // The alarm can be over the lesson itself.
          ..invalidate(lessonDetailsProvider(lessonId));
      }
      return AnswerResult.done(said);
    } on ApiError catch (e) {
      if (ref.mounted) ref.invalidateSelf();
      return AnswerResult.failed(e.message);
    } on FormatException {
      if (ref.mounted) ref.invalidateSelf();
      return const AnswerResult.failed(
        'The server sent something the app does not understand.',
      );
    }
  }

  /// Whether a student who cancelled a class late still counts. The answer is
  /// the class, not the list, so the request is taken off the list here; the
  /// list is then read again, because others in the same class may be asked
  /// about at new prices, or not at all.
  Future<AnswerResult> _answerLateCancel(
    CoachRequest request, {
    required bool counts,
  }) async {
    final classId = request.classCancel!.classId;
    try {
      await sendLateCancelChoice(
        ref.read(apiClientProvider),
        classId: classId,
        placeId: request.id,
        counts: counts,
      );
      if (ref.mounted) {
        final left = [
          for (final r in state.value ?? const <CoachRequest>[])
            if (r.id != request.id) r,
        ];
        state = AsyncData(left);
        ref.read(requestsWaitingProvider.notifier).set(left.length);
        ref
          ..invalidate(scheduleProvider)
          ..invalidate(homeControllerProvider)
          ..invalidate(groupClassProvider(classId))
          ..invalidateSelf();
      }
      return const AnswerResult.done('Saved.');
    } on ApiError catch (e) {
      if (ref.mounted) ref.invalidateSelf();
      return AnswerResult.failed(e.message);
    }
  }

  /// The sentence for the snackbar, put together from the answer's data only.
  String _said(CoachRequest request, bool accept, RequestAnswer a) {
    final series = request.series;
    if (!accept) {
      // The person told is the payer: for a child's lesson, the parent.
      final name = request.lesson.payerName ?? request.lesson.learnerName;
      return switch (request.kind) {
        CoachRequestKind.reschedule =>
          'Declined. $name is told the lesson stays as booked.',
        _ => "Declined. We'll inform $name and show your other open times.",
      };
    }
    final parts = <String>[
      switch (request.kind) {
        CoachRequestKind.booking =>
          request.classLines.isEmpty ? 'Lesson confirmed.' : 'Class confirmed.',
        CoachRequestKind.reschedule => 'Lesson moved.',
        CoachRequestKind.report ||
        CoachRequestKind.disagreement ||
        CoachRequestKind.lateClassCancel => 'Answered.',
        CoachRequestKind.series =>
          '${SgFormat.everyWeekday(series?.weekday ?? SgFormat.toSingapore(request.lesson.startsAt).weekday)} confirmed.',
      },
    ];
    if (a.skippedDates.isNotEmpty) {
      final days = joinNames([for (final d in a.skippedDates) SgFormat.day(d)]);
      final one = a.skippedDates.length == 1;
      parts.add(
        '$days ${one ? 'is' : 'are'} skipped: you already have '
        '${one ? 'a lesson' : 'lessons'} then.',
      );
    }
    final endsLine = a.endsLine;
    if (endsLine != null) parts.add(endsLine);
    if (a.declinedNames.isNotEmpty) {
      final one = a.declinedNames.length == 1;
      parts.add(
        '${joinNames(a.declinedNames)} ${one ? 'was' : 'were'} told the time is '
        'taken.',
      );
    }
    return parts.join(' ');
  }
}

/// "A", "A and B", "A, B and C".
String joinNames(List<String> names) => names.length == 1
    ? names.first
    : '${names.take(names.length - 1).join(', ')} and ${names.last}';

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
