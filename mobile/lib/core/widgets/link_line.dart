import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'whole_text.dart';

/// A link on a line of its own, with an icon, for a screen without a list:
/// "Open in Google Maps", "Add to calendar".
class HcLinkLine extends StatelessWidget {
  const HcLinkLine({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HcTapSemantics(
      link: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: HiCoachShape.space8,
            children: [
              Icon(icon, size: 18, color: c.emerald700),
              Flexible(
                child: HcWholeWords(
                  label,
                  style: HiCoachText.bodyStrong.copyWith(
                    color: pressed ? c.emerald800 : c.emerald700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
