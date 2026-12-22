import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_error.dart';
import '../home/home_controller.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import '../schedule/schedule_controller.dart';
import '../schedule/week_view.dart' show sgDay;
import 'coach_holidays.dart';
import 'holiday_preview.dart';

/// The dates being picked and what the API says about them.
class HolidayDraft {
  const HolidayDraft({this.from, this.to, this.preview, this.done});

  /// First and last day (midnight UTC of the Singapore date); [to] is null
  /// until the second tap.
  final DateTime? from;
  final DateTime? to;

  /// What the API says about [from] - [to]; null until both are picked.
  final AsyncValue<HolidayPreview>? preview;

  /// The answer to setting the holiday, once set.
  final HolidayPreview? done;

  bool get complete => from != null && to != null;
}

/// One holiday being set, over the Dates, Review and Done screens. Dropped
/// when the coach leaves them, so the next holiday starts empty.
final holidayControllerProvider =
    NotifierProvider.autoDispose<HolidayController, HolidayDraft>(
      HolidayController.new,
    );

class HolidayController extends Notifier<HolidayDraft> {
  Future<HolidayPreview>? _setting;

  @override
  HolidayDraft build() {
    // Keeps the coach's holidays read, so their days can't be picked.
    ref.listen(coachHolidaysProvider, (_, _) {});
    return const HolidayDraft();
  }

  DateTime get _today => sgDay(ref.read(clockProvider)());

  /// Why [day] can't be picked, or null when it can: a day before today, or a
  /// day of one of the coach's other holidays.
  String? unavailable(DateTime day) {
    if (day.isBefore(_today)) return 'past';
    return holidayTaken(ref, day) ? 'already a holiday' : null;
  }

  /// A tap on [day]: the first day, then the last. A last day before the first
  /// makes it the new first day; a third tap starts again. Returns false for a
  /// day that can't be picked. With both days picked the preview is read.
  bool pick(DateTime day) {
    if (unavailable(day) != null) return false;
    final from = state.from;
    if (from == null || state.to != null || day.isBefore(from)) {
      state = HolidayDraft(from: day);
      return true;
    }
    state = HolidayDraft(from: from, to: day);
    unawaited(preview().then<void>((_) {}, onError: (Object _) {}));
    return true;
  }

  /// Reads what a holiday for the picked dates would do. The screens show it
  /// through [HolidayDraft.preview]; a failure is kept there too and thrown, so
  /// it is not hidden. Asking again after a failure is the coach's "Try again".
  Future<HolidayPreview> preview() async {
    final from = state.from;
    final to = state.to;
    if (from == null || to == null) {
      throw StateError('Pick both dates first.');
    }
    state = HolidayDraft(from: from, to: to, preview: const AsyncLoading());
    try {
      final json = await ref
          .read(apiClientProvider)
          .get(
            '/api/v1/coach/holidays/preview',
            query: {'starts_on': isoDate(from), 'ends_on': isoDate(to)},
          );
      final preview = _parse(json);
      if (ref.mounted && state.from == from && state.to == to) {
        state = HolidayDraft(from: from, to: to, preview: AsyncData(preview));
      }
      return preview;
    } on ApiError catch (e, s) {
      if (ref.mounted && state.from == from && state.to == to) {
        state = HolidayDraft(from: from, to: to, preview: AsyncError(e, s));
      }
      rethrow;
    }
  }

  /// Sets the holiday: the API cancels what the preview showed. Answers the
  /// preview as it was, with `done`. A second call while the first is on its
  /// way is the same call, so nothing is sent twice. Throws an [ApiError]
  /// (the API's own message in it) when the holiday is refused.
  Future<HolidayPreview> set() {
    final running = _setting;
    if (running != null) return running;
    final from = state.from;
    final to = state.to;
    if (from == null || to == null) {
      throw StateError('Pick both dates first.');
    }
    final call = _set(from, to).whenComplete(() => _setting = null);
    return _setting = call;
  }

  Future<HolidayPreview> _set(DateTime from, DateTime to) async {
    final json = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/coach/holidays',
          body: {'starts_on': isoDate(from), 'ends_on': isoDate(to)},
        );
    final done = _parse(json);
    if (done.done == null) {
      throw const ApiError(
        'unexpected_response',
        'The server sent something the app does not understand.',
        200,
      );
    }
    if (ref.mounted) {
      state = HolidayDraft(
        from: from,
        to: to,
        preview: state.preview,
        done: done,
      );
      // The cancelled lessons leave Schedule and Home; the holiday joins
      // "Your holidays".
      ref
        ..invalidate(scheduleProvider)
        ..invalidate(requestsProvider)
        ..invalidate(homeControllerProvider)
        ..invalidate(coachHolidaysProvider);
    }
    return done;
  }

  HolidayPreview _parse(Map<String, dynamic> json) {
    try {
      return HolidayPreview.fromJson(json);
    } on FormatException {
      throw const ApiError(
        'unexpected_response',
        'The server sent something the app does not understand.',
        200,
      );
    }
  }
}
