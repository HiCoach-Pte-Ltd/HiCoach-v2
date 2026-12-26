import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/shows_answer.dart';
import 'settings_models.dart';

/// The coach's settings, changed with [SettingsController.change].
final settingsProvider =
    AsyncNotifierProvider.autoDispose<SettingsController, CoachSettings>(
      SettingsController.new,
    );

class SettingsController extends AsyncNotifier<CoachSettings>
    with ShowsAnswer<CoachSettings> {
  @override
  Future<CoachSettings> build() async {
    final json = await ref
        .watch(apiClientProvider)
        .get('/api/v1/coach/settings');
    return CoachSettings.fromJson(json);
  }

  /// Sends [changes] (any of the settings, as the API names them) and shows
  /// the answer. Throws ApiError (`422 invalid_setting`, with the API's
  /// message) when it is refused; the settings stay as they were.
  Future<void> change(Map<String, Object?> changes) async {
    final json = await ref
        .read(apiClientProvider)
        .patch('/api/v1/coach/settings', body: changes);
    final saved = CoachSettings.fromJson(json);
    if (!ref.mounted) return;
    showAnswer(saved);
  }
}
