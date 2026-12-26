import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/api/shows_answer.dart';
import '../../core/auth/session_controller.dart';
import '../../core/widgets/typed_text.dart';
import '../home/home_controller.dart';
import 'setup_models.dart';

/// The set-up path's steps (`GET /api/v1/coach/setup`). Read again with
/// `ref.invalidate` after any step saves.
final setupProvider = FutureProvider.autoDispose<SetupProgress>((ref) async {
  final json = await ref.watch(apiClientProvider).get('/api/v1/coach/setup');
  return SetupProgress.fromJson(json);
});

/// The steps the coach pressed Skip on since the app opened: the path and Home
/// offer the ones after them. Another login starts with none.
final skippedStepsProvider = NotifierProvider<SkippedSteps, Set<String>>(
  SkippedSteps.new,
);

class SkippedSteps extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(
      sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
    );
    return const {};
  }

  void add(String key) => state = {...state, key};
}

/// After a step saves: the path and Home read their progress again.
void setupChanged(Ref ref) {
  ref
    ..invalidate(setupProvider)
    ..invalidate(homeControllerProvider);
}

/// The sports the coach teaches, and HiCoach's others to add.
final sportsProvider =
    AsyncNotifierProvider.autoDispose<SportsController, CoachSports>(
      SportsController.new,
    );

class SportsController extends AsyncNotifier<CoachSports> {
  @override
  Future<CoachSports> build() async {
    final json = await ref.watch(apiClientProvider).get('/api/v1/coach/sports');
    return CoachSports.fromJson(json);
  }

  /// Adds one of HiCoach's sports ([sportId]) or one typed in ([name]).
  /// Throws ApiError with the API's message when it is refused.
  Future<void> add({String? sportId, String? name}) => _apply(
    ref
        .read(apiClientProvider)
        .post(
          '/api/v1/coach/sports',
          body: sportId != null ? {'sport_id': sportId} : {'name': name},
        ),
  );

  /// Stops teaching it (`409 sport_in_use` while lessons are still to come).
  /// One removed by a press whose answer was lost is gone: the list is read.
  Future<void> remove(String id) {
    final api = ref.read(apiClientProvider);
    return _apply(
      api
          .delete('/api/v1/coach/sports/$id')
          .onError<ApiError>(
            (_, _) => api.get('/api/v1/coach/sports'),
            test: (e) => e.code == 'not_found',
          ),
    );
  }

  /// Sets a sport's first rate, for new bookings only (the Rate step; once a
  /// sport has a rate, changing it is the price sheet's job).
  Future<void> setFirstRate(String id, int cents) => _apply(
    ref
        .read(apiClientProvider)
        .patch(
          '/api/v1/coach/sports/$id',
          body: {'hourly_rate_cents': cents, 'applies_to': 'new_bookings'},
        ),
  );

  /// Saves a sport's usual group class rates, in cents by class size from 2
  /// students up with none missed; empty for none. With [changed], only those
  /// sizes are changed: the others may be newer on the server.
  Future<void> setClassRates(
    String id,
    Map<int, int> rates, {
    Iterable<int>? changed,
  }) => _apply(
    ref
        .read(apiClientProvider)
        .put(
          '/api/v1/coach/sports/$id/class_rates',
          body: {
            'rates': [
              for (final e in rates.entries)
                {'students': e.key, 'hourly_rate_cents': e.value},
            ],
            'changed': ?changed?.toList(),
          },
        ),
  );

  Future<void> _apply(Future<Map<String, dynamic>> call) async {
    final json = await call;
    final sports = CoachSports.fromJson(json);
    if (!ref.mounted) return;
    state = AsyncData(sports);
    setupChanged(ref);
  }
}

/// The coach's weekly hours.
final weeklyHoursProvider =
    AsyncNotifierProvider.autoDispose<WeeklyHoursController, WeeklyHours>(
      WeeklyHoursController.new,
    );

class WeeklyHoursController extends AsyncNotifier<WeeklyHours>
    with ShowsAnswer<WeeklyHours> {
  /// Whether the screen shows hours that are neither saved nor on their way:
  /// the screen keeps this up to date, and leaving it asks first
  /// (mayLeaveHours).
  bool get unsaved => _unsaved;
  bool _unsaved = false;
  set unsaved(bool now) {
    _unsaved = now;
    TypedText.askBeforeRefresh(this, unsaved: now);
  }

  @override
  Future<WeeklyHours> build() async {
    ref.onDispose(() => TypedText.askBeforeRefresh(this, unsaved: false));
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/weekly_hours');
    return WeeklyHours.fromJson(json);
  }

  /// Saves the [changed] weekdays of [week]; the others stay as the server
  /// has them, which may be newer (changed on another phone). Throws ApiError
  /// (`422 invalid_hours`, with the API's message) when it is refused; the
  /// saved week stays as it was.
  Future<void> save(WeeklyHours week, {required Iterable<int> changed}) async {
    final json = await ref
        .read(apiClientProvider)
        .put(
          '/api/v1/coach/weekly_hours',
          body: {...week.toBody(), 'changed': changed.toList()},
        );
    final saved = WeeklyHours.fromJson(json);
    if (!ref.mounted) return;
    showAnswer(saved);
    setupChanged(ref);
  }

  /// The usual hours again on a date that has its own.
  Future<void> useUsual(OtherHours other) async {
    final json = await ref
        .read(apiClientProvider)
        .delete('/api/v1/coach/weekly_hours/other_dates/${other.date}');
    if (!ref.mounted) return;
    showAnswer(WeeklyHours.fromJson(json));
  }
}

/// The coach shared their booking page from Invite: the Invite step is done.
/// Best effort: a failure only leaves the step to be done another way.
Future<void> markInviteDone(WidgetRef ref) async {
  try {
    await ref.read(apiClientProvider).post('/api/v1/coach/setup/invite_done');
    ref
      ..invalidate(setupProvider)
      ..invalidate(homeControllerProvider);
  } on Object {
    // Nothing to tell the coach: sharing worked.
  }
}
