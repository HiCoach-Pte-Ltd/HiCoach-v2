import 'package:flutter_riverpod/flutter_riverpod.dart';

/// For a screen that is read from the server and also shows what the server
/// answers to a change made on it.
mixin ShowsAnswer<T> on AsyncNotifier<T> {
  /// Shows [answer] in place of what was read. A read still on its way (the
  /// app came back to the front, a notice arrived, a pull-down) may have begun
  /// before the change and would undo it here, so it starts over.
  void showAnswer(T answer) {
    final reading = state.isLoading;
    state = AsyncData(answer);
    if (reading) ref.invalidateSelf();
  }
}
