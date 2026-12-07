import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import 'video_source_io.dart'
    if (dart.library.js_interop) 'video_source_web.dart';

/// A photo the coach picked, as its bytes (a JPEG or PNG, at most 2048 px
/// across: the picker shrinks larger ones).
class PickedPhoto {
  const PickedPhoto(this.bytes);

  final Uint8List bytes;
}

/// A video the coach picked. [open] reads it from the start, so a 100 MB
/// file is sent without being held in memory.
class PickedVideo {
  const PickedVideo({
    required this.name,
    required this.byteSize,
    required this.contentType,
    required this.length,
    required this.open,
  });

  final String name;
  final int byteSize;

  /// `video/mp4` or `video/quicktime`, or null for any other kind of file.
  final String? contentType;

  /// How long it plays, or null when it couldn't be read.
  final Duration? length;
  final Stream<List<int>> Function() open;
}

/// Picks the coach's photo and showcase video from the phone's gallery or,
/// in the browser, from the computer's files. Tests replace it.
abstract class MediaPicker {
  /// Null when the coach closed the picker.
  Future<PickedPhoto?> pickPhoto();

  /// Null when the coach closed the picker.
  Future<PickedVideo?> pickVideo();
}

final mediaPickerProvider = Provider<MediaPicker>((_) => PluginMediaPicker());

/// The video kinds HiCoach takes, by file ending (the browser and phones
/// don't always say).
String? videoContentType(String name, String? mimeType) {
  if (mimeType == 'video/mp4' || mimeType == 'video/quicktime') {
    return mimeType;
  }
  final lower = name.toLowerCase();
  if (lower.endsWith('.mp4') || lower.endsWith('.m4v')) return 'video/mp4';
  if (lower.endsWith('.mov')) return 'video/quicktime';
  return null;
}

class PluginMediaPicker implements MediaPicker {
  final _picker = ImagePicker();

  @override
  Future<PickedPhoto?> pickPhoto() async {
    // Shrinking it makes the phone send a JPEG (never HEIC), small enough to
    // crop quickly.
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    return PickedPhoto(await file.readAsBytes());
  }

  @override
  Future<PickedVideo?> pickVideo() async {
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return null;
    return PickedVideo(
      name: file.name,
      byteSize: await file.length(),
      contentType: videoContentType(file.name, file.mimeType),
      length: await _length(file),
      open: file.openRead,
    );
  }

  Future<Duration?> _length(XFile file) async {
    final VideoPlayerController controller;
    try {
      controller = videoControllerFor(file.path);
    } on Object {
      return null;
    }
    try {
      await controller.initialize().timeout(const Duration(seconds: 20));
      final length = controller.value.duration;
      return length > Duration.zero ? length : null;
    } on Object {
      return null;
    } finally {
      await controller.dispose();
    }
  }
}
