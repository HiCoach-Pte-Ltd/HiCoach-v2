import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/session_controller.dart';
import '../../core/models/json_fields.dart';
import '../home/home_controller.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import '../schedule/schedule_controller.dart';
import '../schedule/week_view.dart' show sgDay;
import 'student_holiday_models.dart';

/// The holidays the coach set for students that haven't ended.
final studentHolidaysProvider =
    FutureProvider.autoDispose<List<StudentHoliday>>(retry: (_, _) => null, (
      ref,
    ) async {
      final json = await ref
          .read(apiClientProvider)
          .get('/api/v1/coach/student_holidays');
      return StudentHoliday.listFromJson(json);
    });

/// Setting a student's holiday, changing its dates, or removing it.
enum StudentHolidayMode { set, change, remove }

/// One student's holiday being set, changed or removed, over the Dates,
/// Review and Done screens.
class StudentHolidayDraft {
  const StudentHolidayDraft({
    required this.mode,
    required this.learnerId,
    required this.learnerName,
    this.holidayId,
    this.from,
    this.to,
    this.firstDayFixed = false,
    this.review,
    this.waive = false,
    this.notice,
  });

  final StudentHolidayMode mode;
  final String learnerId;
  final String learnerName;

  /// The holiday changed or removed; null when setting one.
  final String? holidayId;

  /// First and last day (midnight UTC of the Singapore date).
  final DateTime? from;
  final DateTime? to;

  /// A holiday that has started keeps its first day: only the last is picked.
  final bool firstDayFixed;
  final AsyncValue<StudentHolidayReview>? review;

  /// The "Waive the late charges" switch.
  final bool waive;

  /// What the API said once it was done.
  final String? notice;

  bool get datesPicked => from != null && to != null;

  /// What this is about: which holiday, whose, and the dates.
  Object get asks => (mode, learnerId, holidayId, from, to);

  StudentHolidayDraft copyWith({
    DateTime? from,
    DateTime? to,
    bool clearTo = false,
    AsyncValue<StudentHolidayReview>? review,
    bool clearReview = false,
    bool? waive,
    String? notice,
  }) => StudentHolidayDraft(
    mode: mode,
    learnerId: learnerId,
    learnerName: learnerName,
    holidayId: holidayId,
    from: from ?? this.from,
    to: clearTo ? null : to ?? this.to,
    firstDayFixed: firstDayFixed,
    review: clearReview ? null : review ?? this.review,
    waive: waive ?? this.waive,
    notice: notice ?? this.notice,
  );
}

/// Kept while the app runs and the same login is signed in; each [start], [startChange] and [startRemove]
/// begins afresh, so a lesson screen can start one and push the dates.
final studentHolidayProvider =
    NotifierProvider<StudentHolidayController, StudentHolidayDraft?>(
      StudentHolidayController.new,
    );

class StudentHolidayController extends Notifier<StudentHolidayDraft?> {
  final _sending = <Object, Future<String>>{};

  @override
  StudentHolidayDraft? build() {
    ref.watch(
      sessionControllerProvider.select((s) => s is SignedIn ? s.user.id : null),
    );
    _sending.clear();
    return null;
  }

  DateTime get _today => sgDay(ref.read(clockProvider)());

  void start({required String learnerId, required String learnerName}) {
    state = StudentHolidayDraft(
      mode: StudentHolidayMode.set,
      learnerId: learnerId,
      learnerName: learnerName,
    );
  }

  /// New dates for [holiday]; one that has started keeps its first day.
  void startChange(StudentHoliday holiday) {
    state = StudentHolidayDraft(
      mode: StudentHolidayMode.change,
      learnerId: holiday.learnerId,
      learnerName: holiday.learnerName,
      holidayId: holiday.id,
      from: holiday.firstDayStays ? holiday.startsOn : null,
      firstDayFixed: holiday.firstDayStays,
    );
  }

  void startRemove(StudentHoliday holiday) {
    state = StudentHolidayDraft(
      mode: StudentHolidayMode.remove,
      learnerId: holiday.learnerId,
      learnerName: holiday.learnerName,
      holidayId: holiday.id,
    );
  }

  /// Why [day] can't be picked, or null when it can.
  String? unavailable(DateTime day) {
    if (day.isBefore(_today)) return 'past';
    final draft = state;
    if (draft != null && draft.firstDayFixed && day.isBefore(draft.from!)) {
      return 'before the first day, which stays';
    }
    return null;
  }

  /// A tap on [day]: the first day, then the last; a third tap starts again.
  /// With the first day fixed every tap is the last day.
  bool pick(DateTime day) {
    final draft = state;
    if (draft == null || unavailable(day) != null) return false;
    final from = draft.from;
    if (draft.firstDayFixed) {
      state = draft.copyWith(to: day, clearReview: true);
    } else if (from == null || draft.to != null || day.isBefore(from)) {
      state = draft.copyWith(from: day, clearTo: true, clearReview: true);
    } else {
      state = draft.copyWith(to: day, clearReview: true);
    }
    return true;
  }

  void setWaive(bool on) {
    final draft = state;
    if (draft != null) state = draft.copyWith(waive: on);
  }

  /// Reads the review. A failure is kept in the draft and thrown.
  Future<StudentHolidayReview> loadReview() async {
    final draft = state;
    if (draft == null) throw StateError('Nothing to review.');
    state = draft.copyWith(review: const AsyncLoading());
    try {
      final api = ref.read(apiClientProvider);
      final dates = draft.datesPicked
          ? {'starts_on': isoDate(draft.from!), 'ends_on': isoDate(draft.to!)}
          : <String, String>{};
      final json = switch (draft.mode) {
        StudentHolidayMode.set => await api.get(
          '/api/v1/coach/student_holidays/preview',
          query: {'learner_id': draft.learnerId, ...dates},
        ),
        _ => await api.get(
          '/api/v1/coach/student_holidays/${draft.holidayId}/change_preview',
          query: draft.mode == StudentHolidayMode.change ? dates : null,
        ),
      };
      final review = _parse(json);
      // Dates picked since, or another holiday, are a newer review's to show.
      if (state?.asks == draft.asks) {
        state = state!.copyWith(review: AsyncData(review));
      }
      return review;
    } on ApiError catch (e, s) {
      if (state?.asks == draft.asks) {
        state = state!.copyWith(review: AsyncError(e, s));
      }
      rethrow;
    }
  }

  /// Sets, changes or removes it, and answers the API's notice. A second
  /// call while the first is on its way is the same call; another holiday's, or
  /// one that waives the late charges after all, is its own.
  Future<String> submit() {
    final draft = state;
    if (draft == null) throw StateError('Nothing to send.');
    final asks = (draft.asks, draft.waive);
    return _sending[asks] ??= _submit().whenComplete(() {
      _sending.remove(asks);
    });
  }

  Future<String> _submit() async {
    final draft = state;
    if (draft == null) throw StateError('Nothing to send.');
    final api = ref.read(apiClientProvider);
    final dates = draft.datesPicked
        ? {'starts_on': isoDate(draft.from!), 'ends_on': isoDate(draft.to!)}
        : <String, String>{};
    final path = '/api/v1/coach/student_holidays/${draft.holidayId}';
    final review = draft.review?.value;
    final seen = {...?review?.seen, 'shown': ?review?.shown};
    final json = switch (draft.mode) {
      StudentHolidayMode.set => await api.post(
        '/api/v1/coach/student_holidays',
        body: {
          'learner_id': draft.learnerId,
          ...dates,
          'waive': draft.waive,
          ...seen,
        },
      ),
      StudentHolidayMode.change => await api.patch(
        path,
        body: {...dates, 'waive': draft.waive, ...seen},
      ),
      StudentHolidayMode.remove => await _remove(api, path, seen),
    };
    final notice = json['notice'];
    if (notice is! String) throw unexpectedAnswer;
    if (ref.mounted) {
      if (state?.asks == draft.asks) state = state!.copyWith(notice: notice);
      // The cancelled lessons leave Schedule and Home; the list changes.
      ref
        ..invalidate(scheduleProvider)
        ..invalidate(homeControllerProvider)
        ..invalidate(studentHolidaysProvider);
    }
    return notice;
  }

  /// One removed by a press whose answer was lost is gone: that is the answer.
  Future<Map<String, dynamic>> _remove(
    ApiClient api,
    String path,
    Map<String, String> seen,
  ) async {
    try {
      return await api.delete(path, body: seen);
    } on ApiError catch (e) {
      if (e.code != 'not_found') rethrow;
      return {'notice': 'The holiday is removed.'};
    }
  }

  StudentHolidayReview _parse(Map<String, dynamic> json) =>
      readAnswer(() => StudentHolidayReview.fromJson(json));
}
