import 'package:dio/dio.dart';

import 'fake_api.dart';
import 'parse_example.dart' show readExample;

/// The example the server answers a coach's screen with, by its path. Null for a
/// path that names no example.
Object? coachExample(RequestOptions o) {
  const base = '/api/v1/coach/';
  if (o.path == '/api/v1/me') return {'user': userJson()};
  if (!o.path.startsWith(base)) return null;
  final name = switch (o.path.substring(base.length).split('/')) {
    ['students', 'overview'] => 'students_overview',
    ['students', _] => 'student',
    ['lessons', _] => 'lesson',
    ['group_classes', _] => 'group_class',
    [final page] => page,
    _ => null,
  };
  return name == null ? null : readExample('coach_$name');
}
