import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the phones show before any screen of the app does. The tests never
/// build for a phone, so these read the files the builds use.
void main() {
  String read(String path) => File(path).readAsStringSync();
  const res = 'android/app/src/main/res';

  test('the app is called HiCoach under its icon on both phones', () {
    expect(
      read('android/app/src/main/AndroidManifest.xml'),
      contains('android:label="HiCoach"'),
    );
    expect(
      read('ios/Runner/Info.plist'),
      matches(r'<key>CFBundleDisplayName</key>\s*<string>HiCoach</string>'),
    );
  });

  test('the iPhone app says what the camera is for: Apple may refuse an app '
      'whose photo picker could open it and that says nothing', () {
    expect(
      read('ios/Runner/Info.plist'),
      matches(
        r'<key>NSCameraUsageDescription</key>\s*<string>HiCoach uses the '
        r'camera only when you choose to take a photo to add\.</string>',
      ),
    );
  });

  test("a notice's icon is a drawable the manifest names, so a shrunk build "
      'keeps it', () {
    final name = RegExp("_icon = '([a-z_]+)'")
        .firstMatch(read('lib/core/push/firebase_push_phone.dart'))!
        .group(1)!;
    expect(File('$res/drawable/$name.xml').existsSync(), isTrue);
    expect(
      read('android/app/src/main/AndroidManifest.xml'),
      contains('android:resource="@drawable/$name"'),
    );
  });

  test('every drawable and colour the Android files name is there', () {
    final files = Directory(res)
        .listSync(recursive: true)
        .whereType<File>()
        .toList();
    final names = {
      for (final f in files)
        '${f.parent.path.split('/').last.split('-').first}/'
            '${f.path.split('/').last.split('.').first}',
      for (final m in RegExp(
        '<color name="([^"]+)"',
      ).allMatches(read('$res/values/colors.xml')))
        'color/${m.group(1)}',
    };
    final used = {
      for (final text in [
        read('android/app/src/main/AndroidManifest.xml'),
        for (final f in files)
          if (f.path.endsWith('.xml')) f.readAsStringSync(),
      ])
        for (final m in RegExp(
          '"?@((?:drawable|mipmap|color)/[a-z_0-9]+)',
        ).allMatches(text))
          m.group(1)!,
    };
    expect(used, contains('mipmap/ic_launcher'));
    expect(used.difference(names), isEmpty);
  });

  test("Apple's store icon is 1024 square with no see-through part", () {
    final png = File(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
    ).readAsBytesSync();
    int at(int from) =>
        png.sublist(from, from + 4).fold(0, (n, b) => n << 8 | b);
    expect([at(16), at(20)], [1024, 1024]);
    // Colour type 2 is RGB without alpha: Apple refuses an icon with one.
    expect(png[25], 2);
  });
}
