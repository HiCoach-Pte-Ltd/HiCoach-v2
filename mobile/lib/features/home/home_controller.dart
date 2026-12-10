import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'home_summary.dart';

/// Loads the coach's Home. Dropped when the screen is left, so the next visit
/// (or the next person to sign in) starts fresh. Reload with
/// `ref.invalidate` or `ref.refresh(homeControllerProvider.future)`.
///
/// While the server is still reading the weather, Home loads again by itself
/// every few seconds; the server stops saying so within half a minute.
final homeControllerProvider = FutureProvider.autoDispose<HomeSummary>((
  ref,
) async {
  final json = await ref.watch(apiClientProvider).get('/api/v1/coach/home');
  final summary = HomeSummary.fromJson(json);
  if (ref.mounted) {
    ref.read(requestsWaitingProvider.notifier).set(summary.requestsWaiting);
    ref.read(unreadMessagesProvider.notifier).set(summary.unreadMessages);
    if (summary.rainLoading) {
      final again = Timer(const Duration(seconds: 4), ref.invalidateSelf);
      ref.onDispose(again.cancel);
    }
  }
  return summary;
});
