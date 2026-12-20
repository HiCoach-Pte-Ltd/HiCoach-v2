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

/// Loads a screen's answer with [load]. A good answer is kept in [store] for
/// the login signed in, and [since] is cleared. With no signal, the copy kept
/// for that login is returned instead and [since] says when it was loaded;
/// any other failure, or no copy, is rethrown.
Future<Map<String, dynamic>> loadOrLastKept(
  Ref ref, {
  required TokenStore store,
  required NotifierProvider<OfflineSince, DateTime?> since,
  required Future<Map<String, dynamic>> Function() load,
  required DateTime now,
}) async {
  final userId = signedInUserId(ref);
  try {
    final json = await load();
    if (userId != null) {
      await LastLoaded.keep(store, userId: userId, json: json, at: now);
    }
    if (ref.mounted) ref.read(since.notifier).set(null);
    return json;
  } on Object catch (error) {
    if (userId == null || !isNoConnection(error)) rethrow;
    final kept = await LastLoaded.read(store, userId);
    if (kept == null) rethrow;
    if (ref.mounted) ref.read(since.notifier).set(kept.savedAt);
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
    return null;
  }

  void set(DateTime? at) => state = at;
}

/// The coach's Home, as last loaded.
final homeOfflineSinceProvider = NotifierProvider<OfflineSince, DateTime?>(
  OfflineSince.new,
);

/// The coach's Schedule, as last loaded.
final scheduleOfflineSinceProvider = NotifierProvider<OfflineSince, DateTime?>(
  OfflineSince.new,
);
