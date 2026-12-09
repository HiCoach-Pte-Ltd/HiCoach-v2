import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import 'calendar_models.dart';

/// The coach's Google Calendar: connected or not, and the calendars whose
/// busy times block lesson times.
final calendarProvider =
    AsyncNotifierProvider.autoDispose<CalendarController, CalendarPage>(
      CalendarController.new,
    );

/// Opens Google's "allow HiCoach" page in place of the app (in the browser,
/// the same tab), so Google sends the coach back to the calendar screen.
/// Tests replace it.
final openGoogleProvider = Provider<Future<bool> Function(Uri)>(
  (_) =>
      (uri) => launchUrl(uri, webOnlyWindowName: '_self'),
);

class CalendarController extends AsyncNotifier<CalendarPage> {
  @override
  Future<CalendarPage> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/calendar');
    return CalendarPage.fromJson(json);
  }

  /// Google's page where the coach allows HiCoach. Throws ApiError
  /// (`503 calendar_off`) when Google Calendar isn't set up on the server.
  Future<Uri> connectUrl() async {
    final json = await ref
        .read(apiClientProvider)
        .post('/api/v1/coach/calendar/connect');
    return Uri.parse(json['url'] as String);
  }

  /// The calendars whose busy times block lesson times.
  Future<void> setBlocking(List<String> ids) async {
    final json = await ref
        .read(apiClientProvider)
        .patch('/api/v1/coach/calendar', body: {'blocking_ids': ids});
    if (!ref.mounted) return;
    state = AsyncData(CalendarPage.fromJson(json));
  }

  Future<void> disconnect() async {
    final json = await ref
        .read(apiClientProvider)
        .delete('/api/v1/coach/calendar');
    if (!ref.mounted) return;
    state = AsyncData(CalendarPage.fromJson(json));
  }
}
