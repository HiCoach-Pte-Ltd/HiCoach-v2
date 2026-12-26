import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import 'picked_file_io.dart'
    if (dart.library.js_interop) 'picked_file_web.dart';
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

/// A PDF the coach picked. [read] gives its bytes, once its size is known to
/// be allowed.
class PickedPdf {
  const PickedPdf({
    required this.name,
    required this.byteSize,
    required this.read,
  });

  final String name;
  final int byteSize;
  final Future<Uint8List> Function() read;
}

/// What the phone kept of a pick: a photo, or a video.
typedef LostPick = ({PickedPhoto? photo, PickedVideo? video});

/// The photo as a plain JPEG the right way up, without what the phone saved
/// inside it (such as the place it was taken): someone else will open it.
/// Null when it can't be read as a photo.
Uint8List? plainPhoto(Uint8List bytes) {
  final img.Image? photo;
  try {
    photo = img.decodeImage(bytes);
  } on Object {
    return null;
  }
  if (photo == null) return null;
  final upright = img.bakeOrientation(photo)..exif = img.ExifData();
  return img.encodeJpg(upright, quality: 88);
}

/// Picks the coach's photo and showcase video from the phone's gallery or,
/// in the browser, from the computer's files. Tests replace it.
abstract class MediaPicker {
  /// Null when the coach closed the picker.
  Future<PickedPhoto?> pickPhoto();

  /// Null when the coach closed the picker.
  Future<PickedVideo?> pickVideo();

  /// A photo or screenshot that shows what happened in a lesson, wide enough
  /// to read. Null when the coach closed the picker.
  Future<PickedPhoto?> pickEvidencePhoto();

  /// A photo taken now with the camera on the back of the phone, as wide as
  /// [pickEvidencePhoto]'s. It isn't kept in the gallery. Null when the camera
  /// was closed. In a computer's browser this picks a file.
  Future<PickedPhoto?> takePhoto();

  /// Null when the coach closed the picker.
  Future<PickedPdf?> pickPdf();

  /// Android only: the photo or video picked while Android had closed the app,
  /// or null. The phone hands it over once. See [OffersLostPick].
  Future<LostPick?> lost();
}

/// What [pick] gave. When the phone can't hand the file over (a photo that is
/// only in iCloud, with no signal), [failed] says so and this is null, as for a
/// closed picker.
Future<T?> pickOrSay<T>(
  Future<T?> Function() pick, {
  required VoidCallback failed,
}) async {
  try {
    return await pick();
  } on Object catch (e) {
    // A second tap before the picker opened: the picker is open.
    const open = {'multiple_request', 'already_active'};
    if (e is! PlatformException || !open.contains(e.code)) failed();
    return null;
  }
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
    return file == null ? null : _video(file);
  }

  Future<PickedVideo> _video(XFile file) async => PickedVideo(
    name: file.name,
    byteSize: await file.length(),
    contentType: videoContentType(file.name, file.mimeType),
    length: await _length(file),
    open: file.openRead,
  );

  // Made as small as the pick asked for, like any other.
  @override
  Future<LostPick?> lost() async {
    final answer = await _picker.retrieveLostData();
    return switch ((answer.type, answer.file)) {
      (RetrieveType.image, final file?) => (
        photo: await _read(file),
        video: null,
      ),
      (RetrieveType.video, final file?) => (
        photo: null,
        video: await _video(file),
      ),
      _ => null,
    };
  }

  @override
  Future<PickedPhoto?> pickEvidencePhoto() => _readable(ImageSource.gallery);

  @override
  Future<PickedPhoto?> takePhoto() => _readable(ImageSource.camera);

  Future<PickedPhoto?> _readable(ImageSource source) async {
    // Only the width is limited, so a long screenshot of a chat stays
    // readable. Shrinking makes the phone send a JPEG (never HEIC).
    final file = await _picker.pickImage(
      source: source,
      maxWidth: 2048,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    return file == null ? null : _read(file);
  }

  Future<PickedPhoto> _read(XFile file) async {
    final photo = PickedPhoto(await file.readAsBytes());
    await forgetPicked(file.path);
    return photo;
  }

  @override
  Future<PickedPdf?> pickPdf() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'PDF',
          extensions: ['pdf'],
          mimeTypes: ['application/pdf'],
          uniformTypeIdentifiers: ['com.adobe.pdf'],
        ),
      ],
    );
    if (file == null) return null;
    return PickedPdf(
      name: file.name,
      byteSize: await file.length(),
      read: file.readAsBytes,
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
