import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../layout/wide_layout.dart';
import 'pressable.dart';
import 'status_chip.dart' show HcDashedBorderPainter;
import 'whole_text.dart';

/// "Mon" to "Sun" over the seven columns of a calendar, all in one text size:
/// at very large text, the size at which the widest still keeps off the next.
/// Left out for screen readers, whose days say their own.
class HcWeekdayHeads extends StatelessWidget {
  const HcWeekdayHeads({super.key})
    : _names = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// "M" to "S", for columns too narrow for "Mon".
  const HcWeekdayHeads.letters({super.key})
    : _names = const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  final List<String> _names;

  @override
  Widget build(BuildContext context) {
    final style = HiCoachText.caption.copyWith(color: context.colors.grey);
    Widget row([TextScaler? scaler]) => Row(
      children: [
        for (final name in _names)
          Expanded(
            child: Text(
              name,
              textAlign: TextAlign.center,
              textScaler: scaler,
              style: style,
            ),
          ),
      ],
    );
    return ExcludeSemantics(
      child: HcLayout.largeTextOf(context)
          ? LayoutBuilder(
              builder: (context, box) => row(
                scalerToFit(
                  context,
                  _names,
                  drawnStyle(
                    context,
                    DefaultTextStyle.of(context).style.merge(style),
                  ),
                  box.maxWidth / _names.length - HiCoachShape.space4,
                ),
              ),
            )
          : row(),
    );
  }
}

/// One day of the [HcDayStrip].
class HcDayStripDay {
  const HcDayStripDay({
    required this.name,
    required this.date,
    required this.label,
    this.off = false,
    this.offWord = 'Day off',
    this.today = false,
    this.newMonth = false,
  });

  /// Whether [label] is of another month than [before], the day shown before
  /// it: "Fri 1 Jan" after "Thu 31 Dec".
  static bool monthChanges(String before, String label) =>
      before.split(' ').elementAtOrNull(2) !=
      label.split(' ').elementAtOrNull(2);

  /// "Sun".
  final String name;

  /// "13".
  final String date;

  /// The full date for screen readers, "Sun 13 Dec".
  final String label;

  /// A day off: says [offWord] and can't be picked.
  final bool off;

  /// "Day off", or "Holiday".
  final String offWord;

  /// Ringed in Ink when it is not the chosen day.
  final bool today;

  /// The first day shown of another month, which then says it: "1 Jan".
  final bool newMonth;

  String get dateShown =>
      newMonth ? label.split(' ').skip(1).take(2).join(' ') : date;
}

/// A week as tappable days, to pick a day for a new time
/// (design/system/project/components/DayStrip). The chosen day is filled Ink;
/// a day off is dashed on Paper 2 and says "Day off".
class HcDayStrip extends StatelessWidget {
  const HcDayStrip({
    super.key,
    required this.days,
    required this.selectedIndex,
    required this.onSelected,
    this.label,
  });

  final List<HcDayStripDay> days;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;

  /// The week, for screen readers ("Sun 13 to Sat 19 Dec"), where the page
  /// doesn't say it above the days.
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      // One day is named by its own button; the week's label would say it twice.
      label: days.length == 1 ? null : label,
      child: HcLayout.largeTextOf(context)
          ? LayoutBuilder(
              builder: (context, box) {
                final gaps = HiCoachShape.space4 * (days.length - 1);
                // Inside a day's border of 1.
                final width = (box.maxWidth - gaps) / days.length - 2;
                TextScaler fit(Iterable<String> words, TextStyle style) =>
                    scalerToFit(
                      context,
                      words,
                      drawnStyle(
                        context,
                        DefaultTextStyle.of(context).style.merge(style),
                      ),
                      width,
                    );
                return _row(
                  name: fit(days.map((d) => d.name), HiCoachText.caption),
                  // "1 Jan" is longer than any other: it alone is smaller.
                  date: fit(days.map((d) => d.date), HiCoachText.price),
                );
              },
            )
          : _row(),
    );
  }

  /// The days, each kind of word in one size on all of them: "Mon" and "Fri"
  /// drawn to fit on their own came out in two.
  Widget _row({TextScaler? name, TextScaler? date}) => Row(
    spacing: HiCoachShape.space4,
    children: [
      for (var i = 0; i < days.length; i++)
        Expanded(
          child: _Day(
            key: ValueKey('hc-day-$i'),
            day: days[i],
            selected: i == selectedIndex,
            onTap: days[i].off ? null : () => onSelected(i),
            nameScaler: name,
            dateScaler: date,
          ),
        ),
    ],
  );
}

class _Day extends StatelessWidget {
  const _Day({
    super.key,
    required this.day,
    required this.selected,
    required this.onTap,
    required this.nameScaler,
    required this.dateScaler,
  });

  final HcDayStripDay day;
  final bool selected;
  final VoidCallback? onTap;

  /// The sizes shared with the other days; null for the phone's own.
  final TextScaler? nameScaler;
  final TextScaler? dateScaler;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(HiCoachShape.radiusMd);
    final spoken = [
      day.label,
      if (day.today) 'today',
      if (day.off) day.offWord.toLowerCase(),
    ];
    return HcTapSemantics(
      button: true,
      selected: selected,
      enabled: !day.off,
      label: spoken.join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: HcPressable(
        radius: radius,
        onTap: onTap,
        builder: (context, pressed) {
          final fill = day.off
              ? c.paper2
              : pressed
              ? c.emerald50
              : selected
              ? c.emerald500
              : c.paper;
          final border = day.off
              ? c.grey2
              : pressed
              ? c.emerald600
              : selected
              ? c.emerald500
              : day.today
              ? c.ink
              : c.grey;
          final picked = selected && !pressed && !day.off;
          final dayStyle = HiCoachText.caption.copyWith(
            color: picked ? c.ink : c.grey,
          );
          final offStyle = HiCoachText.caption.copyWith(
            color: c.grey,
            fontWeight: FontWeight.w600,
          );
          return CustomPaint(
            foregroundPainter: day.off
                ? HcDashedBorderPainter(color: c.grey2, radius: radius)
                : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: fill,
                border: day.off ? null : Border.all(color: border),
                borderRadius: radius,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 2,
                children: [
                  // Whole, drawn smaller at large text rather than "Mo / n".
                  HcWholeText(
                    day.name,
                    style: dayStyle,
                    alignment: Alignment.center,
                    textScaler: nameScaler,
                  ),
                  // "1 Jan" is longer than "31": smaller, clear of the edge.
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: day.newMonth ? 2 : 0,
                    ),
                    child: HcWholeText(
                      day.dateShown,
                      style: HiCoachText.price.copyWith(
                        color: day.off ? c.grey : c.ink,
                      ),
                      alignment: Alignment.center,
                      textScaler: dateScaler,
                    ),
                  ),
                  // Clear of the edge on one line; with large text "Day off"
                  // takes two, each word whole.
                  if (day.off)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: HcLayout.largeTextOf(context)
                          ? DefaultTextStyle.merge(
                              textAlign: TextAlign.center,
                              child: HcWholeWords(day.offWord, style: offStyle),
                            )
                          : HcWholeText(
                              day.offWord,
                              style: offStyle,
                              alignment: Alignment.center,
                            ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
