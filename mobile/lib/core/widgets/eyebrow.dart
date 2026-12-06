import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';

/// A section title in small capitals. Screen readers hear the title as
/// written, as a heading.
class HcEyebrow extends StatelessWidget {
  const HcEyebrow(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: title,
    excludeSemantics: true,
    child: Text(
      title.toUpperCase(),
      style: HiCoachText.eyebrow.copyWith(color: context.colors.grey),
    ),
  );
}
