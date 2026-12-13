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
/// is never sent there. Throws [UploadFailed].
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
  try {
    await dio.put<void>(
      url,
      data: open(),
      options: Options(
        headers: {
          ...headers,
          // A browser sets the length itself (and refuses to be told).
          if (!isWeb) Headers.contentLengthHeader: byteSize,
        },
        sendTimeout: const Duration(minutes: 15),
        receiveTimeout: const Duration(minutes: 2),
      ),
      onSendProgress: onProgress == null
          ? null
          : (sent, total) =>
                onProgress(total > 0 ? sent / total : sent / byteSize),
    );
  } on DioException {
    throw const UploadFailed("The upload didn't finish. Try again.");
  }
}
