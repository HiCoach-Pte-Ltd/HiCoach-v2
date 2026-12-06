import 'package:hi_coach/app/theme/hicoach_theme.dart';
import 'package:hi_coach/core/models/lesson_card.dart';
import 'package:material_ui/material_ui.dart';

/// Wraps a widget in the HiCoach theme for widget tests.
Widget wrap(Widget child) => MaterialApp(
  theme: buildHiCoachTheme(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

/// Chloe's lesson from the sample week (coach_home.json).
LessonCard get chloe => LessonCard.fromJson({
  'id': 'e769b1b0-38b3-5c6a-81a2-fb6e9e7d4885',
  'starts_at': '2026-12-12T11:00:00+08:00',
  'ends_at': '2026-12-12T12:00:00+08:00',
  'learner_name': 'Chloe',
  'payer_name': 'Lisa Moh',
  'location_name': 'Condo court, East Coast',
  'private_note': "Unit #12-04, tell the guard it's the tennis coach",
  'status': 'confirmed',
  'late_cancellation': false,
  'series': {'weekday': 6},
  'reschedule': null,
});
