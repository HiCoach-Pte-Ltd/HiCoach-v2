import 'dart:io';

/// Deletes the phone's own copy of a photo that was picked or taken, once it
/// is read: it can be of somebody's ID. The one in the gallery stays.
Future<void> forgetPicked(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // The phone clears its copies by itself later.
  }
}
