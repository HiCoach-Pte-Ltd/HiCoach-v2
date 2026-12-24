import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import 'whole_text.dart';

/// The name of a section ("Today", "What happens"), in sentence case. Screen
/// readers hear it as a heading.
class HcSectionLabel extends StatelessWidget {
  const HcSectionLabel(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: HcWholeWords(
      title,
      style: HiCoachText.labelStrong.copyWith(color: context.colors.grey),
    ),
  );
}
