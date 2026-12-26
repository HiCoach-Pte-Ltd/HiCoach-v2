import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/core/media/picked_file_io.dart';

void main() {
  late Directory cache;
  setUp(() => cache = Directory.systemTemp.createTempSync('cache'));
  tearDown(() => cache.deleteSync(recursive: true));

  File put(String name) => File('${cache.path}/$name')
    ..createSync(recursive: true)
    ..writeAsStringSync('x');

  test('both of Android\'s copies go, and nothing else', () async {
    final full = put('a1b2/my card.jpg');
    final small = put('scaled_my card.jpg');
    final other = put('c3d4/another.jpg');
    await forgetPicked(small.path);
    expect([full, small, other].map((f) => f.existsSync()), [
      false,
      false,
      true,
    ]);
  });

  test(
    'a photo that is one file goes, and one that is gone is no error',
    () async {
      final photo = put('image_picker_1.jpg');
      await forgetPicked(photo.path);
      expect(photo.existsSync(), isFalse);
      await forgetPicked(photo.path);
    },
  );
}
