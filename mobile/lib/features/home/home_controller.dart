import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_in_view.dart';
import '../../core/offline/last_loaded.dart';
import 'home_summary.dart';

/// Loads the coach's Home. Dropped when the screen is left, so the next visit
/// (or the next person to sign in) starts fresh. Reload with
/// `ref.invalidate` or `ref.refresh(homeControllerProvider.future)`.
///
/// While the server is still reading the weather, Home loads again by itself
/// every few seconds; the server stops saying so within half a minute. In the
/// hour before a lesson whose card shows rain, it loads again every 2 minutes,
/// so rain that has just started shows without a refresh (docs/requirements.md,
/// "Weather on the lesson card").
final homeControllerProvider = FutureProvider.autoDispose<HomeSummary>((
  ref,
) async {
  void againIn(Duration wait) {
    if (!ref.mounted) return;
    // Coming back from the background reads Home by itself.
    final again = Timer(wait, () {
      if (appInView) ref.invalidateSelf();
    });
    ref.onDispose(again.cancel);
  }

  final api = ref.watch(apiClientProvider);
  final HomeSummary summary;
  try {
    final json = await loadOrLastKept(
      ref,
      store: ref.read(lastHomeStoreProvider),
      since: homeOfflineSinceProvider,
      load: () => api.get('/api/v1/coach/home'),
      now: ref.read(clockProvider)(),
    );
    summary = HomeSummary.fromJson(json);
  } on Object {
    // Out of signal, say: the screen keeps what it had and goes on trying.
    againIn(_rainEvery);
    rethrow;
  }
  if (ref.mounted && ref.read(homeOfflineSinceProvider) != null) {
    // The copy kept from before: try for a fresh one again soon.
    againIn(_rainEvery);
    return summary;
  }
  if (ref.mounted) {
    ref.read(requestsWaitingProvider.notifier).set(summary.requestsWaiting);
    ref.read(unreadMessagesProvider.notifier).set(summary.unreadMessages);
    final wait = summary.rainLoading
        ? const Duration(seconds: 4)
        : _nextRain(summary, ref.read(clockProvider)());
    if (wait != null) againIn(wait);
  }
  return summary;
});

/// The server reads the rain stations every 5 minutes.
const _rainEvery = Duration(minutes: 2);

/// How long until the rain on today's cards may have changed: every 2 minutes
/// in the hour before a lesson or class starts (the last time is just after
/// the start, when the words change), or when that hour begins. Null when
/// nothing still to start shows rain.
Duration? _nextRain(HomeSummary summary, DateTime now) {
  final starts = [
    for (final l in summary.lessons)
      if (l.rain != null && l.startsAt.isAfter(now)) l.startsAt,
    for (final g in summary.groupClasses)
      if (g.rain != null && g.startsAt.isAfter(now)) g.startsAt,
  ]..sort();
  if (starts.isEmpty) return null;
  final wait = starts.first.subtract(const Duration(hours: 1)).difference(now);
  return wait > _rainEvery ? wait : _rainEvery;
}
