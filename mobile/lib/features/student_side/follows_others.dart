import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Renewed when something may have changed elsewhere: a push says so, or the
/// app is back from the background (`readLessonsAgain`). For the screens that
/// can't be read again at any moment, as someone may be half way through
/// booking or paying: each picks its own moment ([FollowsOthers]).
final changedElsewhereProvider = Provider.autoDispose<Object>((_) => Object());

/// A screen that is read again when something changed elsewhere, but never
/// while something is half done on it: then once that is over.
mixin FollowsOthers<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  bool _behind = false;
  bool _reading = false;

  /// A request is on its way, or the card form, the bank or a question about
  /// what to send is open.
  bool get halfDone;

  /// Reads the screen again without a spinner. What was typed or picked
  /// stays, a price that changed is said, and a failure keeps what is shown.
  Future<void> readAgain();

  /// Called first in `build`, which runs again once nothing is half done.
  void followOthers() {
    ref.listen(changedElsewhereProvider, (_, _) {
      _behind = true;
      _catchUp();
    });
    if (_behind) _catchUp();
  }

  /// What was read came while something was half done: read once it is over.
  void readLater() => _behind = true;

  // After the frame: a page shown again hears of it in the middle of one.
  void _catchUp() => WidgetsBinding.instance
    ..addPostFrameCallback((_) async {
      if (!mounted || !_behind || _reading || halfDone) return;
      _behind = false;
      _reading = true;
      try {
        await readAgain();
      } finally {
        _reading = false;
      }
      // Something changed again meanwhile.
      if (mounted && _behind) _catchUp();
    })
    ..ensureVisualUpdate();
}

/// Reads a provider again behind what it shows.
mixin ReadsQuietly<T> on AsyncNotifier<T> {
  /// Shows what [read] answers, and gives it with what was shown before. Null,
  /// and nothing changes, when it can't be read, or when a change made here
  /// was answered meanwhile, as that is newer.
  Future<({T before, T now})?> readQuietly(Future<T> Function() read) async {
    final shown = state;
    if (shown.isLoading) return null;
    // It couldn't be read before: tried again as "Try again" does.
    if (!shown.hasValue) {
      ref.invalidateSelf();
      return null;
    }
    try {
      final now = await read();
      if (!ref.mounted || !identical(state, shown)) return null;
      state = AsyncData(now);
      return (before: shown.requireValue, now: now);
    } on Object {
      return null;
    }
  }
}
