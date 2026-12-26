import 'dart:io';

/// Deletes the phone's own copies of a photo that was picked or taken, once it
/// is read: it can be of somebody's ID. The one in the gallery stays.
///
/// Android makes two of a picked photo: the full one in a folder of its own in
/// the cache (`<cache>/<random>/card.jpg`), and the smaller one HiCoach is
/// given (`<cache>/scaled_card.jpg`). The picker leaves both.
Future<void> forgetPicked(String path) async {
  const scaled = 'scaled_';
  final file = File(path);
  final name = file.uri.pathSegments.last;
  try {
    if (name.startsWith(scaled)) {
      final full = name.substring(scaled.length);
      await for (final folder in file.parent.list(followLinks: false)) {
        if (folder is! Directory) continue;
        final copy = File('${folder.path}/$full');
        if (await copy.exists()) await copy.delete();
      }
    }
    await file.delete();
  } on FileSystemException {
    // The phone clears its cache by itself later.
  }
}
