import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';

/// A label with its value at the row's end: "Weekly lessons ... S$989.56".
/// With large text the value goes under the label when both don't fit side
/// by side, so the label keeps its whole words (coach screens audit, finding
/// 1: beside a wide figure, "Weekly lessons" had no room for a word).
class HcLabelAndValue extends StatelessWidget {
  const HcLabelAndValue({super.key, required this.label, required this.value});

  final Widget label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    if (!HcLayout.largeTextOf(context)) {
      return Row(
        children: [
          Expanded(child: label),
          const SizedBox(width: HiCoachShape.space12),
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
