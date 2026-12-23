import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_error.dart';
import '../auth/session_controller.dart';
import '../auth/token_store.dart';

/// The last copy of a screen the server sent, kept on the phone so the screen
/// can still show it with no signal (docs/requirements.md, "No signal",
/// Decided 7 Dec 2026). It is kept with the login it belongs to, and is
/// never shown to another login. Signing out deletes it.
class LastLoaded {
  const LastLoaded(this.json, this.savedAt);

  /// The server's answer, as it came.
  final Map<String, dynamic> json;

  /// When it came (an instant).
  final DateTime savedAt;

  /// Keeps [json] for [userId]. Storage trouble only loses the copy.
  static Future<void> keep(
    TokenStore store, {
    required String userId,
    required Map<String, dynamic> json,
    required DateTime at,
  }) async {
    try {
      await store.write(
        jsonEncode({
          'user': userId,
          'at': at.toUtc().toIso8601String(),
          'body': json,
        }),
      );
    } on Object {
      // No copy this time; the screen still shows what it loaded.
    }
  }

  /// The copy kept for [userId], or null (none, another login's, unreadable).
  static Future<LastLoaded?> read(TokenStore store, String userId) async {
    try {
      final raw = await store.read();
      if (raw == null) return null;
      final kept = jsonDecode(raw);
      if (kept is! Map<String, dynamic> || kept['user'] != userId) return null;
      final body = kept['body'];
      final at = DateTime.tryParse(kept['at'] as String? ?? '');
      if (body is! Map<String, dynamic> || at == null) return null;
      return LastLoaded(body, at);
    } on Object {
      return null;
    }
  }
}

/// True when [error] means no answer came at all (no signal), the one case
/// where a kept copy stands in for the screen.
bool isNoConnection(Object error) => error is ApiError && error.status == 0;

/// The signed-in login's id, or null.
String? signedInUserId(Ref ref) =>
    switch (ref.read(sessionControllerProvider)) {
      SignedIn(:final user) => user.id,
      _ => null,
    };

/// How long the app waits for an answer before it shows what the phone kept.
/// On a weak signal the answer, or the failure, can take half a minute.
const showKeptAfter = Duration(seconds: 5);

/// Loads a screen's answer with [load]. A good answer is kept in [store] for
/// the login signed in, and [since] is cleared. With no signal, the copy kept
/// for that login is returned instead and [since] says when it was loaded;
/// any other failure, or no copy, is rethrown.
///
/// A screen that opens gets the copy after [showKeptAfter] too, counted from
/// the start of the app for the first one. The answer
/// takes its place as soon as it comes.
Future<Map<String, dynamic>> loadOrLastKept(
  Ref ref, {
  required TokenStore store,
  required NotifierProvider<OfflineSince, DateTime?> since,
  required Future<Map<String, dynamic>> Function() load,
  required DateTime now,
}) async {
  final userId = signedInUserId(ref);
  final offline = ref.read(since.notifier);

  Future<Map<String, dynamic>> loadAndKeep() async {
    final json = await load();
    // Not once the screen is gone: the person may have signed out meanwhile.
    if (userId != null && ref.mounted) {
      await LastLoaded.keep(store, userId: userId, json: json, at: now);
    }
    return json;
  }

  final late = offline._takeLate();
  final answer = late == null ? loadAndKeep() : Future.value(late);
  LastLoaded? early;
  try {
    final json = await (ref.isFirstBuild && userId != null
        ? answer.timeout(
            ref.read(sessionControllerProvider.notifier).takeWait(),
            onTimeout: () async {
              early = await LastLoaded.read(store, userId);
              if (early == null) return answer;
              void landed(Map<String, dynamic> json) {
                if (!ref.mounted) return;
                offline._late = json;
                ref.invalidateSelf();
              }

              // When it fails, the copy stays and the screen's next try runs.
              unawaited(answer.then(landed, onError: (_) {}));
              return early!.json;
            },
          )
        : answer);
    if (ref.mounted) offline.set(early?.savedAt);
    return json;
  } on Object catch (error) {
    if (userId == null || !isNoConnection(error)) rethrow;
    final kept = await LastLoaded.read(store, userId);
    if (kept == null) rethrow;
    if (ref.mounted) offline.set(kept.savedAt);
    return kept.json;
  }
}

/// When the copy a screen is showing was loaded, while it shows a kept copy
/// because there is no signal; null while it shows a fresh answer. A new
/// sign-in starts from null.
class OfflineSince extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    ref.watch(sessionControllerProvider);
    _late = null;
    return null;
  }

  /// An answer that came after the kept copy was shown, for the screen's next
  /// build to show.
  Map<String, dynamic>? _late;

  Map<String, dynamic>? _takeLate() {
    final late = _late;
    _late = null;
    return late;
  }

  void set(DateTime? at) => state = at;
}

/// When the open screens were last read, while they couldn't be read again
/// (AppFrame). Home and Schedule of the coach say so by themselves.
final screensOldSinceProvider = NotifierProvider<OfflineSince, DateTime?>(
  OfflineSince.new,
);

/// The coach's Home, as last loaded.
final homeOfflineSinceProvider = NotifierProvider<OfflineSince, DateTime?>(
  OfflineSince.new,
);

/// The student's or parent's Home, as last loaded.
final studentHomeOfflineSinceProvider =
    NotifierProvider<OfflineSince, DateTime?>(OfflineSince.new);

/// The coach's Schedule, as last loaded.
final scheduleOfflineSinceProvider = NotifierProvider<OfflineSince, DateTime?>(
  OfflineSince.new,
);
