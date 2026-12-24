import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/layout/wide_layout.dart';
import 'earnings_screen.dart';
import 'figure_bar.dart';
import 'stats_models.dart';

/// "Busy and empty hours": the week as squares, darker the more often that
/// time was booked. Touching one says it in words.
class BusyHoursCard extends StatefulWidget {
  const BusyHoursCard({super.key, required this.busy});

  final BusyHours busy;

  @override
  State<BusyHoursCard> createState() => _BusyHoursCardState();
}

class _BusyHoursCardState extends State<BusyHoursCard> {
  BusyHour? _picked;

  static const _days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final busy = widget.busy;
    final caption = HiCoachText.caption.copyWith(color: c.grey);
    final labelWidth = 40 * HcLayout.textSizeOf(context);
    final line = _picked?.line ?? busy.summary;
    return EarningsCard(
      title: 'Busy and empty hours',
      children: [
        const SizedBox(height: HiCoachShape.space4),
        Text(busy.note, style: HiCoachText.label.copyWith(color: c.grey)),
        const SizedBox(height: HiCoachShape.space8),
        // Room for two lines, so the squares stay put under a finger.
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: 40 * HcLayout.textSizeOf(context),
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              line ?? 'Touch a square to see how often it was booked.',
              key: const ValueKey('busy-readout'),
              style: HiCoachText.labelStrong.copyWith(color: c.ink),
            ),
          ),
        ),
        const SizedBox(height: HiCoachShape.space8),
        ExcludeSemantics(
          child: Row(
            children: [
              SizedBox(width: labelWidth),
              for (final day in _days)
                Expanded(
                  child: Text(day, textAlign: TextAlign.center, style: caption),
                ),
            ],
          ),
        ),
        const SizedBox(height: HiCoachShape.space4),
        for (final (i, row) in busy.rows.indexed)
          Row(
            children: [
              SizedBox(
                width: labelWidth,
                child: ExcludeSemantics(child: Text(row.label, style: caption)),
              ),
              for (final (day, cell) in row.cells.indexed)
                Expanded(
                  child: cell == null
                      ? const SizedBox(height: 32)
                      : _Square(
                          key: ValueKey('busy-$i-$day'),
                          hour: cell,
                          picked: identical(cell, _picked),
                          onTap: () => setState(
                            () => _picked = identical(cell, _picked)
                                ? null
                                : cell,
                          ),
                        ),
                ),
            ],
          ),
        const SizedBox(height: HiCoachShape.space12),
        ExcludeSemantics(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 5,
            children: [
              Text('Never booked', style: caption),
              for (var level = 0; level < 5; level++)
                Container(
                  width: 14,
                  height: 14,
                  decoration: _Square.paint(c, level),
                ),
              Text('Always booked', style: caption),
            ],
          ),
        ),
      ],
    );
  }
}

class _Square extends StatelessWidget {
  const _Square({
    super.key,
    required this.hour,
    required this.picked,
    required this.onTap,
  });

  final BusyHour hour;
  final bool picked;
  final VoidCallback onTap;

  /// Never booked is white with a Grey edge; the lightest booked ones have an
  /// Emerald edge, so the two can be told apart.
  static BoxDecoration paint(HiCoachColors c, int level) => level <= 0
      ? BoxDecoration(
          color: c.paper,
          border: Border.all(color: c.grey),
          borderRadius: BorderRadius.circular(4),
        )
      : chartFill(
          c,
          [
            c.emerald200,
            c.emerald400,
            c.emerald700,
            c.emerald950,
          ][level.clamp(1, 4) - 1],
          radius: 4,
        );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: picked,
      label: hour.line,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.all(1.5),
          // The picked square gets a ring outside its colour.
          decoration: picked
              ? BoxDecoration(
                  border: Border.all(color: c.ink, width: 2),
                  borderRadius: BorderRadius.circular(6),
                )
              : null,
          child: DecoratedBox(decoration: paint(c, hour.level)),
        ),
      ),
    );
  }
}
