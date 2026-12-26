import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/api/shows_answer.dart';
import '../../core/auth/session_controller.dart';
import '../../core/calendar/phone_calendar.dart';
import '../../core/calendar/phone_calendar_sync.dart';
import 'calendar_models.dart';

/// The coach's calendar screen: Google Calendar, connected or not, with the
/// calendars whose busy times block lesson times, and the Apple Calendar part.
final calendarProvider =
    AsyncNotifierProvider.autoDispose<CalendarController, CalendarPage>(
      CalendarController.new,
    );

/// Opens Google's "allow HiCoach" page in place of the app: in the browser,
/// the same tab; from the phone app, the phone's own browser, which then opens
/// the app again. Google sends the coach back to the calendar screen. Tests
/// replace it.
final openGoogleProvider = Provider<Future<bool> Function(Uri)>((ref) {
  final mode = ref.watch(isWebProvider)
      ? LaunchMode.platformDefault
      : LaunchMode.externalApplication;
  return (uri) => launchUrl(uri, mode: mode, webOnlyWindowName: '_self');
});

/// The iPhone's calendars the coach can tick, and the ticked ones, for the
/// signed-in login.
final appleTicksProvider =
    FutureProvider.autoDispose<(List<PhoneCalendarInfo>, Set<String>)>((ref) {
      final session = ref.watch(sessionControllerProvider);
      return tickedCalendars(
        ref.watch(phoneCalendarProvider),
        session is SignedIn
            ? ref.watch(appleCalendarTicksProvider)(session.user.id)
            : null,
      );
    });

class CalendarController extends AsyncNotifier<CalendarPage>
    with ShowsAnswer<CalendarPage> {
  @override
  Future<CalendarPage> build() async =>
      CalendarPage.fromJson(await ref.watch(apiClientProvider).get(_path));

  static const _path = '/api/v1/coach/calendar';

  /// Reads the screen again; a failure shows as the screen's failed state
  /// and is thrown on.
  Future<void> _reload() async {
    try {
      final json = await ref.read(apiClientProvider).get(_path);
      if (!ref.mounted) return;
      state = AsyncData(CalendarPage.fromJson(json));
    } catch (e, stack) {
      if (ref.mounted) state = AsyncError(e, stack);
      rethrow;
    }
  }

  /// Runs [step], then reads the screen again whatever happened, so it shows
  /// what the server now says.
  Future<T> _thenReload<T>(Future<T> Function() step) async {
    try {
      return await step();
    } finally {
      await _reload();
    }
  }

  /// Google's page where the coach allows HiCoach. The phone app says so, to
  /// be opened again afterwards. `finishes`: this app takes the last step
  /// itself (FinishGoogleScreen). Throws ApiError (`503 calendar_off`) when
  /// Google Calendar isn't set up on the server.
  Future<Uri> connectUrl() async {
    final json = await ref
        .read(apiClientProvider)
        .post(
          '/api/v1/coach/calendar/connect',
          body: {
            'from': ref.read(isWebProvider) ? 'web' : 'phone',
            'finishes': true,
          },
          asks: true,
        );
    return Uri.parse(json['url'] as String);
  }

  /// The calendars whose busy times block lesson times. Only [changed] is
  /// changed: the others may be newer on the server.
  Future<void> setBlocking(List<String> ids, {required String changed}) async {
    final json = await ref
        .read(apiClientProvider)
        .patch(
          '/api/v1/coach/calendar',
          body: {
            'blocking_ids': ids,
            'changed': [changed],
          },
        );
    if (!ref.mounted) return;
    showAnswer(CalendarPage.fromJson(json));
  }

  /// The server's notice, and whether lessons may still be in the calendar.
  Future<({String? notice, bool left})> disconnect() async {
    final json = await ref
        .read(apiClientProvider)
        .delete('/api/v1/coach/calendar');
    if (ref.mounted) showAnswer(CalendarPage.fromJson(json));
    return (
      notice: json['notice'] as String?,
      left: json['lessons_left'] == true,
    );
  }

  /// Turns Apple Calendar on, on this iPhone ([PhoneCalendarSync.turnOn]),
  /// [replace] taking it over from Google Calendar or another iPhone.
  Future<String?> useApple({required bool replace}) => _thenReload(
    () => ref.read(phoneCalendarSyncProvider).turnOn(replace: replace),
  );

  /// Turns Apple Calendar off and takes the HiCoach calendar off this iPhone.
  Future<void> turnOffApple() =>
      _thenReload(() => ref.read(phoneCalendarSyncProvider).turnOff());

  /// Keeps the coach's ticks and sends their busy times at once.
  Future<void> chooseApple(Set<String> ids) =>
      _thenReload(() => ref.read(phoneCalendarSyncProvider).choose(ids));
}
