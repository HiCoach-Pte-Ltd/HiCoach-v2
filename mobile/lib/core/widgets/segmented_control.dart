import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';

class HcSegment {
  const HcSegment(this.label, {this.count, this.enabled = true});

  final String label;

  /// A count that follows the label (Ink on Emerald 500).
  final int? count;

  /// A disabled segment cannot be picked (Grey 2 text).
  final bool enabled;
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
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: Row(
        spacing: HiCoachShape.space4,
        children: [
          for (var i = 0; i < segments.length; i++)
            Expanded(
              child: _Segment(
                key: ValueKey('hc-segment-$i'),
                segment: segments[i],
                selected: i == selectedIndex,
                onTap: segments[i].enabled ? () => onChanged(i) : null,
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
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);
    return Semantics(
      role: SemanticsRole.tab,
      selected: selected,
      enabled: segment.enabled,
      label: segment.count == null
          ? segment.label
          : '${segment.label}, ${segment.count}',
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        onTap: onTap,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: HiCoachShape.space8,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : (selected ? c.paper : c.paper2),
            border: Border.all(
              color: pressed ? c.emerald600 : (selected ? c.line : c.paper2),
            ),
            borderRadius: radius,
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: HiCoachShape.space4,
            children: [
              // A label never breaks mid-word; on a narrow phone it shrinks a
              // little instead ("Completed" in four segments).
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  segment.label,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: HiCoachText.label.copyWith(
                    color: !segment.enabled
                        ? c.grey2
                        : (selected || pressed ? c.ink : c.grey),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (segment.count != null)
                Container(
                  constraints: const BoxConstraints(
                    minWidth: 20,
                    minHeight: 20,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: c.emerald500,
                    borderRadius: BorderRadius.circular(
                      HiCoachShape.radiusPill,
                    ),
                  ),
                  // Sized to the number, as the tab bar's badge.
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      '${segment.count}',
                      style: HiCoachText.badge.copyWith(
                        color: c.ink,
                        height: 1,
                      ),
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
