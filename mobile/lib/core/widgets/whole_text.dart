import 'package:material_ui/material_ui.dart';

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
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(
      text,
      style: style,
      textAlign: textAlign,
      maxLines: 1,
      softWrap: false,
    ),
  );
}
