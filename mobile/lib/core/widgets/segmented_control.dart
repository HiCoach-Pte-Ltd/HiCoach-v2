import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import 'pressable.dart';
import 'whole_text.dart';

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
    this.onDark = false,
  }) : assert(segments.length >= 2 && segments.length <= 4),
       assert(
         selectedIndex == null ||
             (selectedIndex >= 0 && selectedIndex < segments.length),
       );

  final List<HcSegment> segments;

  /// Null while nothing is picked: a question nobody has answered yet.
  final int? selectedIndex;
  final ValueChanged<int> onChanged;

  /// Drawn on Ink: an Ink 2 track, the picked segment in Paper.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(HiCoachShape.space4),
      decoration: BoxDecoration(
        color: onDark ? c.ink2 : c.paper2,
        // 3:1 or more against the page and the track (docs/brand.md).
        border: Border.all(color: onDark ? c.grey2 : c.grey),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusMd),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          Widget segment(
            int i,
            double scale, {
            bool compact = false,
            bool wraps = false,
          }) => _Segment(
            key: ValueKey('hc-segment-$i'),
            segment: segments[i],
            selected: i == selectedIndex,
            onDark: onDark,
            scale: scale,
            compact: compact,
            wraps: wraps,
            onTap: segments[i].enabled ? () => onChanged(i) : null,
          );
          const gap = HiCoachShape.space4;
          final sizes = [
            for (final s in segments) _Segment.measure(context, s),
          ];
          final room = box.maxWidth - gap * (segments.length - 1);
          // Equal widths when every label fits at its full size.
          if (!box.hasBoundedWidth ||
              sizes.every((s) => s.text + s.rest <= room / segments.length)) {
            return Row(
              spacing: gap,
              children: [
                for (var i = 0; i < segments.length; i++)
                  Expanded(child: segment(i, 1)),
              ],
            );
          }
          // Otherwise each segment is as wide as its label, with less padding
          // at its sides, and every label shrinks by the same amount, so they
          // stay one size; never below the caption size (12px).
          final tight = [
            for (final s in segments)
              _Segment.measure(context, s, compact: true),
          ];
          final rest = tight.fold<double>(0, (a, s) => a + s.rest);
          // Text does not shrink exactly in proportion (letter spacing stays
          // the same), so the size is found against the measured widths, a
          // few times over; a label must never be squeezed by a fraction.
          var scale = 1.0;
          var widths = [for (final s in tight) s.text];
          for (var round = 0; round < 4; round++) {
            final text = widths.fold<double>(0, (a, w) => a + w);
            if (text + rest <= room || scale <= _minScale) break;
            // Aim a pixel under: measured widths round up.
            scale = (scale * (room - rest - 1) / text).clamp(_minScale, 1.0);
            widths = [
              for (final s in segments)
                _Segment.measure(context, s, scale: scale, compact: true).text,
            ];
          }
          final used = widths.fold<double>(0, (a, w) => a + w) + rest;
          final spare = (room - used) / segments.length;
          final wide = [
            for (var i = 0; i < segments.length; i++)
              widths[i] + tight[i].rest + spare,
          ];
          // A short label ("1 h") keeps 44 to tap, out of what the longer ones
          // have to spare.
          final narrow = wide.where((w) => w < _least);
          final lack = narrow.fold<double>(0, (a, w) => a + _least - w);
          final give = lack == 0 ? 0.0 : lack / (wide.length - narrow.length);
          if (spare >= give) {
            return Row(
              spacing: gap,
              children: [
                for (var i = 0; i < segments.length; i++)
                  SizedBox(
                    width: wide[i] < _least ? _least : wide[i] - give,
                    child: segment(i, scale, compact: true),
                  ),
              ],
            );
          }
          // A phone too narrow even for that: two rows, labels at full size,
          // so every segment stays in sight. Words too long for half the width
          // even at 12px (a long name) give every segment its own row, where
          // they can wrap; one word can't, so it stays beside its neighbour.
          final half = (box.maxWidth - gap) / 2;
          final stacked = [
            for (final (i, s) in sizes.indexed)
              segments[i].label.contains(' ') &&
                  s.text * _minScale + s.rest > half,
          ].contains(true);
          final perRow = stacked ? 1 : (segments.length / 2).ceil();
          return Column(
            spacing: gap,
            children: [
              for (var from = 0; from < segments.length; from += perRow)
                Row(
                  spacing: gap,
                  children: [
                    for (var i = from; i < from + perRow; i++)
                      Expanded(
                        child: i < segments.length
                            ? segment(i, 1, wraps: stacked)
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The narrowest a segment gets: what a finger needs.
const _least = 44.0;

/// The smallest a label shrinks to: 12px, the caption size, from 14px.
const _minScale = 12 / 14;

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.segment,
    required this.selected,
    required this.onTap,
    this.onDark = false,
    this.scale = 1,
    this.compact = false,
    this.wraps = false,
  });

  final HcSegment segment;
  final bool selected;
  final bool onDark;
  final VoidCallback? onTap;

  /// How much the label is shrunk to fit (1 is full size).
  final double scale;

  /// Less padding at the sides, tried before the label shrinks.
  final bool compact;

  /// On a row of its own, where a long label takes as many lines as it needs.
  final bool wraps;

  static const _padX = 6.0;
  static const _padXCompact = 4.0;
  static final _labelStyle = HiCoachText.label.copyWith(
    fontWeight: FontWeight.w600,
  );

  static double _width(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      // As a Text widget draws it: merged with the inherited style, which
      // can carry letter spacing from the theme.
      text: TextSpan(
        text: text,
        style: drawnStyle(
          context,
          DefaultTextStyle.of(context).style.merge(style),
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// The label's width at full size, and the width of the rest (padding,
  /// border and the count), which does not shrink.
  static ({double text, double rest}) measure(
    BuildContext context,
    HcSegment segment, {
    double scale = 1,
    bool compact = false,
  }) {
    final count = segment.count;
    final countWidth = count == null
        ? 0.0
        : HiCoachShape.space4 +
              (_width(context, '$count', HiCoachText.badge) + 12).clamp(
                20.0,
                double.infinity,
              );
    // Padding, a 1px border each side, and one pixel to spare so rounding
    // never squeezes a label.
    return (
      text: _width(
        context,
        segment.label,
        _labelStyle.copyWith(fontSize: _labelStyle.fontSize! * scale),
      ),
      rest: 2 * (compact ? _padXCompact : _padX) + 2 + countWidth + 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusSm);
    final track = onDark ? c.ink2 : c.paper2;
    Widget words(bool pressed) => Text(
      segment.label,
      maxLines: wraps ? null : 1,
      softWrap: wraps,
      textAlign: TextAlign.center,
      style: _labelStyle.copyWith(
        fontSize: _labelStyle.fontSize! * scale,
        color: !segment.enabled
            ? c.grey2
            : (selected || pressed ? c.ink : (onDark ? c.greyOnDark : c.grey)),
      ),
    );
    return HcTapSemantics(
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
        radius: radius,
        onDark: onDark,
        builder: (context, pressed) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? _padXCompact : _padX,
            vertical: HiCoachShape.space8,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pressed ? c.emerald50 : (selected ? c.paper : track),
            border: Border.all(
              color: pressed
                  ? c.emerald600
                  : (selected ? (onDark ? c.paper : c.grey) : track),
            ),
            borderRadius: radius,
          ),
          // One line: the label never breaks, and the count stays beside it.
          // The control picks [scale] so this fits; scaleDown is only a guard.
          // A label alone on its row wraps instead; none with a count does.
          child: wraps && segment.count == null
              ? words(pressed)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: HiCoachShape.space4,
                    children: [
                      words(pressed),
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
      ),
    );
  }
}
