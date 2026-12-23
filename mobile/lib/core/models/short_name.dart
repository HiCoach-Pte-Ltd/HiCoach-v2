final _title = RegExp(
  r'^(mr|mrs|ms|miss|mdm|madam|dr|prof|coach|uncle|auntie|aunty)\.?$',
  caseSensitive: false,
);

/// "Lisa" from "Lisa Moh". A title keeps the word after it: "Mrs Lee" from
/// "Mrs Lee Hui Min" (the server's `Copy.first_name`).
String shortName(String name) {
  final words = name.trim().split(RegExp(r'\s+'));
  return _title.hasMatch(words.first) ? words.take(2).join(' ') : words.first;
}
