import 'short_name.dart';

/// "Lisa" from "Lisa Moh". "New student" stands for someone who has given no
/// name yet and is not a name, so it reads "the student" (issue #258; the
/// server's `Copy.first_name`). A line that starts with it goes through
/// [sentenceCase].
String firstNameOf(String name) => name.trim() == 'New student'
    ? 'the student'
    : shortName(name);

/// [text] with a capital first letter.
String sentenceCase(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// How a list of people is named in short: by first name, and by whole name
/// for those who share a first name (spec, 7 Dec 2026; the server's
/// `Copy.line_names`). `{'Sarah Koh': 'Sarah Koh', 'Sarah Chen': 'Sarah Chen',
/// 'Lisa Moh': 'Lisa'}`.
Map<String, String> lineNames(Iterable<String> names) {
  final whole = names.toSet();
  return {
    for (final name in whole)
      name: whole.where((n) => firstNameOf(n) == firstNameOf(name)).length > 1
          ? name
          : firstNameOf(name),
  };
}
