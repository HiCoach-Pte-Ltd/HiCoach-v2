import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';

/// A label with its value at the row's end: "Weekly lessons ... S$989.56".
/// With large text (from 130% on a small phone) the value goes under the label
/// when both don't fit side by side, so the label keeps its whole words (coach
/// screens audit, finding 1: beside a wide figure, "Weekly lessons" had no room
/// for a word).
///
/// A screen reader reads the two as one, so a figure is never heard without
/// what it is for ([oneStop]).
class HcLabelAndValue extends StatelessWidget {
  const HcLabelAndValue({
    super.key,
    required this.label,
    required this.value,
    this.gap = HiCoachShape.space12,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.oneStop = true,
  });

  final Widget label;
  final Widget value;

  /// Off where one of the two is a heading or a button, read on its own, and
  /// inside a button, which reads both as its own words.
  final bool oneStop;

  /// The space between them, and how they line up, side by side.
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final both = _both(context);
    return oneStop ? MergeSemantics(child: both) : both;
  }

  Widget _both(BuildContext context) {
    if (!HcLayout.crowdedOf(context)) {
      return Row(
        crossAxisAlignment: crossAxisAlignment,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(child: label),
          SizedBox(width: gap),
          value,
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: HiCoachShape.space12,
        children: [label, value],
      ),
    );
  }
}
