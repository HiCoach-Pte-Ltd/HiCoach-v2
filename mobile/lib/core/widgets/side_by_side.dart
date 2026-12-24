import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';

/// Boxes or buttons that share a row: "Start" and "Length". With large text
/// each has the whole width, one under the other: half a small phone is too
/// narrow for "12:00 am", which then broke onto a second line nobody could see.
class HcSideBySide extends StatelessWidget {
  const HcSideBySide({
    super.key,
    required this.children,
    this.spacing = HiCoachShape.space12,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final List<Widget> children;
  final double spacing;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => HcLayout.largeTextOf(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: spacing,
          children: children,
        )
      : Row(
          crossAxisAlignment: crossAxisAlignment,
          spacing: spacing,
          children: [for (final child in children) Expanded(child: child)],
        );
}
