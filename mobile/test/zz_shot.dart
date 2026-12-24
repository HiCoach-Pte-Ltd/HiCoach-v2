import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta/meta.dart';
import 'package:flutter/foundation.dart';

bool _loaded = false;
Future<void> fonts(WidgetTester t) async {
  if (_loaded) return;
  await t.runAsync(() async {
    final list = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final f in list.cast<Map<String, dynamic>>()) {
      final l = FontLoader(f['family'] as String);
      for (final a in (f['fonts'] as List)) { l.addFont(rootBundle.load((a as Map)['asset'] as String)); }
      await l.load();
    }
  });
  _loaded = true;
}

Future<void> shot(WidgetTester t, String name) async {
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final image = await layer.toImage(Offset.zero & t.view.physicalSize, pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('${Platform.environment['OUT']}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

@isTest
void phone(String name, Future<void> Function(WidgetTester) body, {double h = 844}) =>
    testWidgets(name, (t) async {
      t.view.physicalSize = Size(390, h);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      debugDisableShadows = false;
      await fonts(t);
      try { await body(t); } finally { debugDisableShadows = true; }
    });
