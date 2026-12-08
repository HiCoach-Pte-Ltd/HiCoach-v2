import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A web socket, as much of one as the live connection uses. Tests fake it.
abstract class LiveSocket {
  /// Text from the server. Ends when the socket closes, for whatever reason
  /// (a failure to connect included); it never carries an error.
  Stream<String> get incoming;

  /// Sends [text]; does nothing on a socket that has closed.
  void send(String text);

  void close();
}

/// Opens the socket at an address. It connects in the background: a failure
/// shows as [LiveSocket.incoming] ending.
typedef LiveSocketOpener = LiveSocket Function(Uri uri);

final liveSocketOpenerProvider = Provider<LiveSocketOpener>(
  (_) => _ChannelSocket.open,
);

/// The real one, on phones and in the browser.
class _ChannelSocket implements LiveSocket {
  _ChannelSocket(this._channel);

  static LiveSocket open(Uri uri) {
    final channel = WebSocketChannel.connect(
      uri,
      // What a Rails Action Cable server speaks.
      protocols: const ['actioncable-v1-json'],
    );
    // A failure to connect also ends the stream, which is what is watched.
    unawaited(channel.ready.then<void>((_) {}, onError: (Object _) {}));
    return _ChannelSocket(channel);
  }

  final WebSocketChannel _channel;

  @override
  Stream<String> get incoming => _channel.stream
      .handleError((Object _) {})
      .where((frame) => frame is String)
      .cast<String>();

  @override
  void send(String text) {
    try {
      _channel.sink.add(text);
    } on StateError {
      // Closed already.
    }
  }

  @override
  void close() {
    unawaited(_channel.sink.close().then<void>((_) {}, onError: (Object _) {}));
  }
}
