import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/format/sg_format.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/day_strip.dart' show HcWeekdayHeads;
import '../../core/widgets/whole_text.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// A month to tap a first and a last day on (design/canvas/project/
/// Holiday-dates). Days are midnight UTC of the Singapore date. A day that
/// [unavailable] gives a reason for ("past", "already a holiday") is greyed and
/// does nothing when tapped; the reason is said to screen readers.
class DateRangeGrid extends StatelessWidget {
  const DateRangeGrid({
    super.key,
    required this.month,
    required this.today,
    required this.from,
    required this.to,
    required this.unavailable,
    required this.onPick,
    required this.onMonth,
  });

  /// The first day of the month shown.
  final DateTime month;
  final DateTime today;
  final DateTime? from;
  final DateTime? to;
  final String? Function(DateTime day) unavailable;
  final ValueChanged<DateTime> onPick;

  /// -1 for the month before, 1 for the month after.
  final ValueChanged<int> onMonth;

  bool get _canGoBack =>
      month.year > today.year ||
      (month.year == today.year && month.month > today.month);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lead = month.weekday - 1;
    final length = DateTime.utc(month.year, month.month + 1, 0).day;
    final rows = (lead + length + 6) ~/ 7;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        HiCoachShape.space8,
        HiCoachShape.space4,
        HiCoachShape.space8,
        HiCoachShape.space8,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(HiCoachShape.radiusLg),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: _canGoBack ? () => onMonth(-1) : null,
                icon: Icon(
                  Symbols.chevron_left_rounded,
                  color: _canGoBack ? c.ink : c.grey2,
                ),
              ),
              // Flexible: large text draws the month smaller rather than
              // pushing the arrows off the edge or splitting "December".
              Flexible(
                // Said when the arrows change it.
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: HcWholeText(
                    '${_months[month.month - 1]} ${month.year}',
                    alignment: Alignment.center,
                    style: HiCoachText.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: () => onMonth(1),
                icon: Icon(Symbols.chevron_right_rounded, color: c.ink),
              ),
            ],
          ),
          const HcWeekdayHeads(),
          LayoutBuilder(
            builder: (context, box) {
              // One size for every number, the largest that keeps "26" off
              // "27" with large text on a small phone.
              final scaler = scalerToFit(
                context,
                [for (var d = 1; d <= length; d++) '$d'],
                drawnStyle(
                  context,
                  DefaultTextStyle.of(context).style.merge(_Cell.style),
                ),
                box.maxWidth / 7 - HiCoachShape.space8,
              );
              return Column(
                children: [
                  for (var r = 0; r < rows; r++)
                    Row(
                      children: [
                        for (var col = 0; col < 7; col++)
                          Expanded(
                            child: _cell(
                              r * 7 + col - lead + 1,
                              length,
                              scaler,
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _cell(int dayOfMonth, int length, TextScaler scaler) {
    if (dayOfMonth < 1 || dayOfMonth > length) {
      return const SizedBox(height: 56);
    }
    final day = DateTime.utc(month.year, month.month, dayOfMonth);
    return _Cell(
      day: day,
      today: day == today,
      isFrom: day == from,
      isTo: day == to,
      inRange:
          from != null &&
          to != null &&
          !day.isBefore(from!) &&
          !day.isAfter(to!),
      reason: unavailable(day),
      scaler: scaler,
      onTap: () => onPick(day),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.day,
    required this.today,
    required this.isFrom,
    required this.isTo,
    required this.inRange,
    required this.reason,
    required this.scaler,
    required this.onTap,
  });

  final DateTime day;
  final bool today;
  final bool isFrom;
  final bool isTo;
  final bool inRange;
  final String? reason;
  final TextScaler scaler;
  final VoidCallback onTap;

  static final style = HiCoachText.bodyStrong;

  String get _label {
    final date = SgFormat.day(day);
    if (reason != null) return '$date, $reason';
    if (isFrom && isTo) return '$date, first and last day of the holiday';
    if (isFrom) return '$date, first day of the holiday';
    if (isTo) return '$date, last day of the holiday';
    if (inRange) return '$date, in the holiday';
    if (today) return '$date, today';
    return date;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final off = reason != null;
    final filled = isFrom || isTo;
    return HcTapSemantics(
      button: true,
      enabled: !off,
      selected: inRange,
      label: _label,
      excludeSemantics: true,
      onTap: off ? null : onTap,
      child: HcPressable(
        onTap: off ? null : onTap,
        radius: BorderRadius.circular(HiCoachShape.radiusSm),
        builder: (context, _) => Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.only(top: HiCoachShape.space4),
          // Emerald 50, as every picked thing: Paper 2 is the page's colour.
          color: inRange ? c.emerald50 : null,
          alignment: Alignment.topCenter,
          child: Container(
            // At least 36 across; large text makes it grow rather than wrap
            // the number onto two lines.
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? c.ink : null,
              border: today && !filled
                  ? Border.all(color: c.ink, width: 1.5)
                  : null,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: HcWholeText(
                '${day.day}',
                alignment: Alignment.center,
                textScaler: scaler,
                style: style.copyWith(
                  color: off ? c.grey2 : (filled ? c.paper : c.ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
