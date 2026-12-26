import 'dart:async';
import 'dart:math' show min;

import 'package:dio/dio.dart';

import '../models/json_fields.dart';

/// An upload that didn't reach the bucket (the connection dropped, or the
/// link ran out). [message] is for the person uploading.
class UploadFailed implements Exception {
  const UploadFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Sends a file straight to the bucket through the link in [ticket]
/// (`upload_url` and `headers`, as the API answers them). [dio] is the plain
/// client: the link carries its own permission, so the sign-in token
/// is never sent there. It may take its time while it moves, and is given up
/// once nothing has moved for [_quiet]. Throws [UploadFailed].
Future<void> sendToBucket(
  Dio dio,
  Map<String, dynamic> ticket, {
  required bool isWeb,
  required int byteSize,
  required Stream<List<int>> Function() open,
  void Function(double done)? onProgress,
}) async {
  final url = jsonString(ticket, 'upload_url');
  final headers = jsonMap(ticket, 'headers');
  final stop = CancelToken();
  var quiet = Timer(_quiet, stop.cancel);
  try {
    await dio.put<void>(
      url,
      data: _pieces(open()),
      cancelToken: stop,
      options: Options(
        headers: {
          ...headers,
          // A browser sets the length itself (and refuses to be told).
          if (!isWeb) Headers.contentLengthHeader: byteSize,
        },
        sendTimeout: _longest,
        // In a browser this one counts from the start, the sending too.
        receiveTimeout: _longest,
      ),
      onSendProgress: (sent, total) {
        quiet.cancel();
        quiet = Timer(_quiet, stop.cancel);
        onProgress?.call(total > 0 ? sent / total : sent / byteSize);
      },
    );
  } on DioException {
    throw const UploadFailed("The upload didn't finish. Try again.");
  } finally {
    quiet.cancel();
  }
}

const _quiet = Duration(minutes: 2);
const _longest = Duration(minutes: 15);

/// A photo comes as one piece. In small ones a phone tells that it moves.
Stream<List<int>> _pieces(Stream<List<int>> file) async* {
  const size = 64 * 1024;
  await for (final bytes in file) {
    for (var at = 0; at < bytes.length; at += size) {
      yield bytes.sublist(at, min(at + size, bytes.length));
    }
  }
}
