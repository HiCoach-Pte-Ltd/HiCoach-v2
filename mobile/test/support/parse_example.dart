import 'dart:convert';
import 'dart:io';

import 'package:hi_coach/core/models/lesson_card.dart';

/// Reads `docs/api/examples/NAME.json`. Tests run from `mobile/`; CI checks out
/// the whole repo, so the docs folder is one level up.
Object? readExample(String name) =>
    jsonDecode(File('../docs/api/examples/$name.json').readAsStringSync());

/// Parses an example response with the app's real model classes and returns
/// every lesson card found in it. Throws if anything does not parse.
List<LessonCard> parseExample(String name, Object? json) {
  final body = json! as Map<String, dynamic>;
  switch (name) {
    case 'coach_home':
      final today = body['today']! as Map<String, dynamic>;
      final money = body['money']! as Map<String, dynamic>;
      final month = body['month']! as Map<String, dynamic>;
      // Money and month figures are whole cents or null, never floats.
      for (final v in [
        money['this_week_cents'],
        money['wallet_cents'],
        month['so_far_cents'],
        month['best_month_cents'],
      ]) {
        v as int?;
      }
      return _cards(today['lessons']);
    case 'coach_schedule':
    case 'coach_lessons':
      return _cards(body['lessons']);
    case 'coach_requests':
      return [
        for (final r in body['requests']! as List)
          LessonCard.fromJson(
            (r as Map<String, dynamic>)['lesson']! as Map<String, dynamic>,
          ),
      ];
  }
  throw ArgumentError('Unknown example: $name');
}

List<LessonCard> _cards(Object? list) => [
  for (final l in list! as List) LessonCard.fromJson(l as Map<String, dynamic>),
];
