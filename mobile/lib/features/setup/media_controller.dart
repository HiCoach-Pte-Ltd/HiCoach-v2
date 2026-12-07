import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/media/media_picker.dart';
import '../../core/models/json_fields.dart';
import 'setup_controller.dart';

/// The coach's photo and showcase video (`GET /api/v1/coach/media`).
class CoachMedia {
  const CoachMedia({
    required this.photoUrl,
    required this.videoUrl,
    required this.limits,
  });

  /// Links that show the files for a few hours; null until added.
  final String? photoUrl;
  final String? videoUrl;
  final List<MediaLimit> limits;

  MediaLimit? limitFor(String kind) =>
      limits.where((l) => l.kind == kind).firstOrNull;

  factory CoachMedia.fromJson(Map<String, dynamic> json) => CoachMedia(
    photoUrl: switch (jsonOptMap(json, 'photo')) {
      final p? => jsonString(p, 'url'),
      null => null,
    },
    videoUrl: switch (jsonOptMap(json, 'video')) {
      final v? => jsonString(v, 'url'),
      null => null,
    },
    limits: jsonList(json, 'limits', MediaLimit.fromJson),
  );
}

class MediaLimit {
  const MediaLimit({
    required this.kind,
    required this.contentTypes,
    required this.maxBytes,
  });

  final String kind;
  final List<String> contentTypes;
  final int maxBytes;

  factory MediaLimit.fromJson(Map<String, dynamic> json) => MediaLimit(
    kind: jsonString(json, 'kind'),
    contentTypes: jsonStrings(json, 'content_types'),
    maxBytes: jsonInt(json, 'max_bytes'),
  );
}

/// An upload that didn't reach the bucket (the connection dropped, or the
/// link ran out). [message] is for the coach.
class UploadFailed implements Exception {
  const UploadFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

final mediaProvider =
    AsyncNotifierProvider.autoDispose<MediaController, CoachMedia>(
      MediaController.new,
    );

/// Sends a file straight to the bucket through the link the API signs, then
/// attaches it (docs/api/README.md, "Photo and showcase video"). Throws
/// ApiError with the API's message, or [UploadFailed].
class MediaController extends AsyncNotifier<CoachMedia> {
  @override
  Future<CoachMedia> build() async {
    final json = await ref.watch(apiClientProvider).get('/api/v1/coach/media');
    return CoachMedia.fromJson(json);
  }

  /// Sends the cropped photo (a JPEG).
  Future<void> uploadPhoto(
    Uint8List jpeg, {
    void Function(double done)? onProgress,
  }) => _upload(
    kind: 'photo',
    contentType: 'image/jpeg',
    byteSize: jpeg.length,
    open: () => Stream.value(jpeg),
    onProgress: onProgress,
  );

  Future<void> uploadVideo(
    PickedVideo video, {
    void Function(double done)? onProgress,
  }) => _upload(
    kind: 'video',
    contentType: video.contentType!,
    byteSize: video.byteSize,
    open: video.open,
    onProgress: onProgress,
  );

  /// Takes the photo or video down.
  Future<void> remove(String kind) async {
    final json = await ref
        .read(apiClientProvider)
        .delete('/api/v1/coach/media/$kind');
    _settle(json);
  }

  Future<void> _upload({
    required String kind,
    required String contentType,
    required int byteSize,
    required Stream<List<int>> Function() open,
    void Function(double done)? onProgress,
  }) async {
    final api = ref.read(apiClientProvider);
    final ticket = await api.post(
      '/api/v1/coach/media/uploads',
      body: {'kind': kind, 'content_type': contentType, 'byte_size': byteSize},
    );
    final key = jsonString(ticket, 'key');
    final url = jsonString(ticket, 'upload_url');
    final headers = jsonMap(ticket, 'headers');
    try {
      // The plain client: the bucket's link carries its own permission, so
      // the coach's sign-in token is never sent there.
      await ref
          .read(dioProvider)
          .put<void>(
            url,
            data: open(),
            options: Options(
              headers: {
                ...headers,
                // A browser sets the length itself (and refuses to be told).
                if (!ref.read(isWebProvider))
                  Headers.contentLengthHeader: byteSize,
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
    final json = await api.put('/api/v1/coach/media/$kind', body: {'key': key});
    _settle(json);
  }

  void _settle(Map<String, dynamic> json) {
    final media = CoachMedia.fromJson(json);
    if (!ref.mounted) return;
    state = AsyncData(media);
    setupChanged(ref);
  }
}
