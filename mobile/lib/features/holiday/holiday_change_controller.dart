import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json_fields.dart';
import '../home/home_controller.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import '../schedule/schedule_controller.dart';
import '../schedule/schedule_models.dart';
import '../schedule/week_view.dart' show sgDay;
import 'coach_holidays.dart';
import 'holiday_change.dart';

/// One holiday being removed or given new dates, over the Dates, Review and
/// Done screens (spec, "Decisions from the plan review", 7 Dec 2026).
class HolidayChangeDraft {
  const HolidayChangeDraft({
    this.holiday,
    this.removing = false,
    this.from,
    this.to,
    this.preview,
    this.done,
  });

  /// The holiday as Schedule shows it.
  final ScheduleHoliday? holiday;

  /// True to remove it; false to change its dates to [from] - [to].
  final bool removing;

  /// The new first and last day (midnight UTC of the Singapore date); [to] is
  /// null until the last day is picked.
  final DateTime? from;
  final DateTime? to;

  /// What the API says the removal or change would do.
  final AsyncValue<HolidayChange>? preview;

  /// The answer once it is done.
  final HolidayChange? done;

  /// What this is about: which holiday, and what is done to it.
  Object get asks => (removing, holiday?.id, from, to);

  /// New dates picked that differ from the holiday's.
  bool get changed =>
      from != null &&
      to != null &&
      (from != holiday?.startsOn || to != holiday?.endsOn);

  HolidayChangeDraft copy({
    bool? removing,
    DateTime? from,
    DateTime? to,
    bool clearTo = false,
    AsyncValue<HolidayChange>? preview,
    bool clearPreview = false,
    HolidayChange? done,
  }) => HolidayChangeDraft(
    holiday: holiday,
    removing: removing ?? this.removing,
    from: from ?? this.from,
    to: clearTo ? null : (to ?? this.to),
    preview: clearPreview ? null : (preview ?? this.preview),
    done: done ?? this.done,
  );
}

final holidayChangeControllerProvider =
    NotifierProvider.autoDispose<HolidayChangeController, HolidayChangeDraft>(
      HolidayChangeController.new,
    );

class HolidayChangeController extends Notifier<HolidayChangeDraft> {
  final _sending = <Object, Future<HolidayChange>>{};

  @override
  HolidayChangeDraft build() {
    // Keeps the coach's holidays read, so their days can't be picked.
    ref.listen(coachHolidaysProvider, (_, _) {});
    return const HolidayChangeDraft();
  }

  DateTime get _today => sgDay(ref.read(clockProvider)());

  /// A holiday that has started keeps its first day (Recommended, 7 Dec 2026).
  bool get started {
    final h = state.holiday;
    return h != null && h.startsOn.isBefore(_today);
  }

  /// Removing [holiday]: reads what it would do.
  Future<HolidayChange> remove(ScheduleHoliday holiday) {
    state = HolidayChangeDraft(holiday: holiday, removing: true);
    return preview();
  }

  /// Changing [holiday]'s dates: starts from its own.
  void change(ScheduleHoliday holiday) {
    state = HolidayChangeDraft(
      holiday: holiday,
      from: holiday.startsOn,
      to: holiday.endsOn,
    );
  }

  /// Why [day] can't be picked, or null: a day before today, or a day of
  /// another of the coach's holidays. For a holiday that has started only a
  /// last day can be picked, so a day before its first is out too.
  String? unavailable(DateTime day) {
    if (day.isBefore(_today)) return 'past';
    final taken = holidayTaken(ref, day, exceptId: state.holiday?.id);
    return taken ? 'already a holiday' : null;
  }

  /// A tap on [day]: the first day, then the last, as when setting a holiday.
  /// A holiday that has started keeps its first day, so a tap picks the last.
  bool pick(DateTime day) {
    if (unavailable(day) != null) return false;
    final from = state.from;
    if (started && from != null) {
      state = state.copy(to: day, clearPreview: true);
      return true;
    }
    if (from == null || state.to != null || day.isBefore(from)) {
      state = state.copy(from: day, clearTo: true, clearPreview: true);
      return true;
    }
    state = state.copy(to: day, clearPreview: true);
    return true;
  }

  String _path() => '/api/v1/coach/holidays/${state.holiday!.id}';

  Map<String, String> _dates() => {
    'starts_on': isoDate(state.from!),
    'ends_on': isoDate(state.to!),
  };

  /// Reads what the removal or change would do; a failure is kept in
  /// [HolidayChangeDraft.preview] and thrown.
  Future<HolidayChange> preview() async {
    final asked = state;
    if (asked.holiday?.id == null || (!asked.removing && asked.to == null)) {
      throw StateError('Pick the holiday and its dates first.');
    }
    state = asked.copy(preview: const AsyncLoading());
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '${_path()}/change_preview',
            query: asked.removing ? null : _dates(),
          );
      final preview = _parse(json);
      if (ref.mounted && state.asks == asked.asks) {
        state = state.copy(preview: AsyncData(preview));
      }
      return preview;
    } on ApiError catch (e, s) {
      if (ref.mounted && state.asks == asked.asks) {
        state = state.copy(preview: AsyncError(e, s));
      }
      rethrow;
    }
  }

  /// Removes the holiday or saves its new dates. A second call while the first
  /// is on its way is the same call; another holiday's is its own.
  Future<HolidayChange> send() {
    final asks = state.asks;
    return _sending[asks] ??= _send().whenComplete(() {
      _sending.remove(asks);
    });
  }

  Future<HolidayChange> _send() async {
    final api = ref.read(apiClientProvider);
    final asked = state;
    final removing = asked.removing;
    final shown = state.preview?.value;
    // The dates the review was worked out from: changed on another phone
    // since, the API does nothing and says the dates now. Nor does it when
    // the change would do something else than the review said.
    final seen = {
      if (shown != null) ...{
        'seen_starts_on': isoDate(shown.startsOn),
        'seen_ends_on': isoDate(shown.endsOn),
        'shown': ?shown.shown,
      },
    };
    HolidayChange done;
    try {
      done = _parse(
        removing
            ? await api.delete(_path(), body: seen)
            : await api.patch(_path(), body: {..._dates(), ...seen}),
      );
    } on ApiError catch (e) {
      if ((e.code == 'holiday_changed' || e.code == shownChanged) &&
          ref.mounted) {
        ref.invalidate(coachHolidaysProvider);
        // What the change does by now, for the next press.
        if (state.asks == asked.asks) {
          await preview().then<void>((_) {}, onError: (Object _) {});
        }
      }
      if (!removing || e.code != 'not_found') rethrow;
      done = HolidayChange.removed(asked.holiday!);
    }
    if (done.done == null) throw unexpectedAnswer;
    if (ref.mounted) {
      if (state.asks == asked.asks) state = state.copy(done: done);
      // Lessons come back to, or leave, Schedule and Home.
      ref
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider)
        ..invalidate(coachHolidaysProvider);
    }
    return done;
  }

  HolidayChange _parse(Map<String, dynamic> json) =>
      readAnswer(() => HolidayChange.fromJson(json));
}
