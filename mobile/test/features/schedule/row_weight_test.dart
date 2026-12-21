import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:hi_coach/app/theme/hicoach_colors.dart';
import 'package:material_ui/material_ui.dart';

import 'schedule_support.dart';

/// The fill of the row that holds [name], or null when it has none.
Color? _fill(WidgetTester t, String name) => t
    .widget<Container>(
      find
          .ancestor(of: find.text(name).first, matching: find.byType(Container))
          .first,
    )
    .color;

Color? _ink(WidgetTester t, String words) =>
    t.widget<Text>(find.text(words).first).style?.color;

void main() {
  // Joshua, 21 Dec 2026: every row of the week looked the same.
  testPhone('the week list tints what needs an answer and what is today', (
    t,
  ) async {
    final schedule = example('coach_schedule');
    final lessons = (schedule['lessons'] as List).cast<Map<String, dynamic>>();
    lessons[1]['status'] = 'waiting_for_coach'; // Chloe, today 11:00 am
    lessons[2]['status'] = 'completed'; // Priya Lim, Sun 8:00 am
    await openSchedule(t, scheduleApp(schedule: schedule));
    final c = HiCoachColors.brand;

    // Waiting for the coach: amber, the one colour that means "act".
    expect(_fill(t, 'Chloe (Lisa Moh)'), c.amberSoft);
    // Booked and today: the palest green.
    expect(_fill(t, 'Marcus Tan'), c.emerald50);
    // Asked to move by the student: amber too.
    expect(_fill(t, 'Alex Tan'), c.amberSoft);
    // Booked for another day: no fill.
    expect(_fill(t, 'Ravi Nair'), isNull);
    // Over: no fill, and grey words.
    expect(_fill(t, 'Priya Lim'), isNull);
    expect(_ink(t, 'Priya Lim'), c.grey);
    expect(_ink(t, 'Ravi Nair'), c.ink);

    final dir = Platform.environment['SHOT_DIR'];
    if (dir == null) return;
    await t.runAsync(() async {
      RenderObject box = t.renderObject(find.text('Chloe (Lisa Moh)').first);
      while (box is! RenderRepaintBoundary) {
        box = box.parent!;
      }
      final image = await box.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(dir).createSync(recursive: true);
      File('$dir/week.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
