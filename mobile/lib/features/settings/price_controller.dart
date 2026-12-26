import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../../core/models/json_fields.dart';
import '../lesson/reschedule_options.dart' show isoDate;
import '../setup/setup_controller.dart';
import '../setup/setup_models.dart';
import 'price_models.dart';

/// The price sheet for a new rate of the coach's sport [sportId]: what it
/// would do, with a rise starting on [startsOn] (null: the earliest day).
/// Throws ApiError (`422 invalid_rate`, `422 rise_date`) when refused.
Future<PricePreview> fetchPricePreview(
  ApiClient api, {
  required String sportId,
  required int cents,
  DateTime? startsOn,
}) async {
  final json = await api.get(
    '/api/v1/coach/sports/$sportId/price_change',
    query: {
      'hourly_rate_cents': '$cents',
      if (startsOn != null) 'starts_on': isoDate(startsOn),
    },
  );
  return PricePreview.fromJson(json);
}

/// Sets a new rate for the coach's sport [sportId] ([appliesTo] is
/// `new_bookings`, `all_series` or `some_series` with [seriesIds]; a rise
/// starts on [startsOn]; [shown] is the preview's). Answers what changed, in sentences. The sports and
/// the planned rises are read again. Throws ApiError when refused. It takes
/// the [container], not a page's ref: the coach may leave before the answer.
Future<List<String>> changeRate(
  ProviderContainer container, {
  required String sportId,
  required int cents,
  required String appliesTo,
  List<String> seriesIds = const [],
  DateTime? startsOn,
  String? shown,
}) async {
  final json = await container
      .read(apiClientProvider)
      .patch(
        '/api/v1/coach/sports/$sportId',
        body: {
          'hourly_rate_cents': cents,
          'applies_to': appliesTo,
          if (appliesTo == 'some_series') 'series_ids': seriesIds,
          if (startsOn != null) 'starts_on': isoDate(startsOn),
          'shown': ?shown,
        },
      );
  final lines = jsonStrings(json, 'lines');
  CoachSports.fromJson(json); // Throws if the sports don't parse.
  container
    ..invalidate(sportsProvider)
    ..invalidate(plannedRisesProvider);
  return lines;
}

/// The rises students have been told about that haven't started.
final plannedRisesProvider =
    AsyncNotifierProvider.autoDispose<
      PlannedRisesController,
      List<PlannedRise>
    >(PlannedRisesController.new);

class PlannedRisesController extends AsyncNotifier<List<PlannedRise>> {
  @override
  Future<List<PlannedRise>> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/price_changes');
    return PlannedRise.listFromJson(json);
  }

  /// Calls off a rise: its classes keep their rate and their students are
  /// told. Throws ApiError (`409 not_planned` once it has started).
  Future<void> callOff(String id) async {
    final json = await ref
        .read(apiClientProvider)
        .delete('/api/v1/coach/price_changes/$id');
    final rises = PlannedRise.listFromJson(json);
    if (!ref.mounted) return;
    state = AsyncData(rises);
  }
}
