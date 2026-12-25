import 'package:material_ui/material_ui.dart';

import '../format/sg_format.dart';
import '../layout/wide_layout.dart';

/// [style] as a Text draws it, for measuring words: heavier, so wider, when the
/// phone is set to bold text.
TextStyle drawnStyle(BuildContext context, TextStyle style) =>
    MediaQuery.boldTextOf(context)
    ? style.copyWith(fontWeight: FontWeight.bold)
    : style;

/// A figure or a single word that must stay whole: "S$1,598.52", "Schedule".
/// When even the whole width is too narrow for it (very large text on a
/// phone), it is drawn smaller to fit instead of breaking in the middle
/// (coach screens audit, finding 1: "S$ / 3,1 / 98. / 52"). At every other
/// size it is plain text. Only for one word: a sentence wraps between words.
class HcWholeText extends StatelessWidget {
  const HcWholeText(
    this.text, {
    super.key,
    required this.style,
    this.alignment = AlignmentDirectional.centerStart,
    this.textAlign,
  });

  final String text;
  final TextStyle style;

  /// Where it sits in its space when drawn smaller: the start, or the end
  /// for a figure on the right.
  final AlignmentGeometry alignment;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final said = SgFormat.spoken(text);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(
        text,
        semanticsLabel: said == text ? null : said,
        style: style,
        textAlign: textAlign,
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

/// Words that wrap between them, drawn smaller when one is wider than its
/// space: with very large text on a small phone, "Your WhatsApp number" keeps
/// "WhatsApp" whole. Below 130% text it is plain text.
///
/// An address (an email, a link) still breaks, and so does a word that wouldn't
/// fit even at [smallest] ("hahahaha…" in a chat): shrunk to one line, it would
/// be too small to read, and so would the words around it.
class HcWholeWords extends StatelessWidget {
  const HcWholeWords(
    this.text, {
    super.key,
    this.style = const TextStyle(),
    this.width,
    this.textAlign,
    this.maxLines,
    this.semanticsLabel,
  });

  /// The smallest letters a word is shrunk to, as the app's smallest text at the
  /// usual size.
  static const smallest = 12.0;

  final String text;

  /// What differs from the style around it: nothing for a button's words.
  final TextStyle style;
  final TextAlign? textAlign;

  /// Where a long name stops, with "…".
  final int? maxLines;
  final String? semanticsLabel;

  /// The space it has, for a parent that can't measure it (an
  /// [IntrinsicHeight]).
  final double? width;

  @override
  Widget build(BuildContext context) {
    if (!HcLayout.largeTextOf(context)) return _words(style);
    return switch (width) {
      final width? => _fitted(context, width),
      null => LayoutBuilder(builder: (c, box) => _fitted(c, box.maxWidth)),
    };
  }

  Widget _fitted(BuildContext context, double width) {
    // As it will be drawn: a list tile's title adds letter spacing.
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final drawn = drawnStyle(context, style);
    final size = style.fontSize ?? 16;
    var scale = MediaQuery.textScalerOf(context).scale(size) / size;
    final words = [
      for (final word in text.split(RegExp(r'\s+')))
        if (!word.contains(RegExp('[@/]')) &&
            _widthOf(word, drawn, TextScaler.linear(smallest / size)) <
                width - 1)
          word,
    ];
    // Letter spacing doesn't shrink with the letters, so the size is found
    // against the measured width, a few times over. A pixel under, as a
    // measured width rounds up.
    for (var round = 0; round < 4 && width > 1; round++) {
      final widest = _widest(words, drawn, TextScaler.linear(scale));
      if (widest <= width - 1) break;
      scale *= (width - 1) / widest;
    }
    return _words(style, TextScaler.linear(scale));
  }

  Widget _words(TextStyle style, [TextScaler? scaler]) => Text(
    text,
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    textScaler: scaler,
    semanticsLabel: semanticsLabel,
  );

  double _widest(List<String> words, TextStyle style, TextScaler scaler) =>
      words.fold(0, (widest, word) {
        final width = _widthOf(word, style, scaler);
        return width > widest ? width : widest;
      });

  double _widthOf(String word, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: word, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
