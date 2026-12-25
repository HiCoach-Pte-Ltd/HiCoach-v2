import 'package:material_ui/material_ui.dart';

import '../format/sg_format.dart';
import '../layout/wide_layout.dart';

/// [style] as a Text draws it, for measuring words: heavier, so wider, when the
/// phone is set to bold text.
TextStyle drawnStyle(BuildContext context, TextStyle style) =>
    MediaQuery.boldTextOf(context)
    ? style.copyWith(fontWeight: FontWeight.bold)
    : style;

/// The text size at which every one of [words] fits in [width]: the phone's own,
/// or as much smaller as the widest needs. [style] is as drawn.
TextScaler scalerToFit(
  BuildContext context,
  Iterable<String> words,
  TextStyle style,
  double width,
) {
  final size = style.fontSize ?? 16;
  var scale = MediaQuery.textScalerOf(context).scale(size) / size;
  // Letter spacing doesn't shrink with the letters, so the size is found
  // against the measured width, a few times over. A pixel under, as a
  // measured width rounds up.
  for (var round = 0; round < 4 && width > 1; round++) {
    var widest = 0.0;
    for (final word in words) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(scale),
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    if (widest <= width - 1) break;
    scale *= (width - 1) / widest;
  }
  return TextScaler.linear(scale);
}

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
    this.textScaler,
  });

  final String text;
  final TextStyle style;

  /// Where it sits in its space when drawn smaller: the start, or the end
  /// for a figure on the right.
  final AlignmentGeometry alignment;
  final TextAlign? textAlign;

  /// The size it shares with the words beside it ([scalerToFit]).
  final TextScaler? textScaler;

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
        textScaler: textScaler,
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
/// An address (an email, a link) still breaks, and so do more than [longest]
/// letters in a row ("hahahaha…" in a chat): shrunk to one line, it would be too
/// small to read, and so would the words around it. A sentence in Chinese or
/// Japanese has no spaces, so over eight of its letters break too (Korean
/// as well); a name in them stays whole.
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

  /// Longer than any word or name.
  static const longest = 40;

  /// A letter of a language written without spaces, or with letters a line may
  /// end after.
  static final _unspaced = RegExp(
    r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
    unicode: true,
  );

  /// Where a line may break: at a space, or after a hyphen inside a name. "11:00 am"
  /// may not (SgFormat.wholeTimes).
  static final _breaks = RegExp(
    r'[^\S\u00A0]+|(?<=[\p{L}\p{M}\p{N}]-)(?=\p{L})',
    unicode: true,
  );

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
    // What may break has no say in the size.
    final words = text
        .split(_breaks)
        .where(
          (word) =>
              word.length <= longest &&
              !word.contains(RegExp('[@/]')) &&
              _unspaced.allMatches(word).length <= 8,
        );
    return _words(
      style,
      scalerToFit(context, words, drawnStyle(context, style), width),
    );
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
}
