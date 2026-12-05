import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';

/// Fills an empty section with a calm line, never a zero
/// (design/system/project/components/EmptyStateCard). Emerald 50 fill, radius
/// 20. The action is optional: leave it out until it leads somewhere.
class HcEmptyStateCard extends StatelessWidget {
  const HcEmptyStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.eyebrow,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String? eyebrow;
  final String title;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(HiCoachShape.space20),
        decoration: BoxDecoration(
          color: c.emerald50,
          border: Border.all(color: c.emerald100),
          borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: c.paper,
                border: Border.all(color: c.emerald100),
                borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
              ),
              child: Icon(icon, size: 24, color: c.emerald700),
            ),
            const SizedBox(height: HiCoachShape.space12),
            if (eyebrow != null) ...[
              Text(
                eyebrow!.toUpperCase(),
                style: HiCoachText.eyebrow.copyWith(color: c.emerald800),
              ),
              const SizedBox(height: HiCoachShape.space4),
            ],
            Text(title, style: HiCoachText.title2.copyWith(color: c.ink)),
            const SizedBox(height: HiCoachShape.space4),
            Text(text, style: HiCoachText.label.copyWith(color: c.grey)),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(actionLabel!),
                    const SizedBox(width: HiCoachShape.space4),
                    const Icon(Icons.chevron_right, size: 20),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
