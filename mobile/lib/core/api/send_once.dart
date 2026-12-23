import 'api_error.dart';

/// Sends something the server would make a second time if it were sent again:
/// a message, a lesson link, a package. When the answer is lost, what is there
/// now is read, and something new that wasn't [call]'s `before` means it
/// arrived. The next press of the same looks again first, as the server can
/// finish after the app stopped waiting.
class SendOnce {
  ({String what, Set<String> before})? _lost;

  /// [send]s [what] (told apart from another by these words). [before] is the
  /// ids of what looks like it on screen, null when that isn't loaded and is
  /// asked for first; [now] those the server has.
  /// Returns the id of one that arrived although its answer was lost, null
  /// when [send] was answered. Throws what [send] threw when it isn't there,
  /// and what [now] threw when the second press can't look: nothing is then
  /// sent.
  Future<String?> call(
    String what, {
    required Set<String>? before,
    required Future<Set<String>> Function() now,
    required Future<void> Function() send,
  }) async {
    final again = _lost?.what == what;
    final known = again ? _lost!.before : before ?? await now();
    Future<String?> arrived() async {
      final id = (await now()).difference(known).firstOrNull;
      if (id != null) _lost = null;
      return id;
    }

    if (again) {
      final id = await arrived();
      if (id != null) return id;
    }
    _lost = null;
    try {
      await send();
      return null;
    } on Object catch (e) {
      if (!answerLost(e) || neverSent(e)) rethrow;
      _lost = (what: what, before: known);
      try {
        final id = await arrived();
        if (id != null) return id;
      } on Object {
        // Still no signal: the next press looks.
      }
      rethrow;
    }
  }
}
