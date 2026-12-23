import 'short_name.dart';

/// How a list of people is named in short: by first name, and by whole name
/// for those who share a first name (spec, 7 Dec 2026; the server's
/// `Copy.line_names`). `{'Sarah Koh': 'Sarah Koh', 'Sarah Chen': 'Sarah Chen',
/// 'Lisa Moh': 'Lisa'}`.
Map<String, String> lineNames(Iterable<String> names) {
  final whole = names.toSet();
  return {
    for (final name in whole)
      name: whole.where((n) => shortName(n) == shortName(name)).length > 1
          ? name
          : shortName(name),
  };
}
