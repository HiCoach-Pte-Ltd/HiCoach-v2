import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/live/live_socket.dart';
import '../../core/models/json_fields.dart';

/// Hears from the server while a chat is on screen (docs/requirements.md,
/// "Chat, 8 Dec 2026": a new message and "Seen" show at once).
abstract class ChatLive {
  /// Fires each time the chat with [conversationId] should be asked for
  /// again: a new message, the other person has read it, or the connection is
  /// up (something may have been missed while it wasn't). Listening opens the
  /// connection and cancelling closes it, so it is open only while a chat is.
  Stream<void> changes(String conversationId);
}

final chatLiveProvider = Provider<ChatLive>(
  (ref) => CableChatLive(
    api: ref.watch(apiClientProvider),
    open: ref.watch(liveSocketOpenerProvider),
    baseUrl: apiBaseUrl,
  ),
);

/// The student's side (piece A8): its own "read" signals are nothing new to
/// it, and while the connection can't be made the chat is asked for every 20
/// seconds instead, as hicoach.app's open chat page does (docs/requirements.md,
/// "The student's chat page").
final studentChatLiveProvider = Provider<ChatLive>(
  (ref) => CableChatLive(
    api: ref.watch(apiClientProvider),
    open: ref.watch(liveSocketOpenerProvider),
    baseUrl: apiBaseUrl,
    me: 'student',
    fallback: const Duration(seconds: 20),
  ),
);

/// The live connection to the HiCoach server (docs/api/README.md, "Live
/// updates for an open chat"): a ticket from the API opens a web socket, the
/// chat is subscribed to, and each signal is passed on. A connection that
/// drops, or can't be made, is tried again after a wait that grows.
class CableChatLive implements ChatLive {
  CableChatLive({
    required this.api,
    required this.open,
    required this.baseUrl,
    this.me = 'coach',
    this.waits = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    this.fallback,
  });

  final ApiClient api;
  final LiveSocketOpener open;

  /// The API's address; the live connection is at `/cable` on the same server.
  final String baseUrl;

  /// Whose app this is: its own "read" signals are nothing new to it.
  final String me;

  /// How long to wait before each try after a failure; the last one repeats.
  final List<Duration> waits;

  /// While set, a connection that fails makes the chat be asked for this
  /// often until it is up again. The coach's app has none.
  final Duration? fallback;

  Uri _address(String ticket) {
    final api = Uri.parse(baseUrl);
    return api.replace(
      scheme: api.scheme == 'http' ? 'ws' : 'wss',
      path: '/cable',
      queryParameters: {'ticket': ticket},
    );
  }

  @override
  Stream<void> changes(String conversationId) {
    final identifier = jsonEncode({
      'channel': 'ChatChannel',
      'id': conversationId,
    });
    late final StreamController<void> out;
    var stopped = false;
    var failures = 0;
    LiveSocket? socket;
    Timer? retry;
    Timer? asking;

    late final Future<void> Function() connect;

    void tryAgain() {
      if (stopped) return;
      final wait = waits[failures < waits.length ? failures : waits.length - 1];
      failures++;
      retry = Timer(wait, connect);
      final every = fallback;
      if (every != null && asking == null) {
        asking = Timer.periodic(every, (_) => out.add(null));
      }
    }

    void stop() {
      stopped = true;
      retry?.cancel();
      asking?.cancel();
      socket?.close();
      socket = null;
    }

    void hear(LiveSocket from, String text) {
      final Object? frame;
      try {
        frame = jsonDecode(text);
      } on FormatException {
        return;
      }
      if (frame is! Map<String, dynamic>) return;
      switch (frame['type']) {
        case 'welcome':
          from.send(
            jsonEncode({'command': 'subscribe', 'identifier': identifier}),
          );
        case 'confirm_subscription':
          failures = 0;
          asking?.cancel();
          asking = null;
          out.add(null);
        case 'reject_subscription':
          // Not this login's chat: there is nothing to wait for.
          stop();
        case null:
          final signal = frame['message'];
          if (signal is! Map<String, dynamic>) return;
          final ownRead = signal['event'] == 'read' && signal['by'] == me;
          if (!ownRead) out.add(null);
      }
    }

    connect = () async {
      if (stopped) return;
      final String ticket;
      try {
        ticket = jsonString(
          await api.post('/api/v1/live_ticket', asks: true),
          'ticket',
        );
      } on ApiError {
        tryAgain();
        return;
      } on FormatException {
        tryAgain();
        return;
      }
      if (stopped) return;
      final opened = socket = open(_address(ticket));
      opened.incoming.listen(
        (text) {
          if (!stopped) hear(opened, text);
        },
        onDone: () {
          if (identical(socket, opened)) socket = null;
          tryAgain();
        },
      );
    };

    out = StreamController<void>(onListen: connect, onCancel: stop);
    return out.stream;
  }
}
