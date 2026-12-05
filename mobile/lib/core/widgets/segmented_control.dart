import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';

class HcSegment {
  const HcSegment(this.label, {this.count});

  final String label;

  /// A count that follows the label (Ink on Emerald 500).
  final int? count;
}

/// Switches between two to four views of the same content (Day / Week, or the
/// schedule filters). Each segment is at least 44px tall.
class HcSegmentedControl extends StatelessWidget {
  const HcSegmentedControl({
    super.key,
    required this.segments,
    required this.selectedIndex,
    required this.onChanged,
  }) : assert(segments.length >= 2 && segments.length <= 4),
       assert(selectedIndex >= 0 && selectedIndex < segments.length);

  final List<HcSegment> segments;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space4),
      decoration: BoxDecoration(
        color: c.paper2,
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        children: [
          for (var i = 0; i < segments.length; i++)
            Expanded(
              child: _Segment(
                key: ValueKey('hc-segment-$i'),
                segment: segments[i],
                selected: i == selectedIndex,
                onTap: () => onChanged(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.segment,
    required this.selected,
    required this.onTap,
  });

  final HcSegment segment;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);
    return Semantics(
      button: true,
      selected: selected,
      label: segment.count == null
          ? segment.label
          : '${segment.label}, ${segment.count}',
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: HiCoachShape.space8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : (selected ? c.paper : null),
            border: pressed
                ? Border.all(color: c.emerald600)
                : (selected ? Border.all(color: c.line) : null),
            borderRadius: radius,
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: HiCoachShape.space4,
            children: [
              Text(
                segment.label,
                textAlign: TextAlign.center,
                style: HiCoachText.label.copyWith(
                  color: selected ? c.ink : c.grey,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (segment.count != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HiCoachShape.space8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.emerald500,
                    borderRadius: BorderRadius.circular(
                      HiCoachShape.radiusPill,
                    ),
                  ),
                  child: Text(
                    '${segment.count}',
                    style: HiCoachText.caption.copyWith(color: c.ink),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
