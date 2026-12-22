/// How a list of people is named in short: by first name, and by whole name
/// for those who share a first name (spec, 7 Dec 2026; the server's
/// `Copy.line_names`). `{'Sarah Koh': 'Sarah Koh', 'Sarah Chen': 'Sarah Chen',
/// 'Lisa Moh': 'Lisa'}`.
Map<String, String> lineNames(Iterable<String> names) {
  String first(String name) => name.trim().split(RegExp(r'\s+')).first;
  final whole = names.toSet();
  return {
    for (final name in whole)
      name: whole.where((n) => first(n) == first(name)).length > 1
          ? name
          : first(name),
  };
}
