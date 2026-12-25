import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

extension FindWords on CommonFinders {
  /// The text that reads [words], also where a time is kept by its "am" or "pm"
  /// with a space that doesn't break (SgFormat.wholeTimes).
  Finder words(String words, {bool skipOffstage = true}) => byWidgetPredicate(
    (widget) =>
        widget is Text &&
        (widget.data ?? widget.textSpan?.toPlainText())?.replaceAll(
              '\u00A0',
              ' ',
            ) ==
            words,
    description: 'text that reads "$words"',
    skipOffstage: skipOffstage,
  );
}
