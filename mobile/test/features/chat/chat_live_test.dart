import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/api/api_client.dart';
import 'package:hi_coach/core/auth/token_store.dart';
import 'package:hi_coach/core/live/live_socket.dart';
import 'package:hi_coach/features/chat/chat_live.dart';

import '../../support/fake_api.dart';

/// A web socket the test plays the server's side of.
class FakeSocket implements LiveSocket {
  FakeSocket(this.uri);

  final Uri uri;
  final _incoming = StreamController<String>();
  final sent = <Object?>[];
  bool closed = false;

  @override
  Stream<String> get incoming => _incoming.stream;

  @override
  void send(String text) => sent.add(jsonDecode(text));

  @override
  void close() {
    closed = true;
    drop();
  }

  /// The server sends [frame].
  void receive(Object? frame) => _incoming.add(jsonEncode(frame));

  /// The connection is lost.
  void drop() {
    if (!_incoming.isClosed) _incoming.close();
  }
}

const _identifier = '{"channel":"ChatChannel","id":"c1"}';

/// The server's signal for chat c1.
Map<String, Object?> _signal(String event, String by) => {
  'identifier': _identifier,
  'message': {'event': event, 'by': by},
};

/// Lets the fake network, the sockets and zero-length waits run.
Future<void> _settle() => pumpEventQueue(times: 50);

void main() {
  late List<FakeSocket> sockets;
  late FakeAdapter adapter;
  late bool ticketsFail;
  late int changes;

  /// Listens to chat c1; every ticket request gets a new ticket.
  StreamSubscription<void> listen({
    List<Duration> waits = const [Duration.zero],
    Duration fallback = const Duration(seconds: 20),
  }) {
    final live = CableChatLive(
      api: ApiClient(
        baseUrl: 'https://api.test',
        tokens: InMemoryTokenStore(),
        dio: Dio()..httpClientAdapter = adapter,
      ),
      open: (uri) {
        final socket = FakeSocket(uri);
        sockets.add(socket);
        return socket;
      },
      baseUrl: 'https://api.test',
      waits: waits,
      fallback: fallback,
    );
    final listening = live.changes('c1').listen((_) => changes++);
    addTearDown(listening.cancel);
    return listening;
  }

  setUp(() {
    sockets = [];
    ticketsFail = false;
    changes = 0;
    var tickets = 0;
    adapter = FakeAdapter(
      (o) => ticketsFail
          ? errorReply(500, 'server_error')
          : jsonReply(200, {'ticket': 't${++tickets}', 'expires_in': 60}),
    );
  });

  test('a ticket opens the socket, and the chat is subscribed to', () async {
    listen();
    await _settle();
    final asked = adapter.requests.single;
    expect((asked.method, asked.path), ('POST', '/api/v1/live_ticket'));
    final socket = sockets.single;
    expect(socket.uri.toString(), 'wss://api.test/cable?ticket=t1');
    expect(socket.sent, isEmpty);

    socket.receive({'type': 'welcome'});
    await _settle();
    expect(socket.sent, [
      {'command': 'subscribe', 'identifier': _identifier},
    ]);
    expect(changes, 0);

    // Listening from here: anything before may have been missed.
    socket.receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await _settle();
    expect(changes, 1);
  });

  test('a new message and the other person reading are passed on', () async {
    listen();
    await _settle();
    final socket = sockets.single
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await _settle();
    expect(changes, 1);

    socket.receive(_signal('message', 'student'));
    await _settle();
    expect(changes, 2);
    socket.receive(_signal('message', 'coach'));
    await _settle();
    expect(changes, 3);
    socket.receive(_signal('read', 'student'));
    await _settle();
    expect(changes, 4);

    // The coach's own reading, the server's pings and anything unreadable
    // are nothing new.
    socket
      ..receive(_signal('read', 'coach'))
      ..receive({'type': 'ping', 'message': 1})
      ..receive('not a frame')
      .._incoming.add('not json');
    await _settle();
    expect(changes, 4);
  });

  test('a dropped connection is opened again with a new ticket', () async {
    listen();
    await _settle();
    sockets.single
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'})
      ..drop();
    await _settle();
    expect(sockets, hasLength(2));
    expect(sockets.last.uri.queryParameters['ticket'], 't2');

    sockets.last
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await _settle();
    // Back: the chat is asked for again, in case something was missed.
    expect(changes, 2);
  });

  // On the tester's own clock: on the machine's, a busy moment let the timer
  // run once more, or once less, than was waited for.
  testWidgets('the chat is asked for on a timer while the connection is down, '
      'and no longer once it is back', (t) async {
    final listening = listen(
      waits: const [Duration(milliseconds: 150)],
      fallback: const Duration(milliseconds: 10),
    );
    await t.pump(Duration.zero);
    sockets.single
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'})
      ..drop();
    await t.pump(Duration.zero);
    expect(changes, 1);

    // Asked for every 10 ms.
    await t.pump(const Duration(milliseconds: 80));
    expect(changes, 9);

    // Opened again after 150 ms: one more change for being back, then the
    // timer is off.
    await t.pump(const Duration(milliseconds: 69));
    expect(sockets, hasLength(1));
    await t.pump(const Duration(milliseconds: 1));
    expect(sockets, hasLength(2));
    final down = changes;
    sockets.last
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await t.pump(Duration.zero);
    expect(changes, down + 1);
    await t.pump(const Duration(milliseconds: 60));
    expect(changes, down + 1);
    unawaited(listening.cancel());
  });

  testWidgets('a connection that goes silent without closing is given up on '
      'after 10 seconds and opened again', (t) async {
    final listening = listen();
    await t.pump(Duration.zero);
    final silent = sockets.single
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await t.pump(Duration.zero);

    // The server's pings keep it.
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(seconds: 3));
      silent.receive({'type': 'ping', 'message': i});
      await t.pump(Duration.zero);
    }
    await t.pump(const Duration(milliseconds: 9900));
    expect((sockets.length, silent.closed), (1, false));

    await t.pump(const Duration(milliseconds: 100));
    await t.pump(Duration.zero);
    expect((sockets.length, silent.closed), (2, true));
    sockets.last
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await t.pump(Duration.zero);
    // The chat is asked for again: something may have been missed.
    expect(changes, 2);
    unawaited(listening.cancel());
  });

  testWidgets('a connection that is never answered is given up on too', (
    t,
  ) async {
    final listening = listen();
    await t.pump(Duration.zero);
    expect(sockets, hasLength(1));
    await t.pump(const Duration(seconds: 10));
    await t.pump(Duration.zero);
    expect(sockets, hasLength(2));
    unawaited(listening.cancel());
  });

  testWidgets('while nobody can see the app it asks for nothing, and tries '
      'again once it is back', (t) async {
    final listening = listen(
      waits: const [Duration(milliseconds: 150)],
      fallback: const Duration(milliseconds: 10),
    );
    await t.pump(Duration.zero);
    sockets.single
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'confirm_subscription'});
    await t.pump(Duration.zero);
    changes = 0;
    void go(List<AppLifecycleState> states) =>
        states.forEach(t.binding.handleAppLifecycleStateChanged);
    go([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    sockets.single
      ..receive(_signal('message', 'student'))
      ..drop();
    await t.pump(Duration.zero);
    await t.pump(const Duration(seconds: 5));
    expect(changes, 0);
    expect(adapter.requests, hasLength(1));

    go([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(Duration.zero);
    expect(adapter.requests, hasLength(2));
    expect(sockets, hasLength(2));
    unawaited(listening.cancel());
  });

  test('with no ticket to be had it keeps trying', () async {
    ticketsFail = true;
    listen();
    await _settle();
    expect(sockets, isEmpty);
    expect(adapter.requests.length, greaterThan(1));

    ticketsFail = false;
    await _settle();
    expect(sockets, hasLength(1));
  });

  test('cancelling closes the socket and stops trying', () async {
    final listening = listen();
    await _settle();
    sockets.single.receive({'type': 'welcome'});
    await _settle();
    await listening.cancel();
    await _settle();
    expect(sockets.single.closed, isTrue);
    expect(sockets, hasLength(1));
    expect(adapter.requests, hasLength(1));
  });

  test("a chat that isn't this login's is given up on", () async {
    listen();
    await _settle();
    sockets.single
      ..receive({'type': 'welcome'})
      ..receive({'identifier': _identifier, 'type': 'reject_subscription'});
    await _settle();
    expect(sockets.single.closed, isTrue);
    expect(sockets, hasLength(1));
    expect(changes, 0);
  });

  test('the socket address follows the API address', () async {
    final live = CableChatLive(
      api: ApiClient(
        baseUrl: 'http://localhost:3000',
        tokens: InMemoryTokenStore(),
        dio: Dio()..httpClientAdapter = adapter,
      ),
      open: (uri) {
        final socket = FakeSocket(uri);
        sockets.add(socket);
        return socket;
      },
      baseUrl: 'http://localhost:3000',
    );
    final listening = live.changes('c1').listen((_) {});
    addTearDown(listening.cancel);
    await _settle();
    expect(
      sockets.single.uri.toString(),
      'ws://localhost:3000/cable?ticket=t1',
    );
  });
}
