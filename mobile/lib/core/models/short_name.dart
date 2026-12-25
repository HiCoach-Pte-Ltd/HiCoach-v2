import 'package:flutter/widgets.dart' show StringCharacters;

final _title = RegExp(
  r'^(mr|mrs|ms|miss|mdm|madam|dr|prof|coach|uncle|auntie|aunty)\.?$',
  caseSensitive: false,
);

final _letter = RegExp(r'\p{L}\p{M}*', unicode: true);

/// "Lisa" from "Lisa Moh". A title keeps the word after it: "Mrs Lee" from
/// "Mrs Lee Hui Min", and an emoji in front is passed over: "Mia" from
/// "👧 Mia". The comma of "Tan, Wei Ming" is left out: "Tan" (the server's
/// `Copy.first_name`).
String shortName(String name) {
  final all = name.trim().split(RegExp(r'\s+'));
  final named = all.skipWhile((word) => !word.contains(_letter)).toList();
  final words = named.isEmpty ? all : named;
  final short = words.take(_title.hasMatch(words.first) ? 2 : 1).join(' ');
  return short.replaceFirst(RegExp(r',$'), '');
}

/// The letter in the circle of someone with no photo: the first letter with
/// the signs that belong to it, or the first character of a name without one.
/// An emoji is several codes, never cut in two (the server's `Copy.initial`).
String initialOf(String name) =>
    (_letter.stringMatch(name) ?? name.characters.firstOrNull ?? '')
        .toUpperCase();
